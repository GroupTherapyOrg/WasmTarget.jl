# An object's id by overlay: Base's objectid calls Julia's runtime jl_object_id through a ccall
# (julia/base/runtime_internals.jl:854), which no host supplies, so the method is replaced in WasmTarget's
# overlay method table (METHOD_TABLE, src/julia/interpreter.jl) by the runtime's function ported
# (src/julia/runtime/hashing.jl jl_object_id), specialized on the value's type. The overlay is
# consistent: natively Base's own method answers, and a fold of objectid of a constant (@_total_meta) is
# Base's, which the module keeps for that constant (src/julia/runtime/hashing.jl image_slot!); a mutable
# object's id in a module is its identity's (jl_object_id_identity: a serial stands where Julia hashes an
# address); a value whose id the port does not compute (a type value's, a Module's, a SimpleVector's)
# reaches Base's ccall, natively the runtime's answer and in a module a located rejection where it is
# reached. How a module differs from native: an immutable
# value's id is seeded by its type's hash, the compiling process's folded in as a constant
# (src/julia/runtime/hashing.jl datatype_hash), so the module behaves as a build in which that hash was
# fixed at compile time; for a type of a module made at run time, whose hash differs in every process
# (julia/src/module.c:512 build_id), the id answers as native Julia only against the compiling process.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

# Its effects: Base's own, @_total_meta (julia/base/essentials.jl:192), written `:total` (julia/base/expr.jl:735, the
# same set: consistent, effect-free, nothrow, terminating, no task state, no memory but its own, no undefined behavior,
# no return-type call). nothrow holds in a module as natively: the one way the port could stop, its identity counter
# spent, is Julia's runtime fatal (src/runtime/common/object_patch.jl Object__object_hash_code: jl_no_exc_handler, the
# text to the host, then the trap), which is no exception, so no `try` of the program is there to keep. Folding is
# unchanged.
@quarantine pin"julia/base/runtime_internals.jl:854 objectid" "julia/base/runtime_internals.jl:854 objectid calls the runtime's jl_object_id through a ccall under @_total_meta; WasmGC calls the runtime's function ported, under the same effects, :total: its one stop, the spent identity counter, is fatal, never an exception" Base.objectid @consistent_overlay METHOD_TABLE @assume_effects :total function Base.objectid(x)::UInt
    return jl_object_id(x)
end

# Single-threaded WasmGC execution model (D57): WebAssembly GC modules execute on a single thread.
# Base.Threads.nthreads/threadid/maxthreadid/nthreadpools/threadpoolsize/ngcthreads call into the
# C runtime (jl_nthreads, jl_threadid, etc.), which WasmGC does not supply and which native Julia
# cannot constant-fold. Overlaying them in METHOD_TABLE as pure constants lets Julia's optimizer
# dead-code-eliminate multi-threaded branches (e.g. ImageFiltering CPUThreads, @threads, Channels)
# at compile time without mutating Base.
@quarantine pin"julia/base/threadingconstructs.jl:60 nthreads" "julia/base/deprecated.jl:470 Threads.nthreads() queries the runtime thread count; WasmGC is single-threaded so nthreads() folds to 1, allowing multi-threaded branches to be dead-code-eliminated at compile time" Base.Threads.nthreads @overlay METHOD_TABLE @inline Base.Threads.nthreads()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:60 nthreads" "julia/base/threadingconstructs.jl:60 Threads.nthreads(pool) queries the runtime pool thread count; WasmGC has 1 default thread and 0 interactive threads" Base.Threads.nthreads @overlay METHOD_TABLE @inline Base.Threads.nthreads(pool::Symbol)::Int = Base.Threads.threadpoolsize(pool)
@quarantine pin"julia/base/threadingconstructs.jl:36 threadid" "julia/base/threadingconstructs.jl:36 Threads.threadid() reads the current thread id from TLS; WasmGC is single-threaded so threadid() folds to 1" Base.Threads.threadid @overlay METHOD_TABLE @inline Base.Threads.threadid()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:47 maxthreadid" "julia/base/threadingconstructs.jl:47 Threads.maxthreadid() queries the runtime max thread id; WasmGC is single-threaded so maxthreadid() folds to 1" Base.Threads.maxthreadid @overlay METHOD_TABLE @inline Base.Threads.maxthreadid()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:124 nthreadpools" "julia/base/threadingconstructs.jl:124 Threads.nthreadpools() queries the runtime thread pool count; WasmGC has the two that Julia always sets up (threading.c:720), of which :interactive has no thread" Base.Threads.nthreadpools @overlay METHOD_TABLE @inline Base.Threads.nthreadpools()::Int = 2
@quarantine pin"julia/base/threadingconstructs.jl:136 threadpoolsize" "julia/base/threadingconstructs.jl:136 Threads.threadpoolsize() queries the default thread pool size; WasmGC has 1 thread" Base.Threads.threadpoolsize @overlay METHOD_TABLE @inline Base.Threads.threadpoolsize()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:136 threadpoolsize" "julia/base/threadingconstructs.jl:136 Threads.threadpoolsize(pool) queries the named thread pool size; WasmGC has 1 default thread and 0 in other pools" Base.Threads.threadpoolsize @overlay METHOD_TABLE @inline Base.Threads.threadpoolsize(pool::Symbol)::Int =
    pool === :default ? 1 : pool === :interactive ? 0 : pool === :foreign ? error("Threadpool size of `:foreign` is indeterminant") : error("invalid threadpool specified")
