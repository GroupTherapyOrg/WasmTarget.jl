# Julia's weak references and finalizers (julia/src/gc-stock.c, julia/src/gc-common.c) over what the host's garbage collector offers a
# module. WasmGC has neither, so a module asks its host, by the four functions dart's standalone library asks its own by
# (sdk/lib/_internal/wasm/standalone/weak_patch.dart): a weak reference is the host's WeakRef, and what is registered for an object
# lies in the host's WeakMap, dart's Expando, which holds it for as long as the object lives and no longer.
#
# Julia differs, and so does a module:
# - `finalize(x)` runs the finalizers of `x`, as Julia's does. None runs because an object was collected: Julia's collector hands the
#   object back to its finalizer, and no WasmGC host can, its FinalizationRegistry giving a token when the object is already gone.
# - a host's collector clears a WeakRef only between two calls of the module, never while one runs.

@quarantine pin"sdk/lib/_internal/wasm/standalone/embedder.dart:164 weakRefCreate" "the host's weak reference to an object" Core.Any @noinline host_weak_ref_create(@nospecialize(v::Any))::WasmExternRef =
    ccall((:weakRefCreate, "dart"), WasmExternRef, (Any,), v)
@quarantine pin"sdk/lib/_internal/wasm/standalone/embedder.dart:168 weakRefGet" "the object of a host's weak reference, nothing once it is collected" Core.Any @noinline host_weak_ref_get(ref::WasmExternRef)::Any =
    ccall((:weakRefGet, "dart"), Any, (WasmExternRef,), ref)
@quarantine pin"sdk/lib/_internal/wasm/standalone/embedder.dart:178 expandoGet" "what a table of the host's keeps for an object, nothing where it keeps none" Core.Any @noinline host_expando_get(table::WasmExternRef, @nospecialize(o::Any), hash::Int64)::Any =
    ccall((:expandoGet, "dart"), Any, (WasmExternRef, Any, Int64), table, o, hash)
@quarantine pin"sdk/lib/_internal/wasm/standalone/embedder.dart:188 expandoSet" "keeps a value for an object in a table of the host's" Core.Any @noinline host_expando_set(table::WasmExternRef, @nospecialize(o::Any), hash::Int64, @nospecialize(v::Any))::Nothing =
    ccall((:expandoSet, "dart"), Nothing, (WasmExternRef, Any, Int64, Any), table, o, hash, v)

"""
What a WeakRef's one field holds in a module: the host's reference, and the types of the objects it may refer to. `target` is written
with the object and cleared at once, so that the type flow, which follows no object through the host, finds there what a read of the
reference may answer (src/julia/type_flow.jl).
"""
@quarantine pin"julia/src/julia.h:637 jl_weakref_t" "what a WeakRef holds, the host's reference in place of the object" Core.Any mutable struct jl_weak_t
    const ref::WasmExternRef
    target::Any
    function jl_weak_t(@nospecialize(v))
        local w = new(host_weak_ref_create(v), v)
        w.target = nothing
        return w
    end
end

@eval begin
@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "a WeakRef's object, which no constructor of Base's makes" Core.WeakRef jl_alloc_weakref(@nospecialize(held::Any))::WeakRef =
    $(Expr(:new, :WeakRef, :held))
end

# `nothing` is never collected, and is what a cleared reference answers
@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "a new weak reference to an object" Core.WeakRef @noinline jl_gc_new_weakref_th(ptls::Ptr{Cvoid}, @nospecialize(value::Any))::WeakRef =
    jl_alloc_weakref(value === nothing ? nothing : jl_weak_t(value))

@quarantine pin"julia/src/gc-stock.c:369 clear_weak_refs" "the object of a weak reference, which Julia's collector sets to nothing once it is collected and the host's answers so" Core.WeakRef @noinline function jl_weakref_value(w::WeakRef)::Any
    local held = getfield(w, :value)
    # (one the program holds as a constant was made as it compiled: its object is a constant too, and is never collected)
    return held isa jl_weak_t ? host_weak_ref_get(held.ref) : held
end
# read by a name or a position only run time knows, which is checked as any object's is
@quarantine pin"julia/src/builtins.c:994 get_checked_fieldindex" "a WeakRef's one field, named at run time" Core.getfield @noinline jl_weakref_value(w::WeakRef, k::Union{Int64,Symbol})::Any =
    (getfield(w, k); jl_weakref_value(w))

@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "a weak reference turned to another object" Core.WeakRef @noinline jl_weakref_set!(w::WeakRef, @nospecialize(value::Any))::Any =
    (setfield!(w, :value, value === nothing ? nothing : jl_weak_t(value)); value)
@quarantine pin"julia/src/builtins.c:994 get_checked_fieldindex" "a WeakRef's one field, named at run time" Core.getfield @noinline jl_weakref_set!(w::WeakRef, k::Union{Int64,Symbol}, @nospecialize(value::Any))::Any =
    (getfield(w, k); jl_weakref_set!(w, value))

"""
One finalizer of an object, and the one registered before it: the entries of Julia's list (julia/src/julia_threads.h:195
jl_tls_states_t.finalizers) that are the object's, the last registered first, the order they run in.
"""
@quarantine pin"julia/src/julia_threads.h:219 jl_tls_states_t" "an object's finalizers, its entries of jl_tls_states_t.finalizers" Core.Any struct jl_finalizer_t
    finalizer::Any
    next::Union{Nothing,jl_finalizer_t}
end

