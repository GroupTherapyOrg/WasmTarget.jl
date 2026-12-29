# Julia's tasks (julia/src/task.c, julia/src/scheduler.c, julia/src/threading.c): the C functions Base's scheduler calls.
# Base's own `schedule`, `yield`, `wait`, `Channel`, `Condition`, `@sync` and `@threads` are compiled as Base wrote them;
# each function here is the port one of their foreign calls names (src/julia/subset.jl runtime_port_rows).
#
# A module runs one thread. Each task has a wasm stack of its own, and a switch is the host's: it parks the running stack
# and resumes or starts another, by JavaScript Promise Integration. That interface, `julia_task.switch(from, to)`,
# `julia_task.exit(from, to)` and the export `jl_task_entry(id)`, is WasmCodegen.jl's (js/julia_task.mjs, MIT).
#
# The fields of C's jl_task_t that Julia's Task does not show (julia/src/julia_threads.h:284 jl_task_t) are held in the
# Task's own padding bytes: `pad00` its thread + 1, `pad01` its thread pool + 1, `pad02` whether it started, and
# `pad10` and `pad11` the id the host knows its stack by. Its exception stack is the module's one while it runs, kept by
# jl_switch while it is parked.

"""The thread's task state (julia/src/julia_threads.h:219 jl_tls_states_t): the running task, the one to switch to and the one
switched from, the depth of threaded regions, the scheduler's random state, the tasks whose stacks the host holds, by id, and
the event loop once a program has one (src/julia/runtime/jl_uv.jl)."""
@quarantine pin"julia/src/julia_threads.h:219 jl_tls_states_t" "the scheduler's state of a module's one thread" Core.Task mutable struct jl_task_state_t
    current_task::Union{Nothing,Task}
    next_task::Union{Nothing,Task}
    previous_task::Union{Nothing,Task}
    threaded_region::Cint
    rngseed::UInt64
    stacks::Vector{Union{Nothing,Task}}
    free::Vector{Int32}
    events::Any
end
@quarantine pin"julia/src/julia_threads.h:219 jl_tls_states_t" "the state of a module's one thread, one per instance" Core.Task const jl_task_state = jl_task_state_t(nothing, nothing, nothing, Cint(0), 0x0000000000000001, Union{Nothing,Task}[], Int32[], nothing)

# a Task with every field given, which no constructor of Base's makes
@eval begin
@quarantine pin"julia/src/gc-common.c:530 jl_gc_allocobj" "a task's object, each field written by its maker (julia/src/task.c:1075 jl_new_task, :1527 jl_init_root_task)" Core.Task function jl_alloc_task(donenotify, scope, code, pad00::UInt8, pad01::UInt8, pad02::UInt8)::Task
    return $(Expr(:new, :Task, nothing, nothing, nothing, :donenotify, nothing, :scope, :code, 0x00, true, 0x0000, false, :pad00, :pad01, :pad02,
                  UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0), false, 0x00, 0x00, 0x00, UInt64(0), UInt64(0), UInt64(0), UInt64(0)))
end
end

# the root task, the one a host's call runs in: started, on thread 0 of the default pool
@quarantine pin"julia/src/task.c:1527 jl_init_root_task" "the task the program starts in" Core.Task @noinline function jl_init_root_task()::Task
    local ct = jl_alloc_task(nothing, nothing, nothing, 0x01, 0x02, 0x01)
    jl_task_state.current_task = ct
    return ct
end

@quarantine pin"julia/src/task.c:1150 jl_get_current_task" "the running task; the root's is made when first asked for" Core.Task @noinline function jl_get_current_task()::Task
    local ct = jl_task_state.current_task
    return ct === nothing ? jl_init_root_task() : ct
end