@quarantine pin"julia/base/threadingconstructs.jl:169 ngcthreads" "julia/base/threadingconstructs.jl:169 Threads.ngcthreads() queries the runtime GC thread count; WasmGC uses host GC with 1 logical thread" Base.Threads.ngcthreads @overlay METHOD_TABLE @inline Base.Threads.ngcthreads()::Int = 1

@quarantine pin"julia/base/threadingconstructs.jl:62 _nthreads_in_pool" "a module has one thread, of the default pool, whose id is 1; Base reads the runtime's jl_n_threads_per_pool" Base.Threads._nthreads_in_pool @overlay METHOD_TABLE @inline Base.Threads._nthreads_in_pool(tpid::Int8)::Int = tpid == 1 ? 1 : 0

@quarantine pin"julia/base/atomics.jl:465 atomic_fence" "Base's fence orders one thread's writes for another's reads; a module has one thread" Base.Threads.atomic_fence @overlay METHOD_TABLE @inline Base.Threads.atomic_fence()::Nothing = nothing

# Threads.Atomic, whose every access Base writes in LLVM's IR (llvmcall): on a module's one thread each is the plain read
# and write of its field, as LLVM's own WebAssembly backend makes them for a target without threads (atomic_access_plain,
# src/julia/nir.jl). A read is consistent: natively Base's own answers it. Base's atomic_add!, atomic_sub!, atomic_max! and
# atomic_min! of a float are its own loops over atomic_cas!
# (Julia 1.13 writes them as operations of the field itself)
@static if VERSION < v"1.13-"
@quarantine pin"julia/base/atomics.jl:123 atomic_cas!" "an atomic's read, Base's llvmcall load, is the field's" Base.getindex @consistent_overlay METHOD_TABLE @inline function Base.getindex(x::Base.Threads.Atomic{T})::T where {T<:Base.Threads.AtomicTypes}
    return getfield(x, :value)
end
@quarantine pin"julia/base/atomics.jl:336 setindex!" "an atomic's write, Base's llvmcall store, is the field's" Base.setindex! @overlay METHOD_TABLE @inline function Base.setindex!(x::Base.Threads.Atomic{T}, v::T)::Nothing where {T<:Base.Threads.AtomicTypes}
    setfield!(x, :value, v)
    return nothing
end
# Base's compares the bits, which egal does
@quarantine pin"julia/base/atomics.jl:123 atomic_cas!" "Base's cmpxchg: the field written where it holds `cmp`, what it held returned" Base.Threads.atomic_cas! @overlay METHOD_TABLE @inline function Base.Threads.atomic_cas!(x::Base.Threads.Atomic{T}, cmp::T, new::T)::T where {T<:Base.Threads.AtomicTypes}
    local old = getfield(x, :value)
    old === cmp && setfield!(x, :value, new)
    return old
