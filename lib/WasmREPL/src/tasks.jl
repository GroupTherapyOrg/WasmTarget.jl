# Tasks. Base's scheduler is Julia's own; what it asks of the runtime (julia/src/task.c, partr.c) is a new task and a switch to one, and
# those are tasks of the Julia this runtime is written in.

"What a page task leaves behind while another runs."
mutable struct Parked
    native::Union{Nothing,Task}
    stack::Vector{Frame}
    exceptions::Vector{PageThrow}
    scope::Any
    nested::Int
    onward::Int
    deep::Int32                    # how much of the browser's stack whole functions have of it
    tries::Vector{Try}
end
const PARKED = IdDict{Any,Parked}()
const NEXT_TASK = Ref{Any}(nothing)
const FIRST_TASK = Ref{Any}(nothing)
# the fields of a Task (julia.h jl_task_t) the runtime itself reads
const TASK_RESULT, TASK_SCOPE, TASK_CODE, TASK_STATE, TASK_THROWN, TASK_RANDOM = 5, 6, 7, 8, 11, 15

function new_task(@nospecialize(code))::PObj
    local t = PObj(T_.Task, Any[nothing, nothing, nothing, nothing, nothing, SCOPE[], code, 0x00, true, 0x0000, false, 0x00, 0x00, 0x00,
        UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0), false, 0x00, 0x00, 0x00, UInt64(0), UInt64(0), UInt64(0), UInt64(0), UNDEF])
    local from = TASK[]
    from isa PObj && split_random!(t, from)
    return t
end
const RANDOM_XOR = (0x214c146c88e47cb7, 0xa66d8cc21285aafa, 0x68c7ef2d7b1a54d4, 0xb053a7d7aa238c61)
const RANDOM_TIMES = (0xaef17502108ef2d9, 0xf34026eeb86766af, 0x38fd70ad58dd9fbb, 0x6677f9b93ab0c04d)
"A new task's random numbers come from its maker's (task.c jl_rng_split)."
function split_random!(to::PObj, from::PObj)::Nothing
    local x = from.f[TASK_RANDOM+4]::UInt64
    from.f[TASK_RANDOM+4] = to.f[TASK_RANDOM+4] = x * 0xd1342543de82ef95 + 0x0000000000000001
    for i in 1:4
        local c = from.f[TASK_RANDOM+i-1]::UInt64
        local w = x ⊻ RANDOM_XOR[i]
        c += w * (2c + 0x0000000000000001)
        c ⊻= c >> ((c >> 59) + 5)
        c *= RANDOM_TIMES[i]
        c ⊻= c >> 43
        to.f[TASK_RANDOM+i-1] = c
    end
    return nothing
end
"The task a program starts in."
function current_page_task()::PObj
    TASK[] isa PObj && return TASK[]::PObj
    local t = new_task(UNDEF)
    t.f[TASK_CODE] = UNDEF
    local x = time_ns()                                       # Julia asks the system for these
    for i in 0:4; x = hash(x, UInt(i)) % UInt64; t.f[TASK_RANDOM+i] = x; end
    TASK[] = FIRST_TASK[] = t
    return t
end
parked(t::PObj)::Parked = get!(() -> Parked(nothing, Frame[], PageThrow[], nothing, 0, 0, Int32(0), Try[]), PARKED, t)::Parked

"Run the task `jl_set_next_task` named (`jl_switch`); back when another names this one."
function switch_task!()::Nothing
    local from, to = current_page_task(), NEXT_TASK[]::PObj
    from === to && return nothing
    local mine = parked(from)
    mine.native = current_task()                              # (another than the last time, where it went on in a new stack: finish_onward)
    mine.stack = copy(STACK); mine.exceptions = copy(EXCEPTIONS); mine.scope = SCOPE[]; mine.nested = NESTED[]; mine.onward = ONWARD[]; mine.deep = depth_now(); mine.tries = copy(TRIES)
    local theirs = parked(to)
    local native = theirs.native
    if native === nothing
        native = theirs.native = Task(() -> run_task(to))
        push!(theirs.stack, last(STACK)); theirs.scope = to.f[TASK_SCOPE]
    end
    TASK[] = to
    yieldto(native)
    empty!(STACK); append!(STACK, mine.stack)
    empty!(EXCEPTIONS); append!(EXCEPTIONS, mine.exceptions)
    SCOPE[] = mine.scope; NESTED[] = mine.nested; ONWARD[] = mine.onward; to_depth!(mine.deep); empty!(TRIES); append!(TRIES, mine.tries)
    return nothing