# A dynamic scope (Base.ScopedValues) is held in its task's `scope`. Julia's codegen stores the new scope there where a
# region is entered and the one before it again where the region is left (julia/src/codegen.cpp:9388, :6221), and a
# handler's catch restores the scope its enter saved (julia/src/rtutils.c:268), as the code generator does with these
@quarantine pin"julia/src/builtins.c:619 jl_f_current_scope" "the running task's dynamic scope" Core.getfield @noinline jl_f_current_scope()::Any = Core.getfield(jl_get_current_task(), :scope)
@quarantine pin"julia/src/codegen.cpp:6818 get_scope_field" "a scope region's enter: the task takes the new scope, and the one it had is the region's to put back" Core.setfield! @noinline function jl_enter_scope(@nospecialize(scope::Any))::Any
    local ct = jl_get_current_task()
    local was = getfield(ct, :scope)
    Core.setfield!(ct, :scope, scope)
    return was
end
@quarantine pin"julia/src/codegen.cpp:6818 get_scope_field" "the task's scope put back where a region is left or a handler catches" Core.setfield! @noinline function jl_set_scope(@nospecialize(scope::Any))::Nothing
    Core.setfield!(jl_get_current_task(), :scope, scope)
    return nothing
end

# one word of the child's xoshiro state, by jl_rng_split's PCG-RXS-M-XS-64 output
@quarantine pin"julia/src/task.c:1041 jl_rng_split" "one variant of jl_rng_split's output function, its loop's body" Core.UInt64 function jl_rng_split_word(c::UInt64, x::UInt64, a::UInt64, m::UInt64)::UInt64
    local w = x ⊻ a
    c += w * (0x0000000000000002 * c + 0x0000000000000001)
    c ⊻= c >> ((c >> 59) + 0x0000000000000005)
    c *= m
    c ⊻= c >> 43
    return c
end

@quarantine pin"julia/src/task.c:1041 jl_rng_split" "a new task's random state, split from its parent's" Core.Task function jl_rng_split(t::Task, ct::Task)::Nothing
    # (a parent that drew no number yet has no state to split, nor has its child: each is seeded when it first draws one, src/patch/random.jl)
    ct.rngState0 | ct.rngState1 | ct.rngState2 | ct.rngState3 == 0 && return nothing
    local x = ct.rngState4
    ct.rngState4 = x * 0xd1342543de82ef95 + 0x0000000000000001
    t.rngState4 = ct.rngState4
    t.rngState0 = jl_rng_split_word(ct.rngState0, x, 0x214c146c88e47cb7, 0xaef17502108ef2d9)
    t.rngState1 = jl_rng_split_word(ct.rngState1, x, 0xa66d8cc21285aafa, 0xf34026eeb86766af)
    t.rngState2 = jl_rng_split_word(ct.rngState2, x, 0x68c7ef2d7b1a54d4, 0x38fd70ad58dd9fbb)
    t.rngState3 = jl_rng_split_word(ct.rngState3, x, 0xb053a7d7aa238c61, 0x6677f9b93ab0c04d)
    return nothing
end

# the stack size is the host's to choose
@quarantine pin"julia/src/task.c:1075 jl_new_task" "a runnable task that will call `start`, in its parent's scope and pool" Core.Task @noinline function jl_new_task(@nospecialize(start::Any), @nospecialize(completion_future::Any), ssize::Int)::Task
    local ct = jl_get_current_task()
    local t = jl_alloc_task(completion_future, getfield(ct, :scope), start, 0x00, ct.pad01, 0x00)
    jl_rng_split(t, ct)
    return t
end

@quarantine pin"julia/src/task.c:410 jl_set_next_task" "the task the next switch runs" Core.Task @noinline jl_set_next_task(task::Task)::Nothing =
    (jl_task_state.next_task = task; nothing)
@quarantine pin"julia/src/task.c:415 jl_get_next_task" "the task a switch was to run" Core.Task @noinline jl_get_next_task()::Task =
    (t = jl_task_state.next_task; t === nothing ? jl_get_current_task() : t)
