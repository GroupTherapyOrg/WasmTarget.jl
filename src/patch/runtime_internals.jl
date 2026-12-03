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
@quarantine pin"julia/base/threadingconstructs.jl:60 nthreads" "julia/base/threadingconstructs.jl:60 Threads.nthreads(pool) queries the runtime pool thread count; WasmGC has 1 default thread and 0 interactive threads" Base.Threads.nthreads @overlay METHOD_TABLE @inline Base.Threads.nthreads(pool::Symbol)::Int = pool === :default ? 1 : 0
@quarantine pin"julia/base/threadingconstructs.jl:36 threadid" "julia/base/threadingconstructs.jl:36 Threads.threadid() reads the current thread id from TLS; WasmGC is single-threaded so threadid() folds to 1" Base.Threads.threadid @overlay METHOD_TABLE @inline Base.Threads.threadid()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:47 maxthreadid" "julia/base/threadingconstructs.jl:47 Threads.maxthreadid() queries the runtime max thread id; WasmGC is single-threaded so maxthreadid() folds to 1" Base.Threads.maxthreadid @overlay METHOD_TABLE @inline Base.Threads.maxthreadid()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:124 nthreadpools" "julia/base/threadingconstructs.jl:124 Threads.nthreadpools() queries the runtime thread pool count; WasmGC has 1 thread pool" Base.Threads.nthreadpools @overlay METHOD_TABLE @inline Base.Threads.nthreadpools()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:136 threadpoolsize" "julia/base/threadingconstructs.jl:136 Threads.threadpoolsize() queries the default thread pool size; WasmGC has 1 thread" Base.Threads.threadpoolsize @overlay METHOD_TABLE @inline Base.Threads.threadpoolsize()::Int = 1
@quarantine pin"julia/base/threadingconstructs.jl:136 threadpoolsize" "julia/base/threadingconstructs.jl:136 Threads.threadpoolsize(pool) queries the named thread pool size; WasmGC has 1 default thread and 0 in other pools" Base.Threads.threadpoolsize @overlay METHOD_TABLE @inline Base.Threads.threadpoolsize(pool::Symbol)::Int = pool === :default ? 1 : 0
@quarantine pin"julia/base/threadingconstructs.jl:169 ngcthreads" "julia/base/threadingconstructs.jl:169 Threads.ngcthreads() queries the runtime GC thread count; WasmGC uses host GC with 1 logical thread" Base.Threads.ngcthreads @overlay METHOD_TABLE @inline Base.Threads.ngcthreads()::Int = 1

# Base.tail(x::Tuple) calls argtail(x...) (julia/base/essentials.jl:522); for 3+ homogeneous elements
# Julia's vararg specialization limit widens argtail(T, T, T, T) to argtail(T, T, Vararg{T}), leaving
# a non-dispatch dynamic invoke that TrimVerifier rejects (e.g. s in ("replicate", "circular", ...)).
# Indexing getfield(x, i + 1) via ntuple specializes every fixed-length tuple with zero splatting.
@quarantine pin"julia/base/essentials.jl:522 tail" "julia/base/essentials.jl:522 Base.tail(x::Tuple) calls argtail(x...), which Julia's vararg specialization limit widens to Vararg{T} for 3+ homogeneous elements and leaves as an unresolved dynamic invoke in TrimVerifier; building the tail via ntuple over getfield specializes every fixed-length tuple without splatting" Base.tail @consistent_overlay METHOD_TABLE @inline function Base.tail(x::Tuple)::Tuple
    local n = nfields(x)
    n == 0 && throw(ArgumentError("Cannot call tail on an empty tuple."))
    return ntuple(i -> getfield(x, i + 1), Val(n - 1))
end