"""A table of the host's."""
@quarantine pin"sdk/lib/_internal/wasm/standalone/weak_patch.dart:11 Expando" "a table of the host's from objects to what is kept for each" Core.Union struct jl_expando_t
    ref::WasmExternRef
    jl_expando_t(ref::Union{WasmExternRef}) = new(ref)
end

"""The table of every registered object's finalizers, made when the program first registers one."""
@quarantine pin"julia/src/julia_threads.h:219 jl_tls_states_t" "the thread's finalizer list, by object" Core.Union mutable struct jl_finalizers_t
    table::Union{Nothing,jl_expando_t}
end
@quarantine pin"julia/src/julia_threads.h:219 jl_tls_states_t" "the finalizer list of a module's one thread" Core.nothing const ptls_finalizers = jl_finalizers_t(nothing)

# the last finalizer registered for an object
@quarantine pin"julia/src/gc-common.c:193 finalize_object" "the entries of the finalizer list that are an object's" Core.Any function jl_object_finalizers(table::jl_expando_t, @nospecialize(o::Any))::Union{Nothing,jl_finalizer_t}
    local last = host_expando_get(table.ref, o, objectid(o) % Int64)
    return last === nothing ? nothing : last::jl_finalizer_t
end

# The registration of a finalizer, which the builtin Core.finalizer makes (julia/src/builtins.c:2078 jl_f_finalizer calls
# jl_gc_add_finalizer_ with the object and the function, ignoring the two operands Julia's inlining pass may append). In a closed
# world exactly where a statement of the program calls the builtin (src/julia/subset.jl reached_runtime_ports)
@quarantine pin"julia/src/builtins.c:2078 jl_f_finalizer" "the builtin Core.finalizer registers an object's finalizer, which runs before those it has" Core.Any @noinline function jl_gc_add_finalizer_(@nospecialize(v::Any), @nospecialize(f::Any))::Nothing
    local table = ptls_finalizers.table
    if table === nothing
        table = jl_expando_t(Runtime.expando_create())
        ptls_finalizers.table = table
    end
    host_expando_set(table.ref, v, objectid(v) % Int64, jl_finalizer_t(f, jl_object_finalizers(table, v)))
    return nothing
end

# Julia's thread state, Core.getptls's foreign call (julia/base/boot.jl:486, `ccall(:jl_get_ptls_states, Ptr{Cvoid}, ())`):
# julia/src/threading.c:52 jl_get_ptls_states answers the address of the current task's jl_tls_states_t. A module runs one thread, and
# the one field of its state a program reaches is its finalizers, so its address is theirs: the managed pointer whose base is
# ptls_finalizers (jl_value_ptr's, src/julia/classes.jl object_pointer_base)
@quarantine pin"julia/src/threading.c:52 jl_get_ptls_states" "Core.getptls's foreign call answers the address of the current thread's state (julia/src/julia_threads.h:219 jl_tls_states_t), whose finalizers a module's one thread holds as ptls_finalizers; its address is theirs" Base.pointer_from_objref @noinline jl_get_ptls_states()::Ptr{Cvoid} = pointer_from_objref(ptls_finalizers)

# A C function registered as a finalizer (julia/base/gcutils.jl:90 finalizer of a Ptr{Cvoid}, BigInt's
# `finalizer(cglobal((:__gmpz_clear, libgmp)), b)`, julia/base/gmp.jl:71), its address in place of the function. BigInt's frees limbs
# the collector frees here (src/julia/runtime/gmp.jl), so none is registered and a BigInt costs its program no call of the host
@quarantine pin"julia/src/gc-common.c:451 jl_gc_add_ptr_finalizer" "a finalizer that is a C function, by its address" Core.Any @noinline function jl_gc_add_ptr_finalizer(ptls::Ptr{Cvoid}, @nospecialize(v::Any), f::Ptr{Cvoid})::Nothing
    v isa BigInt || jl_gc_add_finalizer_(v, f)
    return nothing
end

# What a finalizer raises is reported and goes no further. Julia shows the exception and its backtrace; a module names it, with an
# ErrorException's own text, as a log record does (src/patch/logging.jl logging_error)
@quarantine pin"julia/src/gc-common.c:169 run_finalizer" "runs one finalizer of an object" Core.Any function run_finalizer(@nospecialize(o::Any), @nospecialize(f::Any))::Nothing
    f isa Ptr{Cvoid} && error("a finalizer that is a C function's address, which a module cannot call")
    try
        f(o)
    catch err
        print(Core.stderr, "error in running finalizer: ", err isa ErrorException ? string("ErrorException(msg=\"", err.msg, "\")") : string(nameof(typeof(err))), "\n")
    end
    return nothing
end

@quarantine pin"julia/src/gc-common.c:479 jl_finalize_th" "runs an object's finalizers now, the last registered first (gc-common.c:128), each forgotten first" Core.Any @noinline function jl_finalize_th(ct::Task, @nospecialize(o::Any))::Nothing
    local table = ptls_finalizers.table
    table === nothing && return nothing
    local entry = jl_object_finalizers(table, o)
    entry === nothing && return nothing
    host_expando_set(table.ref, o, objectid(o) % Int64, nothing)
    while entry !== nothing
        run_finalizer(o, entry.finalizer)
        entry = entry.next
    end
    return nothing
end

# The host collects when it likes; a program cannot make it (JavaScript has no such call), so `GC.gc()` asks for nothing
@quarantine pin"julia/src/gc-stock.c:3419 jl_gc_collect" "a collection asked for, which a module's host makes when it likes" Core.Nothing @noinline jl_gc_collect(collection::Cint)::Nothing = nothing