end
"A task from its first switch to its last (task.c start_task, jl_finish_task)."
function run_task(t::PObj)::Nothing
    local mine = parked(t)
    empty!(STACK); append!(STACK, mine.stack); empty!(EXCEPTIONS); SCOPE[] = mine.scope; NESTED[] = ONWARD[] = 0; to_depth!(Int32(0)); empty!(TRIES)
    if t.f[TASK_THROWN] === true
        t.f[TASK_STATE] = 0x02
    else
        try
            t.f[TASK_RESULT] = call(Any[t.f[TASK_CODE]])
            t.f[TASK_STATE] = 0x01
        catch e
            e isa PageThrow || rethrow()
            push!(EXCEPTIONS, e)
            t.f[TASK_RESULT] = e.value; t.f[TASK_THROWN] = true; t.f[TASK_STATE] = 0x02
            FAILED[t] = copy(EXCEPTIONS)
        end
    end
    delete!(PARKED, t)
    local lost = try
        call(Any[global_value(ROOT.Base, :task_done_hook), t])    # tells who waits, and goes on to the next task
    catch e
        e isa PageThrow || rethrow()
        e.value
    end
    # the scheduler itself threw: the program's first task hears of it
    local first_ = FIRST_TASK[]::PObj
    first_.f[TASK_RESULT] = lost; first_.f[TASK_THROWN] = true
    NEXT_TASK[] = first_
    return switch_task!()
end
"What the tasks that failed were handling as they did."
const FAILED = IdDict{Any,Vector{PageThrow}}()
"The exceptions a task is handling, the newest first (`jl_get_excstack`)."
function exception_stack(t::PObj, places::Bool)::PObj
    local held = t === current_page_task() ? EXCEPTIONS : haskey(PARKED, t) ? parked(t).exceptions : haskey(FAILED, t) ? FAILED[t]::Vector{PageThrow} : t.f[TASK_THROWN] === true ? PageThrow[PageThrow(t.f[TASK_RESULT], Place[])] : PageThrow[]
    local out = Any[]
    for i in length(held):-1:1
        push!(out, held[i].value)
        places && append!(out, entries(held[i].places, 0))
    end
    return new_vector(T_.ArrayAny, out)
end
"The program's function that a pointer of `@cfunction` is to."
function_at(p::PPtr) = (local b = p.base; b isa Callback ? b.f : b)
"A libuv timer: Base's `Timer` is Julia's own over it (asyncevent.jl)."
mutable struct Clock
    const handle::Any
    data::Any
    callback::Any
    due::UInt64                    # in nanoseconds
    every::UInt64                  # in milliseconds, 0 for once
    active::Bool
    closing::Bool
end
const CLOCKS = Clock[]
function clock(@nospecialize(handle))::Clock
    local h = as_ptr(handle).base
    for c in CLOCKS; c.handle === h && return c; end
    push!(CLOCKS, Clock(h, nothing, nothing, UInt64(0), UInt64(0), false, false))
    return last(CLOCKS)
end
"What is due (`uv_run` without waiting): a closed timer's last call, then the timers whose time has come."
function run_events!()::Nothing
    for c in copy(CLOCKS)
        if c.closing
            filter!(x -> x !== c, CLOCKS)
            c.data === nothing || call(Any[global_value(ROOT.Base, :_uv_hook_close), c.data])
        elseif c.active && c.due <= time_ns()
            c.every == 0 ? (c.active = false) : (c.due += c.every * 0x00000000000f4240)
            call(Any[c.callback, PPtr(T_.PtrNothing, c.handle, 0)])
        end
    end
    return nothing
end
function timer_call(n::Symbol, a::Vector{Any})
    if n === :uv_timer_init
        clock(a[3])
    elseif n === :uv_timer_start
        local c = clock(a[2])
        c.callback = function_at(as_ptr(a[3])); c.every = UInt64(count_of(a[5])); c.active = true
        c.due = time_ns() + UInt64(count_of(a[4])) * 0x00000000000f4240
    elseif n === :uv_timer_stop
        clock(a[2]).active = false
    elseif n === :uv_timer_get_repeat
        return clock(a[2]).every
    elseif n === :uv_is_active
        return Int32(clock(a[2]).active)
    elseif n === :uv_handle_get_data
        local c = clock(a[2])
        return PPtr(T_.PtrNothing, c.data, 0)
    elseif n === :jl_uv_associate_julia_struct
        clock(a[2]).data = a[3]; return nothing
    elseif n === :jl_uv_disassociate_julia_struct
        clock(a[2]).data = nothing; return nothing
    elseif n === :jl_close_uv
        local c = clock(a[2]); c.active = false; c.closing = true; return nothing
    end
    return Int32(0)
end
"The next task to run, where none is ready (partr.c jl_task_get_next): it waits for the next timer."
function next_task(@nospecialize(pop), @nospecialize(queue))
    while true
        run_events!()
        local t = call(Any[pop, queue])
        t === nothing || return t
        local due = typemax(UInt64)
        for c in CLOCKS; c.closing ? (due = UInt64(0)) : c.active && (due = min(due, c.due)); end
        due == typemax(UInt64) && err(:ErrorException, "every task waits, and nothing is left that could wake one")
        local now = time_ns()
        due > now && sleep((due - now) / 1e9)
    end
end