end
@quarantine pin"julia/base/atomics.jl:147 atomic_xchg!" "Base's atomicrmw xchg: the field rewritten, what it held returned" Base.Threads.atomic_xchg! @overlay METHOD_TABLE @inline function Base.Threads.atomic_xchg!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Base.Threads.AtomicTypes}
    local old = getfield(x, :value)
    setfield!(x, :value, v)
    return old
end
@quarantine pin"julia/base/atomics.jl:171 atomic_add!" "Base's atomicrmw add: the field rewritten, what it held returned" Base.Threads.atomic_add! @overlay METHOD_TABLE @inline function Base.Threads.atomic_add!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Base.Threads.IntTypes}
    local old = getfield(x, :value)
    setfield!(x, :value, old + v)
    return old
end
@quarantine pin"julia/base/atomics.jl:195 atomic_sub!" "Base's atomicrmw sub: the field rewritten, what it held returned" Base.Threads.atomic_sub! @overlay METHOD_TABLE @inline function Base.Threads.atomic_sub!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Base.Threads.IntTypes}
    local old = getfield(x, :value)
    setfield!(x, :value, old - v)
    return old
end
@quarantine pin"julia/base/atomics.jl:218 atomic_and!" "Base's atomicrmw and: the field rewritten, what it held returned" Base.Threads.atomic_and! @overlay METHOD_TABLE @inline function Base.Threads.atomic_and!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Union{Base.Threads.IntTypes,Bool}}
    local old = getfield(x, :value)
    setfield!(x, :value, old & v)
    return old
end
@quarantine pin"julia/base/atomics.jl:241 atomic_nand!" "Base's atomicrmw nand: the field rewritten, what it held returned" Base.Threads.atomic_nand! @overlay METHOD_TABLE @inline function Base.Threads.atomic_nand!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Base.Threads.IntTypes}
    local old = getfield(x, :value)
    setfield!(x, :value, ~(old & v))
    return old
end
@quarantine pin"julia/base/atomics.jl:264 atomic_or!" "Base's atomicrmw or: the field rewritten, what it held returned" Base.Threads.atomic_or! @overlay METHOD_TABLE @inline function Base.Threads.atomic_or!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Union{Base.Threads.IntTypes,Bool}}
    local old = getfield(x, :value)
    setfield!(x, :value, old | v)
    return old
end
@quarantine pin"julia/base/atomics.jl:287 atomic_xor!" "Base's atomicrmw xor: the field rewritten, what it held returned" Base.Threads.atomic_xor! @overlay METHOD_TABLE @inline function Base.Threads.atomic_xor!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Union{Base.Threads.IntTypes,Bool}}
    local old = getfield(x, :value)
    setfield!(x, :value, xor(old, v))
    return old
end
@quarantine pin"julia/base/atomics.jl:310 atomic_max!" "Base's atomicrmw max: the field rewritten, what it held returned" Base.Threads.atomic_max! @overlay METHOD_TABLE @inline function Base.Threads.atomic_max!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Union{Base.Threads.IntTypes,Bool}}
    local old = getfield(x, :value)
    setfield!(x, :value, max(old, v))
    return old
end
@quarantine pin"julia/base/atomics.jl:333 atomic_min!" "Base's atomicrmw min: the field rewritten, what it held returned" Base.Threads.atomic_min! @overlay METHOD_TABLE @inline function Base.Threads.atomic_min!(x::Base.Threads.Atomic{T}, v::T)::T where {T<:Union{Base.Threads.IntTypes,Bool}}
    local old = getfield(x, :value)
    setfield!(x, :value, min(old, v))
    return old
end
end