@quarantine pin"julia/src/task.c:1646 jl_is_task_started" "whether a task has run" Core.Task @noinline jl_is_task_started(t::Task)::Cint = Cint(t.pad02)
# the host collects garbage between a module's instructions, so there is nowhere a module must stop for it
@quarantine pin"julia/src/jlapi.c:797 jl_gc_safepoint" "a point where a thread may be stopped for a collection, which a module has none of" Core.Nothing @noinline jl_gc_safepoint()::Nothing = nothing
# Julia notes the field for an image it is writing and returns at once in a program that runs, as a module's does
@quarantine pin"julia/src/staticdata.c:2937 jl_set_precompile_field_replace" "a field an image writer sets back, none being written as a module runs" Core.Nothing @noinline jl_set_precompile_field_replace(@nospecialize(val), @nospecialize(field), @nospecialize(newval))::Nothing = nothing
@quarantine pin"julia/src/precompile.c:19 jl_generating_output" "whether the process writes an image, never as a module runs" Core.Int32 @noinline jl_generating_output()::Cint = Core.Int32(0)

@quarantine pin"julia/src/task.c:1651 jl_get_task_tid" "a task's thread, -1 while it has none" Core.Task @noinline jl_get_task_tid(t::Task)::Int16 = Int16(t.pad00) - Int16(1)
@quarantine pin"julia/src/task.c:1656 jl_get_task_threadpoolid" "a task's thread pool" Core.Task @noinline jl_get_task_threadpoolid(t::Task)::Int8 = Int8(t.pad01) - Int8(1)

@quarantine pin"julia/src/scheduler.c:64 jl_set_task_tid" "a task takes a thread once, and keeps it" Core.Task @noinline function jl_set_task_tid(task::Task, tid::Cint)::Cint
    local was = jl_get_task_tid(task)
    was == tid && return Cint(1)
    was == -1 || return Cint(0)
    task.pad00 = UInt8(tid + 1)
    return Cint(1)
end
@quarantine pin"julia/src/scheduler.c:75 jl_set_task_threadpoolid" "a task's thread pool, one of Julia's two or none" Core.Task @noinline function jl_set_task_threadpoolid(task::Task, tpid::Int8)::Cint
    (tpid < -1 || tpid >= 2) && return Cint(0)
    task.pad01 = UInt8(tpid + 1)
    return Cint(1)
end
# one thread, never asleep while another could wake it
@static if VERSION < v"1.13-"
@quarantine pin"julia/src/scheduler.c:299 jl_wakeup_thread" "wakes a thread for new work; the one thread is awake" Core.Nothing @noinline jl_wakeup_thread(tid::Int16)::Nothing = nothing
else    # 1.13's says whether the thread slept
@quarantine pin"julia/src/scheduler.c:299 jl_wakeup_thread" "wakes a thread for new work; the one thread is awake" Base.Cint @noinline jl_wakeup_thread(tid::Int16)::Cint = Cint(0)
end
@quarantine pin"julia/src/scheduler.c:299 jl_wakeup_thread" "Julia 1.13 wakes a thread of a pool for new work; the one thread is awake" Core.Nothing @noinline jl_wakeup_threadpool(tpid::Int8)::Nothing = nothing

@quarantine pin"julia/src/threading.c:292 jl_threadpoolid" "a thread's pool: the one thread is of the default pool" Core.Int8 @noinline function jl_threadpoolid(tid::Int16)::Int8
    tid == 0 || jl_error("invalid tid")
    return Int8(1)
end
@quarantine pin"julia/src/threading.c:307 jl_get_ptls_rng" "the thread's own random state, the scheduler's" Core.UInt64 @noinline jl_get_ptls_rng()::UInt64 = jl_task_state.rngseed
@quarantine pin"julia/src/threading.c:315 jl_set_ptls_rng" "the thread's own random state, the scheduler's" Core.UInt64 @noinline jl_set_ptls_rng(new_seed::UInt64)::Nothing =
    (jl_task_state.rngseed = new_seed; nothing)
