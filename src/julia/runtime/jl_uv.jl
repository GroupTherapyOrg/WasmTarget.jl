# Julia's event loop (julia/src/jl_uv.c over libuv): what Base's Timer, sleep, timedwait and Condition waits stand on.
# Base's `Timer`, its `wait`, `close` and callback task are compiled as Base wrote them (julia/base/asyncevent.jl); the
# loop under them is libuv's (src/timer.c uv_timer_start, uv__run_timers, src/unix/core.c uv_run), written in Julia: a
# timer is a handle ordered by when it is due and then by when it started, and one turn of the loop reads the clock, runs
# the timers that are due and then the close callbacks. Where libuv waits in the kernel for the next event (uv__io_poll),
# a module waits in its host: `julia_event.wait(ns)` parks the running stack until `ns` nanoseconds have passed, or until
# the host has an event before then, while the host's own events run (JavaScript Promise Integration, as the switch of
# src/julia/runtime/task.jl).
#
# The loop is held by the scheduler's state only once a program makes a timer, so a module that makes none holds none of
# this and asks its host for no event.

"""A libuv timer handle (uv_timer_t): Base's Timer it calls back, when it is due on the loop's clock, its place among those
due together, and whether it runs."""
@quarantine pin"julia/src/jl_uv.c:172 jl_uv_closeHandle" "libuv's handle of a timer, which Julia's runtime names by its address and a module by its place in the loop's handles" Base.Timer mutable struct jl_uv_timer_t
    const timer::Timer
    due::UInt64
    start_id::UInt64
    active::Bool
end

"""The event loop (uv_loop_t): its clock in milliseconds, its handles by number, the timers running in the order they are
due, the handles whose close callback has not run, and how many timers it has started."""
@quarantine pin"julia/src/jl_uv.c:120 jl_init_uv" "libuv's loop, the one a module's thread has" Base.Vector mutable struct jl_uv_loop_t
    time::UInt64
    const handles::Vector{Union{Nothing,jl_uv_timer_t}}
    const timers::Vector{jl_uv_timer_t}
    const closing::Vector{Int}
    started::UInt64
end

@quarantine pin"julia/src/jl_uv.c:557 jl_global_event_loop" "the program's one loop, made with its first timer" Core.UInt64 @noinline function jl_global_event_loop()::jl_uv_loop_t
    local loop = jl_task_state.events
    loop isa jl_uv_loop_t && return loop
    local made = jl_uv_loop_t(UInt64(0), Union{Nothing,jl_uv_timer_t}[], jl_uv_timer_t[], Int[], UInt64(0))
    jl_task_state.events = made
    return made
end

@quarantine pin"julia/src/jl_uv.c:384 jl_process_events" "the loop's clock, read once a turn (uv__update_time)" Base.div jl_uv_update_time(loop::jl_uv_loop_t)::Nothing =
    (loop.time = div(ccall((:hrtime, "julia"), UInt64, ()), UInt64(1_000_000)); nothing)

# uv_timer_start: libuv keeps its timers in a heap ordered by (due, start_id); this vector holds that order
@quarantine pin"julia/base/asyncevent.jl:116 Timer" "a timer started to be due `ms` milliseconds from the loop's time (uv_timer_start)" Base.insert! function jl_uv_timer_start(loop::jl_uv_loop_t, h::jl_uv_timer_t, ms::UInt64)::Nothing
    local due = loop.time + ms
    h.due = due < ms ? typemax(UInt64) : due
    h.start_id = loop.started
    loop.started += 1
    h.active = true
    local k = length(loop.timers)
    while k > 0 && loop.timers[k].due > h.due
        k -= 1
    end
    insert!(loop.timers, k + 1, h)
    return nothing
end

@quarantine pin"julia/src/jl_uv.c:415 jl_close_uv" "a timer that runs is stopped (uv_timer_stop)" Base.deleteat! function jl_uv_timer_stop(loop::jl_uv_loop_t, h::jl_uv_timer_t)::Nothing
    h.active || return nothing
    h.active = false
    for k in eachindex(loop.timers)
        loop.timers[k] === h && (deleteat!(loop.timers, k); break)
    end
    return nothing
end

# the handle's number, from 1, stands where Julia holds its address
@quarantine pin"julia/base/asyncevent.jl:116 Timer" "a handle of the loop for a new Timer (uv_timer_init)" Base.Timer @noinline function jl_uv_timer_init(t::Timer)::Nothing
    local loop = jl_global_event_loop()
    jl_uv_update_time(loop)
    local h = jl_uv_timer_t(t, UInt64(0), UInt64(0), false)
    local k = 1
    while k <= length(loop.handles) && loop.handles[k] !== nothing
        k += 1
    end
    k > length(loop.handles) ? push!(loop.handles, h) : (loop.handles[k] = h)
    @atomic :monotonic t.handle = Ptr{Cvoid}(k)
    jl_uv_timer_start(loop, h, t.timeout_ms)
    return nothing