# No finalizer runs in a module but where the program asks (finalize, src/julia/runtime/gc.jl
# ptls_finalizers), so there is none to hold back while a lock is held, and no thread to stop at a safepoint or to wake
@quarantine pin"julia/base/gcutils.jl:158 enable_finalizers" "a module runs no finalizer, so none waits to run" Base.GC.enable_finalizers @overlay METHOD_TABLE @inline Base.GC.enable_finalizers()::Nothing = nothing
@quarantine pin"julia/base/gcutils.jl:165 disable_finalizers" "a module runs no finalizer, so there is none to hold back" Base.GC.disable_finalizers @overlay METHOD_TABLE @inline Base.GC.disable_finalizers()::Nothing = nothing
@quarantine pin"julia/base/gcutils.jl:182 in_finalizer" "a module runs no finalizer" Base.GC.in_finalizer @overlay METHOD_TABLE @inline Base.GC.in_finalizer()::Bool = false
@quarantine pin"julia/base/gcutils.jl:264 safepoint" "the host collects garbage between a module's instructions" Base.GC.safepoint @overlay METHOD_TABLE @inline Base.GC.safepoint()::Nothing = nothing
@quarantine pin"julia/base/locks-mt.jl:64 unlock" "a released spin lock wakes no other thread on one thread (julia/base/locks-mt.jl:69 jl_cpu_wake)" Base.unlock @consistent_overlay METHOD_TABLE @inline function Base.unlock(l::Base.Threads.SpinLock)::Nothing
    if (@atomicswap :release l.owned = 0) == 0
        error("unlock count must match lock count")
    end
    return nothing
end
# a held spin lock is never released while its waiter runs on the one thread: Julia's thread would spin forever
@quarantine pin"julia/base/locks-mt.jl:41 lock" "a spin lock taken twice on one thread can never be had" Base.lock @overlay METHOD_TABLE @inline function Base.lock(l::Base.Threads.SpinLock)::Nothing
    (@inline trylock(l)) || error("deadlock: a spin lock taken twice on the one thread")
    return nothing
end

# Base's work queues are the process's, one per thread, made when it starts; a module's one thread has its own
@quarantine pin"julia/base/task.jl:940 StickyWorkqueue" "the tasks ready to run on the module's one thread" Base.StickyWorkqueue const _workqueue = Base.StickyWorkqueue()
@quarantine pin"julia/base/task.jl:945 workqueue_for" "a module runs one thread, whose queue this is, where Base keeps one per thread" Base.workqueue_for @overlay METHOD_TABLE @inline Base.workqueue_for(tid::Int)::Base.StickyWorkqueue = _workqueue

@static if VERSION < v"1.13-"
# Base's own body, its global `checktaskempty` read as the function Base sets it to
@quarantine pin"julia/base/task.jl:1213 poptask" "Base passes the global checktaskempty, which a program may set again; a module passes the function it is set to" Base.poptask @overlay METHOD_TABLE @noinline function Base.poptask(W::Base.StickyWorkqueue)::Nothing
    local task = Base.trypoptask(W)
    if !(task isa Task)
        task = ccall(:jl_task_get_next, Ref{Task}, (Any, Any, Any), Base.trypoptask, W, Base.Partr.multiq_check_empty)
    end
    Base.set_next_task(task)
    return nothing
end
else
# Julia 1.13 has poptask's body in `wait` itself. Left out is its switch to a scheduler's task from one that is done, which frees that one's
# stack while the thread sleeps: here a stack is the host's, and a task that ends leaves it
@quarantine pin"julia/base/task.jl:1222 wait" "Base passes the global checktaskempty, which a program may set again; a module passes the function it is set to" Base.wait @overlay METHOD_TABLE function Base.wait()::Any
    local ct = current_task()
    Base.record_running_time!(ct)
    GC.safepoint()
    istaskdone(ct) || Base.process_events()
    local W = Base.workqueue_for(Threads.threadid())
    local task = Base.trypoptask(W)
    if task === nothing
        task = ccall(:jl_task_get_next, Ref{Task}, (Any, Any, Any), Base.trypoptask, W, Base.Partr.multiq_check_empty)
    end
    Base.set_next_task(task)
    return Base.try_yieldto(Base.ensure_rescheduled)
end
end

# Base's own body, its warning written by print where Base calls C's printf
@quarantine pin"julia/base/task.jl:1194 trypoptask" "Base warns of a task queued twice through jl_safe_printf, a C varargs function no wasm import can be" Base.trypoptask @overlay METHOD_TABLE function Base.trypoptask(W::Base.StickyWorkqueue)::Union{Nothing,Task}
    while !isempty(W)
        local t = popfirst!(W)
        if t._state !== Base.task_state_runnable
            print(Core.stderr, "\nWARNING: Workqueue inconsistency detected: popfirst!(Workqueue).state !== :runnable\n")
            continue
        end
        return t
    end
    return Base.Partr.multiq_deletemin()