@quarantine pin"julia/src/threading.c:890 jl_enter_threaded_region" "counts the threaded regions entered" Base.Cint @noinline jl_enter_threaded_region()::Nothing =
    (jl_task_state.threaded_region += Cint(1); nothing)
@quarantine pin"julia/src/threading.c:895 jl_exit_threaded_region" "counts the threaded regions left" Base.Cint @noinline jl_exit_threaded_region()::Nothing =
    (jl_task_state.threaded_region -= Cint(1); nothing)
@quarantine pin"julia/src/threading.c:885 jl_in_threaded_region" "whether a threaded region runs" Base.Cint @noinline jl_in_threaded_region()::Cint =
    Cint(jl_task_state.threaded_region != 0)

# ---- the switch ----

# the id the host knows a task's stack by: 0 the root's, else given at its first run and free again at its end
@quarantine pin"julia/src/task.c:665 jl_switch" "WasmCodegen.jl's task_id (src/runtime/tasks.jl): the host's name for a task's stack, held in the task" Core.Task jl_stack_id(t::Task)::Int32 =
    Int32(t.pad10) | Int32(t.pad11) << 8

@quarantine pin"julia/src/task.c:665 jl_switch" "WasmCodegen.jl's task_id! (src/runtime/tasks.jl): a task's stack is named at its first run" Core.Task function jl_stack_id!(t::Task)::Int32
    t.pad02 == 0x00 || return jl_stack_id(t)
    local st = jl_task_state
    local id = if isempty(st.free)
        length(st.stacks) < 65535 || jl_error("more than 65535 live tasks")
        push!(st.stacks, t)
        Int32(length(st.stacks))
    else
        local k = pop!(st.free)
        st.stacks[k] = t
        k
    end
    t.pad10 = id % UInt8
    t.pad11 = (id >> 8) % UInt8
    t.pad02 = 0x01
    return id
end

# after a switch, on the stack now running: a task switched from keeps the thread only if it is sticky
@quarantine pin"julia/src/task.c:665 jl_switch" "the part of a switch the resumed task runs, in _start_task too (MIGRATE_TASKS)" Core.Nothing function jl_unpin_previous()::Nothing
    local pt = jl_task_state.previous_task
    jl_task_state.previous_task = nothing
    pt === nothing || pt.sticky || (pt.pad00 = 0x00)
    return nothing
end

# the current exceptions are the running task's: its own are kept here while it is parked (jl_task_t's excstack)
@quarantine pin"julia/src/task.c:665 jl_switch" "runs the next task, and returns when this one is switched to again" Base.task_state_runnable @noinline function jl_switch()::Nothing
    local ct = jl_get_current_task()
    local t = jl_get_next_task()
    t === ct && return nothing
    t.pad02 != 0x00 && t._state !== Base.task_state_runnable && jl_error("attempt to switch to exited task")
    jl_set_task_tid(t, Cint(0)) == 0 && jl_error("cannot switch to task running on another thread")
    local excstack = jl_current_task_excstack[]
    local id = jl_stack_id(ct)
    jl_task_state.previous_task = ct
    ccall((:switch, "julia_task"), Cvoid, (Int32, Int32), id, jl_stack_id!(t))
    jl_task_state.current_task = ct
    jl_current_task_excstack[] = excstack
    jl_unpin_previous()
    return nothing
end