end

@quarantine pin"julia/src/jl_uv.c:415 jl_close_uv" "closes a handle: it stops now, and its close callback runs at the end of the loop's turn" Core.Ptr @noinline function jl_close_uv(handle::Ptr{Cvoid})::Nothing
    local loop = jl_global_event_loop()
    local k = Int(UInt(handle))
    local h = loop.handles[k]
    h === nothing && return nothing
    jl_uv_timer_stop(loop, h)
    k in loop.closing || push!(loop.closing, k)
    return nothing
end

# a timer is due: Base's uv_timercb, its handle found
@quarantine pin"julia/base/asyncevent.jl:285 uv_timercb" "a timer that is due is set and wakes its waiters, and closes unless it repeats" Base.notify function jl_uv_timercb(loop::jl_uv_loop_t, t::Timer)::Nothing
    lock(t.cond)
    try
        @atomic :monotonic t.set = true
        if t.interval_ms == 0 && t.isopen
            @atomic :release t.isopen = false
            jl_close_uv(t.handle)
        end
        notify(t.cond, true)
    finally
        unlock(t.cond)
    end
    return nothing
end

# a handle's close is complete: Base's _uv_hook_close, whose memory is the host's collector's
@quarantine pin"julia/src/jl_uv.c:159 jl_uv_call_close_callback" "a closed timer holds no handle and wakes who waits for that" Base.notify function jl_uv_hook_close(t::Timer)::Nothing
    lock(t.cond)
    try
        @atomic :release t.isopen = false
        @atomic :monotonic t.handle = C_NULL
        notify(t.cond, false)
    finally
        unlock(t.cond)
    end
    return nothing
end

"""
    jl_uv_run(loop) -> Bool

One turn of the loop that waits for nothing (`uv_run(loop, UV_RUN_NOWAIT)`): the timers that are due, a repeating one
started again before its callback, then the close callbacks; whether the loop still has a handle to wait for.
"""
@quarantine pin"julia/src/jl_uv.c:384 jl_process_events" "a turn of the event loop" Base.popfirst! function jl_uv_run(loop::jl_uv_loop_t)::Bool
    jl_uv_update_time(loop)
    local before = loop.started
    while !isempty(loop.timers) && loop.timers[1].due <= loop.time && loop.timers[1].start_id < before
        local h = popfirst!(loop.timers)
        h.active = false
        h.timer.interval_ms == 0 || jl_uv_timer_start(loop, h, h.timer.interval_ms)
        jl_uv_timercb(loop, h.timer)
    end
    while !isempty(loop.closing)
        local k = popfirst!(loop.closing)
        local h = loop.handles[k]
        loop.handles[k] = nothing
        h === nothing || jl_uv_hook_close(h.timer)
    end
    return !isempty(loop.timers)
end

# a program's events, by what its scheduler holds: no loop, or one
@quarantine pin"julia/src/jl_uv.c:384 jl_process_events" "a program that made no timer has no event" Core.Nothing jl_run_events(::Nothing)::Bool = false
@quarantine pin"julia/src/jl_uv.c:384 jl_process_events" "one turn of the program's loop" Core.Bool jl_run_events(loop::jl_uv_loop_t)::Bool = jl_uv_run(loop)

# the scheduler has nothing to run: Julia's thread sleeps in uv_run(loop, UV_RUN_ONCE) until an event
@quarantine pin"julia/src/scheduler.c:365 jl_task_get_next" "with no event to come, the wait never ends" Core.Nothing jl_wait_events(::Nothing)::Nothing = jl_wait_forever()
@quarantine pin"julia/src/scheduler.c:365 jl_task_get_next" "the wait for the loop's next event, the first timer's" Core.UInt64 function jl_wait_events(loop::jl_uv_loop_t)::Nothing
    isempty(loop.timers) && jl_wait_forever()
    local due = loop.timers[1].due
    local ms = due > loop.time ? due - loop.time : UInt64(0)
    ccall((:wait, "julia_event"), Cvoid, (Int64,), min(ms, UInt64(9_000_000_000_000)) % Int64 * 1_000_000)
    return nothing
end

@quarantine pin"julia/src/jl_uv.c:384 jl_process_events" "runs the events that are ready, and answers whether more can come" Base.Cint @noinline jl_process_events()::Cint = Cint(jl_run_events(jl_task_state.events))

# one thread runs the loop, so none is kept out of it
@quarantine pin"julia/src/jl_uv.c:145 jl_iolock_begin" "the lock of the event loop, which a module's one thread always holds" Core.Nothing @noinline jl_iolock_begin()::Nothing = nothing
@quarantine pin"julia/src/jl_uv.c:153 jl_iolock_end" "the lock of the event loop, which a module's one thread always holds" Core.Nothing @noinline jl_iolock_end()::Nothing = nothing