end

# Base.tail(x::Tuple) calls argtail(x...) (julia/base/essentials.jl:522); for 3+ homogeneous elements
# Julia's vararg specialization limit widens argtail(T, T, T, T) to argtail(T, T, Vararg{T}), leaving
# a non-dispatch dynamic invoke that TrimVerifier rejects (e.g. s in ("replicate", "circular", ...)).
# Indexing getfield(x, i + 1) via ntuple specializes every fixed-length tuple with zero splatting.
@quarantine pin"julia/base/essentials.jl:522 tail" "julia/base/essentials.jl:522 Base.tail(x::Tuple) calls argtail(x...), which Julia's vararg specialization limit widens to Vararg{T} for 3+ homogeneous elements and leaves as an unresolved dynamic invoke in TrimVerifier; building the tail via ntuple over getfield specializes every fixed-length tuple without splatting" Base.tail @consistent_overlay METHOD_TABLE @inline function Base.tail(x::Tuple)::Tuple
    local n = nfields(x)
    n == 0 && throw(ArgumentError("Cannot call tail on an empty tuple."))
    # one whose length its type does not say: its values listed, a tuple of one type whatever their number
    known_constant(n) || return Base._ntuple(i -> getfield(x, i + 1), n - 1)
    return ntuple(i -> getfield(x, i + 1), Val(n - 1))
end

# Base's Timer over the module's event loop (src/julia/runtime/jl_uv.jl): its constructor as Base's, the libuv handle it
# allocates, starts and has finalized the loop's own. Its other methods are Base's, on the fields it has
@eval begin
@quarantine pin"julia/base/asyncevent.jl:116 Timer" "Base's constructor allocates a libuv handle and starts it; a module's is its event loop's" Base.Timer @overlay METHOD_TABLE function Base.Timer(timeout::Real; interval::Real = 0.0)::Timer
    timeout ≥ 0 || throw(ArgumentError("timer cannot have negative timeout of $timeout seconds"))
    interval ≥ 0 || throw(ArgumentError("timer cannot have negative repeat interval of $interval seconds"))
    # libuv has a tendency to timeout 1 ms early, so we need +1 on the timeout (in milliseconds), unless it is zero
    local timeoutms = ceil(UInt64, timeout * 1000) + !iszero(timeout)
    local intervalms = ceil(UInt64, interval * 1000)
    local this = $(Expr(:new, Timer, C_NULL, :(Base.ThreadSynchronizer()), true, false, :timeoutms, :intervalms))
    jl_uv_timer_init(this)
    return this
end
end

# Base counts the tasks waiting on a handle so that its finalizer does not free one in use; a module's handles are the
# loop's, which holds each until it is closed
@quarantine pin"julia/base/libuv.jl:62 preserve_handle" "a handle waited on is held by the event loop" Base.preserve_handle @overlay METHOD_TABLE @inline Base.preserve_handle(@nospecialize(x))::Nothing = nothing
@quarantine pin"julia/base/libuv.jl:69 unpreserve_handle" "a handle waited on is held by the event loop" Base.unpreserve_handle @overlay METHOD_TABLE @inline Base.unpreserve_handle(@nospecialize(x))::Nothing = nothing

# `a => b` makes a Pair{typeof(a), typeof(b)}. The type of a type value is its kind, one of four, which a specialization on
# Type{T} does not name (a type equal to T may be of another kind), so Julia makes the pair's type as it runs. Each kind
# is asked for in turn here, so each pair's type is one the module knows
@quarantine pin"julia/src/builtins.c:524 jl_f_typeof" "a pair of a value and a type, its type by the type's kind" Core.TypeofBottom function _pair_of_kind(::Type{A}, a, b::Type)::Pair where {A}
    b isa DataType && return Pair{A,DataType}(a, b)
    b isa Union && return Pair{A,Union}(a, b)
    b isa UnionAll && return Pair{A,UnionAll}(a, b)
    return Pair{A,Core.TypeofBottom}(a, b)