# a task's exceptions, the last thrown first, in slots of the exception stack's own type (jl_excstack_slot_t). A module records no frame
# (catch_backtrace), so none has a backtrace. Of a task that ended by an exception, that one alone
@quarantine pin"julia/src/stackwalk.c:367 jl_get_excstack" "the exceptions a task is handling; Julia differs: an ended task's stack is its own no more, only its last exception" Core.Task @noinline function jl_get_excstack(t::Task)::Vector{jl_excstack_slot_t}
    local stack = jl_excstack_slot_t[]
    if t !== jl_get_current_task()
        t._state === Base.task_state_runnable && jl_error("Inspecting the exception stack of a task which might be running concurrently isn't allowed.")
        t._isexception && push!(stack, jl_excstack_slot_t(t.result))
        return stack
    end
    local excstack = jl_current_task_excstack[]
    excstack === nothing && return stack
    for itr in excstack.top:-2:1
        push!(stack, jl_excstack_slot_t(jl_excstack_exception(excstack, itr)))
    end
    return stack
end

# no task can run and no event can make one runnable: the program waits forever, which the host reports
@quarantine pin"julia/src/scheduler.c:365 jl_task_get_next" "a wait nothing can end, where Julia's thread would sleep forever" Core.Int32 @noinline function jl_wait_forever()::Union{}
    ccall((:switch, "julia_task"), Cvoid, (Int32, Int32), jl_stack_id(jl_get_current_task()), Int32(-1))
    jl_error("a task resumed after every task was waiting")
end

@quarantine pin"julia/src/scheduler.c:365 jl_task_get_next" "the next task to run, waiting for one" Core.Task @noinline function jl_task_get_next(@nospecialize(trypoptask::Any), @nospecialize(q::Any), @nospecialize(checkempty::Any))::Task
    while true
        local task = trypoptask(q)
        task isa Task && return task
        # what is ready first, and only with nothing made ready a wait
        jl_run_events(jl_task_state.events)
        local woken = trypoptask(q)
        woken isa Task && return woken
        jl_wait_events(jl_task_state.events)
    end
end

# jl_finish_task up to the switch it ends in: the task's state, and Base's task_done_hook (julia/base/task.jl:840) up to its
# wait(), which would never return. The next task is chosen as wait() chooses it
@quarantine pin"julia/src/task.c:309 jl_finish_task" "a finished task's state, its waiters woken, and the task to run next" Core.Task function jl_finish_task(ct::Task)::Task
    @atomic :release ct._state = ct._isexception ? Base.task_state_failed : Base.task_state_done
    local donenotify = ct.donenotify
    if donenotify isa Base.ThreadSynchronizer
        lock(donenotify)
        try
            isempty(donenotify.waitq) || notify(donenotify)
        finally
            unlock(donenotify)
        end
    end
    @static if VERSION < v"1.13-"
        Base.poptask(Base.workqueue_for(1))
    else    # 1.13 has poptask's body in `wait`
        local next = Base.trypoptask(Base.workqueue_for(1))
        Base.set_next_task(next === nothing ? jl_task_get_next(Base.trypoptask, Base.workqueue_for(1), Base.Partr.multiq_check_empty) : next)
    end
    return jl_get_next_task()
end

"""
    jl_task_entry(id) -> Int32

A task's first run, called by the host on a new stack: its body, whose result or exception becomes the task's, and then the
switch to the next task, which leaves this stack for good.
"""
@quarantine pin"julia/src/task.c:1209 _start_task" "a task's first run; Julia differs: the host starts the stack, so it is an export" Core.Task @noinline function jl_task_entry(id::Int32)::Int32
    local ct = jl_task_state.stacks[id]::Task
    jl_task_state.current_task = ct
    jl_current_task_excstack[] = nothing
    jl_unpin_previous()
    if !ct._isexception
        try
            Core.setfield!(ct, :result, ct.code())
        catch e
            Core.setfield!(ct, :result, e)
            ct._isexception = true
        end
    end
    local t = jl_finish_task(ct)
    jl_set_task_tid(t, Cint(0))
    jl_task_state.previous_task = ct
    # the next task's id first, so it is not this one's
    local to = jl_stack_id!(t)
    jl_task_state.stacks[id] = nothing
    push!(jl_task_state.free, id)
    ccall((:exit, "julia_task"), Cvoid, (Int32, Int32), id, to)
    return Int32(0)
end