end
@quarantine pin"julia/src/builtins.c:524 jl_f_typeof" "a pair whose second value is a type" Core.Pair @overlay METHOD_TABLE Core.Pair(a, b::Type)::Pair = _pair_of_kind(typeof(a), a, b)
@quarantine pin"julia/src/builtins.c:524 jl_f_typeof" "a pair whose first value is a type" Core.Pair @overlay METHOD_TABLE function Core.Pair(a::Type, b)::Pair
    a isa DataType && return Pair{DataType,typeof(b)}(a, b)
    a isa Union && return Pair{Union,typeof(b)}(a, b)
    a isa UnionAll && return Pair{UnionAll,typeof(b)}(a, b)
    return Pair{Core.TypeofBottom,typeof(b)}(a, b)
end
@quarantine pin"julia/src/builtins.c:524 jl_f_typeof" "a pair of two types" Core.Pair @overlay METHOD_TABLE function Core.Pair(a::Type, b::Type)::Pair
    a isa DataType && return _pair_of_kind(DataType, a, b)
    a isa Union && return _pair_of_kind(Union, a, b)
    a isa UnionAll && return _pair_of_kind(UnionAll, a, b)
    return _pair_of_kind(Core.TypeofBottom, a, b)
end

# whether a type's values are stored where they are held: a question to Julia's runtime about a type. The layout of a Memory of them, which
# Base reads as a constant, holds the same answer of the same C function (julia/src/datatype.c:531 jl_get_genericmemory_layout), for each type a
# call may give
@quarantine pin"julia/base/array.jl:198 allocatedinline" "Base asks the runtime of any type; a method for each type has the answer its Memory's layout holds" Base.allocatedinline @consistent_overlay METHOD_TABLE @noinline function Base.allocatedinline(::Type{T})::Bool where {T}
    Base.@assume_effects :total
    return Base.datatype_arrayelem(Memory{T}) != 1
end

# the size of a type only run time knows, which Julia's runtime reads off the type's layout (julia/src/builtins.c:530 jl_f_sizeof), and its
# errors: a method for each type has the answer its layout holds, as allocatedinline above. A type known at compile time is Julia's own constant
@quarantine pin"julia/base/essentials.jl:783 sizeof" "Core.sizeof of a type is the C runtime's, which reads the type's layout, a host address: its steps, of a type each" Base.sizeof @consistent_overlay METHOD_TABLE function Base.sizeof(::Type{T})::Int where {T}
    T === Union{} && throw(ErrorException("The empty type does not have a definite size since it does not have instances."))
    # (a Union is stored in place where each member is plain bits, with room for the largest)
    T isa Union && Base.isbitsunion(T) && return max(Base.sizeof(T.a), Base.sizeof(T.b))
    local inner = Base.unwrap_unionall(T)
    inner isa DataType || throw(ErrorException("Argument is an abstract type and does not have a definite size."))
    if !(T isa DataType) || !isconcretetype(T)
        local open = open_size(T)
        open >= 0 && return open
        isabstracttype(inner) && throw(ErrorException(string("Abstract type ", inner.name.name, " does not have a definite size.")))
        throw(ErrorException(string("Argument is an incomplete ", inner.name.name, " type and does not have a definite size.")))
    end
    Base.datatype_nfields(T) == 0 && Base.datatype_npointers(T) > 0 &&
        throw(ErrorException(string("Type ", inner.name.name, " does not have a definite size.")))
    return Int(Base.datatype_layoutsize(T))
end

# Whether a function has a method for some types: Base asks as the program runs, in one body for every function and every tuple of types. A
# module's methods are known when it is compiled, and inference answers where it knows both (tfuncs.jl:3171 _hasmethod_tfunc): Base's body,
# compiled for each
@quarantine pin"julia/base/reflection.jl:1027 hasmethod" "Base's hasmethod asks for the method as the program runs; a module's methods are known when it is compiled" Base.hasmethod @overlay METHOD_TABLE function Base.hasmethod(f::F, t::Type{T})::Bool where {F,T<:Tuple}
    @inline
    return Core._hasmethod(Base.signature_type(f, t))
end
