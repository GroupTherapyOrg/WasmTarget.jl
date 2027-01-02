# What Julia's Base asks of its C runtime, answered in the page. The names are C's.

text_of(@nospecialize(p))::String = p isa String ? p : p isa Symbol ? String(p) : p isa PPtr ? c_string(p) : p isa PObj ? text_of(p.f[1]) : p isa PBits ? c_string(of_bits(T_.PtrNothing, p.bits)::PPtr) : err(:ErrorException, "a string was expected")
function c_string(p::PPtr)::String
    local whole = p.base
    whole isa String && p.at == 0 && return whole
    local n = 0
    while get_byte(p.base, p.at + n) != 0x00; n += 1; end
    return bytes_string(p, n)
end
function bytes_string(p::PPtr, n::Int)::String
    local b = Vector{UInt8}(undef, n)
    for i in 1:n; b[i] = get_byte(p.base, p.at + i - 1); end
    return String(b)
end
as_ptr(@nospecialize(x))::PPtr = x isa PPtr ? x : x isa PBits ? of_bits(T_.PtrNothing, x.bits) : x isa PMem || x isa String || x isa PObj ? PPtr(T_.PtrNothing, x, 0) : err(:ErrorException, "a pointer was expected")
"The page's output."
const OUTPUT = IOBuffer()

const ERRNO = Ref(Int32(0))
"C's strtod: the longest number the text begins with, and its length."
function c_strtod(p::PPtr)::Tuple{Float64,Int}
    local n = 0
    while Char(get_byte(p.base, p.at + n)) in "0123456789abcdefABCDEFxXpP+-.infINFtyTY"; n += 1; end
    for k in n:-1:1
        local s = bytes_string(p, k)
        local x = tryparse(Float64, s)
        x === nothing && continue
        (isinf(x) || iszero(x) && any(in("123456789"), first(split(lowercase(s), 'e')))) && (ERRNO[] = Int32(Libc.ERANGE))
        return x, k
    end
    return 0.0, 0
end
"What a name stands for in a world (`Core.BindingPartition`)."
function partition(b::PBinding, world::UInt64)::PObj
    b.kind == GUARD && resolve(b)                             # (a name that a `using` brings in: jl_resolve_implicit_import)
    world == UInt64(1) && b.how & FROM_THE_START == 0 && return PObj(T_.BindingPartition, Any[nothing, UInt64(0), UInt64(1), b, UInt64(9)])
    # (a constant that has no value yet is of a kind of its own, and one that a `using` brings in is reached through its binding: inference makes a
    # constant of what it finds here)
    b.kind == CONST && b.value isa Undef && return PObj(T_.BindingPartition, Any[UNDEF, UInt64(0), typemax(UInt64), b, UInt64(10)])
    b.kind == IMPORT && b.how == 4 && resolve(b).value isa Undef && return PObj(T_.BindingPartition, Any[b.target, UInt64(0), typemax(UInt64), b, UInt64(3)])
    local how = b.how >= 0 ? b.how & 31 : b.kind == CONST ? 0 : b.kind == GLOBAL ? (b.value isa Undef ? 8 : 2) : b.kind == IMPORT ? 5 : 9
    return PObj(T_.BindingPartition, Any[b.kind == IMPORT ? (b.how == 4 ? resolve(b).value : b.target) : b.kind == CONST ? b.value : b.type, UInt64(0), typemax(UInt64), b, UInt64(how)])
end
const CATEGORIES = String["Cn", "Lu", "Ll", "Lt", "Lm", "Lo", "Mn", "Mc", "Me", "Nd", "Nl", "No", "Pc", "Pd", "Ps", "Pe", "Pi", "Pf", "Po", "Sm", "Sc", "Sk", "So", "Zs", "Zl", "Zp", "Cc", "Cf", "Cs", "Co"]
const NOT_IN_A_PAGE = Dict{Symbol,String}(
    :jl_spawn => "a page cannot start other programs", :uv_spawn => "a page cannot start other programs",
    :jl_get_llvmf_defn => "a page has no LLVM: its functions become WebAssembly directly", :jl_dump_method_asm => "a page has no machine code to show: its functions are WebAssembly",
    
    :uv_tcp_init => "a page has no sockets", :uv_getaddrinfo => "a page has no sockets", :uv_pipe_open => "a page cannot open a pipe", :jl_uv_unix_fd_is_watched => "a page cannot watch files")
"What a C function gave, as the number its caller says it is: compiled code counts on that."
function answer_of(@nospecialize(v), @nospecialize(rt), n::Symbol)
    rt isa PData && rt.name.primitive > 0 && rt.name !== T_.Ptr || return v
    type_of(v) === rt && return v
    v isa Union{Bool,Int8,UInt8,Int16,UInt16,Int32,UInt32,Int64,UInt64} || err(:ErrorException, string("the page's C function `", n, "` gave no number"))
    return of_bits(rt, prim_bits(v))
end
"For code written ahead, which calls none but the page's own."
function foreign_here(n::Symbol, a::Vector{Any}, fr::Frame)
    local out = foreign(n, a, fr)
    out === NOT_OURS && err(:ErrorException, string("the page has no C function `", n, "`"))
    return out
end
function foreign(n::Symbol, a::Vector{Any}, fr::Frame)      # a[1] is the type of the result
    local rt = a[1]
    if n === :jl_string_ptr || n === :jl_symbol_name
        return PPtr(ptype(rt) && rt isa PData && rt.name === T_.Ptr ? rt : T_.PtrNothing, a[2] isa Symbol ? String(a[2]) : a[2], 0)
    elseif n === :jl_intrinsic_name
        return PPtr(rt::PData, String((a[2]::PIntrinsic).name), 0)
    elseif n === :jl_uv_puts                                 # (what Core prints, to the page's one stream)
        call(Any[base(:write), PAGE_OUT[], bytes_string(as_ptr(a[3]), count_of(a[4]))])
        return nothing
    elseif n === :jl_uv_putb || n === :jl_uv_putc
        call(Any[base(:write), PAGE_OUT[], a[3]])
        return nothing
    elseif n === :jl_static_show
        return UInt64(call(Any[base(:write), PAGE_OUT[], call(Any[base(:repr), a[3]])])::Int)
    elseif n === :jl_lower
        return call(global_value(ROOT.JuliaLowering, :_core_lowering_hook), a[2], a[3], now(), false, a[6] isa PObj ? a[6] : PObj(T_.LineNumberNode, Any[0, :none]))
    elseif n === :jl_stored_inline
        return Int32(bits_inside(a[2]) || held_inline(a[2]))
    elseif n === :jl_islayout_inline
        local inline = a[2] isa PData && is_bits(a[2]) || a[2] isa PUnion && isbits_union(a[2])
        store!(as_ptr(a[3]), T_.prims[9], UInt64(elem_width(a[2])), 0)
        store!(as_ptr(a[4]), T_.prims[9], UInt64(align_of(a[2])), 0)
        return Int32(inline)
    elseif n === :jl_alignment
        return Int32(min(16, max(1, nextpow(2, count_of(a[2])))))
    elseif n === :jl_compress_codelocs
        return compress_codelocs(count_of(a[2]), Int[count_of(x) for x in array_elems(a[3]::PObj)])
    elseif n === :jl_type_intersection_with_env
        return met_with_env(a[2], a[3])
    elseif n === :jl_compile_hint                            # (`precompile`: a page compiles what runs often; whether there is such a method)
        local ts = unwrap_all(a[2])
        ts isa PData && generating() && ts === a[2] && compile_ahead!(copy(ts.params))
        return Int32(ts isa PData && find_method(ts.params) !== nothing)
    elseif n === :jl_tag_newly_inferred_enable
        TAGGED[] += 1; return nothing
    elseif n === :jl_tag_newly_inferred_disable
        TAGGED[] -= 1; return nothing
    elseif n === :jl_gf_invoke_lookup
        local ts = unwrap_all(a[2])
        ts isa PData || return nothing
        local found = find_method(ts.params)
        return found === nothing ? nothing : found.method
    elseif n === :jl_gf_invoke_lookup_worlds
        local ts = unwrap_all(a[2])
        ts isa PData || return nothing
        local found = find_method(ts.params, a[3])
        return found === nothing ? nothing : PObj(T_.MethodMatch, Any[a[2], PSvec(copy(found.sparams)), found.method, true])
    elseif n === :jl_test_failure_breakpoint || n === :jl_set_precompile_field_replace
        return nothing
    elseif n === :jl_method_get_table                        # (the one of all methods has no object here)
        return (a[2]::PMethod).external
    elseif n === :jl_new_method_table                         # one of a package's own (datatype.c)
        return PObj(global_value(ROOT.Core, :MethodTable)::PData, Any[nothing, UNDEF, a[2], a[3], new_mem(T_.MemoryAny, 0), PSvec(Any[])])
    elseif n === :jl_image_coverage_config || n === :jl_sysimage_coverage_config
        return 0x00
    elseif n === :jl_types_struct_equiv
        return Int32(same_type(a[2], a[3]))
    elseif n === :jl_nth_pointer_isdefined
        return Int32(!(held_values!(Any[], a[2])[count_of(a[3])+1] isa Undef))
    elseif n === :jl_get_nth_pointer
        return held_values!(Any[], a[2])[count_of(a[3])+1]
    elseif n === :jl_methtable_lookup                        # the method of exactly these types
        local ts = unwrap_all(a[2])
        ts isa PData || return nothing
        for ms in candidates(ts.params[1]), m in ms
            subtype(a[2], (m::PMethod).sig) && subtype((m::PMethod).sig, a[2]) && return m
        end
        return nothing
    elseif n === :jl_matching_methods
        return matching_methods(a[2], a[3], count_of(a[4]), flag(a[5]), as_ptr(a[9]))
    elseif n === :jl_call_in_typeinf_world
        local args = Any[load(as_ptr(a[2]), NAMES.any, i) for i in 0:count_of(a[3])-1]
        local f = args[1]
        f isa PObj && f.type.name.name === Symbol("#_return_type") && return return_type(RETURN_TYPES[]::ReturnTypes, args[3], args)
        return in_world(true, args)
    elseif n === :jl_get_binding_partition || n === :jl_get_binding_partition_with_hint
        return partition(a[2]::PBinding, a[3]::UInt64)
    elseif n === :jl_bpart_get_restriction_value
        return (a[2]::PObj).f[1]
    elseif n === :jl_find_free_typevars
        return new_vector(rt::PData, free_vars!(Any[], a[2]))
    elseif n === :jl_idset_peek_bp
        return idset_find(a[2]::PMem, a[4])
    elseif n === :jl_idset_put_key
        local m = a[2]::PMem; local at = 0
        while at < m.n && !(m.v[at+1] isa Undef); at += 1; end
        if at == m.n
            local big = new_mem(m.type, max(8, m.n + (m.n >> 1) + 1))
            copyto!(big.v, 1, m.v, 1, m.n)
            m = big
        end
        m.v[at+1] = a[3]
        store!(as_ptr(a[4]), T_.prims[9], UInt64(max(at + 1, count_of(load(as_ptr(a[4]), T_.prims[9], 0)))), 0)
        store!(as_ptr(a[5]), T_.prims[8], at, 0)
        return m
    elseif n === :jl_idset_put_idx
        return a[3]                                                    # (the keys are looked for in the list itself)
    elseif n === :jl_idset_pop
        local at = idset_find(a[2]::PMem, a[4])
        at >= 0 && ((a[2]::PMem).v[at+1] = UNDEF)
        return at
    elseif n === :jl_is_const
        return Int32(resolve(binding(a[2]::PModule, a[3]::Symbol)).kind == CONST)
    elseif n === :jl_globalref_is_const
        return Int32(resolve(binding((a[2]::PObj).f[1]::PModule, (a[2]::PObj).f[2]::Symbol)).kind == CONST)
    elseif n === :jl_module_globalref
        return PObj(T_.GlobalRef, Any[a[2], a[3], binding(a[2]::PModule, a[3]::Symbol)])
    elseif n === :jl_module_names
        return new_vector(rt::PData, module_names(a[2]::PModule, flag(a[3]), flag(a[4]), flag(a[5])))
    elseif n === :jl_operator_precedence
        return Int32(wrapping_precedence(text_of(a[2])))
    elseif n === :jl_is_operator
        return Int32(is_wrapping(text_of(a[2])) || Base.isoperator(Symbol(text_of(a[2]))))
    elseif n === :jl_is_unary_operator
        return Int32(Base.isunaryoperator(Symbol(text_of(a[2]))))
    elseif n === :jl_is_binary_operator
        return Int32(is_wrapping(text_of(a[2])) || Base.isbinaryoperator(Symbol(text_of(a[2]))))
    elseif n === :jl_is_unary_and_binary_operator
        return Int32(Base.is_unary_and_binary_operator(Symbol(text_of(a[2]))))
    elseif n === :jl_is_syntactic_operator
        return Int32(text_of(a[2]) in SYNTACTIC)
    elseif n === :jl_is_binding_deprecated || n === :jl_module_isdeprecated
        return Int32(0)
    elseif n === :jl_object_id
        return value_hash(a[2]) % UInt64
    elseif n === :jl_eval_globalref
        return global_value((a[2]::PObj).f[1]::PModule, (a[2]::PObj).f[2]::Symbol)
    elseif n === :jl_get_ptls_states
        return PPtr(T_.PtrNothing, nothing, 0)
    elseif n === :getenv
        local v = get(ENVIRONMENT, text_of(a[2]), nothing)
        return PPtr(rt::PData, v, 0)
    elseif n === :setenv
        local k = text_of(a[2])
        flag(a[4]) || !haskey(ENVIRONMENT, k) || return Int32(0)
        ENVIRONMENT[k] = text_of(a[3])
        return Int32(0)
    elseif n === :unsetenv
        delete!(ENVIRONMENT, text_of(a[2]))
        return Int32(0)
    elseif n === :jl_module_usings
        return new_vector(T_.ArrayAny, Any[u for u in (a[2]::PModule).usings])
    elseif n === :jl_module_uuid
        local u = (a[2]::PModule).uuid
        return PTuple(Any[(u >> 64) % UInt64, u % UInt64])
    elseif n === :jl_module_build_id
        return PTuple(Any[(a[2]::PModule).id % UInt64, UInt64(0)])
    elseif n === :jl_set_module_uuid
        local u = (a[3]::PTuple).v
        (a[2]::PModule).uuid = UInt128(u[1]::UInt64) << 64 | u[2]::UInt64
        return nothing
    elseif n === :jl_sizeof_stat
        return Int32(8)
    elseif n === :jl_gc_new_weakref_th
        return PObj(rt::PData, Any[a[3]])
    elseif n === :localtime_r || n === :mktime || n === :wcsftime
        return calendar_call(n, a)
    elseif n === :uv_os_get_passwd || n === :uv_os_get_passwd2
        local T = as_ptr(a[2]).type.params[1]::PData; local C = field_types(T)[1]::PData
        store!(as_ptr(a[2]), T, PObj(T, Any[PPtr(C, "web_user", 0), UInt64(1000), UInt64(1000), PPtr(C, nothing, 0), PPtr(C, "/home/web_user", 0), PPtr(C, nothing, 0)]), 0)
        return Int32(0)
    elseif n === :uv_os_free_passwd || n === :jl_flush_cstdio || n === :jl_wakeup_threadpool || n === :jl_membarrier
        return nothing
    elseif n === :jl_rand
        return rand(UInt64)
    elseif n === :uv_random
        local p = as_ptr(a[4])
        for i in 0:count_of(a[5])-1; set_byte!(p.base, p.at + i, rand(UInt8)); end
        return Int32(0)
    elseif n === :jl_cache_flags
        return 0x00
    elseif n === :gethostname
        local p = as_ptr(a[2]); local name = "webassembly"
        for i in 0:min(ncodeunits(name), count_of(a[3]) - 1); set_byte!(p.base, p.at + i, i < ncodeunits(name) ? codeunit(name, i + 1) : 0x00); end
        return Int32(0)
    elseif n === :jl_getuid || n === :jl_geteuid || n === :jl_getgid || n === :jl_getegid
        return of_bits(rt::PData, UInt128(1000))
    elseif n === :jl_getpagesize || n === :getpagesize || n === :jl_getallocationgranularity
        return of_bits(rt::PData, UInt128(65536))
    elseif n === :jl_get_buff_tag                             # (the tag of what has no type, which no object of a page has)
        return of_bits(rt::PData, UInt128(0x4eade800))
    elseif n === :jl_cpu_threads || n === :jl_effective_threads
        return Int32(1)
    elseif n === :jl_maxrss || n === :jl_jit_total_bytes || n === :jl_set_fenv_rounding || n === :jl_set_zero_subnormals || n === :usleep || n === :sched_yield
        return zero_of(rt::PData)
    elseif n === :jl_op_suffix_char
        return Int32(Base.is_op_suffix_char(char_of(a[2])))
    elseif n === :utf8proc_category_string
        return PPtr(rt::PData, CATEGORIES[Base.Unicode.category_code(count_of(a[2]) % UInt32) + 1], 0)
    elseif n === :jl_drop_all_caches || n === :jl_deprecate_binding || n === :jl_set_io_loop_tid || n === :jl_exit_on_sigint
        return nothing
    elseif n === :jl_module_set_visibility
        local b = binding(a[2]::PModule, a[3]::Symbol); local to = count_of(a[4])
        b.exported = to == 2; b.public = to >= 1
        return nothing
    elseif haskey(NOT_IN_A_PAGE, n)
        err(:ErrorException, NOT_IN_A_PAGE[n])
    elseif n === :uv_os_getpid
        return Int32(1)
    elseif n === :jl_wakeup_thread || n === :jl_in_threaded_region || n === :jl_get_zero_subnormals || n === :jl_get_fenv_rounding || n === :jl_is_gc_logging_enabled || n === :jl_gc_is_in_finalizer
        return Int32(0)
    elseif n === :jl_method_morespecific
        return Int32(specific((a[2]::PMethod).sig, (a[3]::PMethod).sig))
    elseif n === :getuid
        return UInt32(1000)
    elseif n === :uv_get_constrained_memory
        return UInt64(0)
    elseif n === :uv_get_total_memory || n === :uv_get_available_memory || n === :uv_get_free_memory      # what one WebAssembly memory may hold
        return UInt64(1) << 32
    elseif n === :strerror
        return PPtr(rt::PData, Libc.strerror(count_of(a[2])), 0)
    elseif n === :uv_strerror || n === :uv_err_name
        return PPtr(rt::PData, uv_text(Int(a[2]::Int32), n === :uv_strerror), 0)
    elseif n === :strcmp || n === :strncmp
        local p, q = as_ptr(a[2]), as_ptr(a[3])
        for i in 0:(n === :strcmp ? typemax(Int) - 1 : count_of(a[4]) - 1)
            local x, y = get_byte(p.base, p.at + i), get_byte(q.base, q.at + i)
            x == y || return Int32(x) - Int32(y)
            x == 0x00 && break
        end
        return Int32(0)
    elseif n === :jl_gc_enable
        return Int32(1)
    elseif n === :jl_gc_add_ptr_finalizer || n === :jl_gc_add_ptr_finalizer_th || n === :jl_gc_add_finalizer_th || n === :jl_gc_add_finalizer || n === :jl_finalize_th ||
            n === :jl_gc_collect || n === :jl_gc_enable_finalizers_internal || n === :jl_gc_run_pending_finalizers
        return nothing                                       # (a page's objects go without a word: nothing outside it is freed)
    elseif n === :jl_type_hash
        return hash_type(a[2]) % UInt64
    elseif n === :jl_alloc_string
        return String(zeros(UInt8, count_of(a[2])))
    elseif n === :jl_string_to_genericmemory
        local s = a[2]::String
        return PMem(T_.MemoryUInt8, ncodeunits(s), Vector{UInt8}(codeunits(s)), Any[])
    elseif n === :jl_genericmemory_to_string
        return String((a[2]::PMem).b[1:count_of(a[3])])
    elseif n === :jl_pchar_to_string
        return bytes_string(as_ptr(a[2]), count_of(a[3]))
    elseif n === :jl_cstr_to_string
        return c_string(as_ptr(a[2]))
    elseif n === :jl_array_to_string
        local xs = array_elems(a[2]::PObj)
        return String(UInt8[x for x in xs])
    elseif n === :strlen
        return UInt64(ncodeunits(text_of(a[2])))
    elseif n === :memcpy || n === :memmove
        copy_bytes!(as_ptr(a[2]), as_ptr(a[3]), count_of(a[4]))
        return a[2]
    elseif n === :memset
        local p = as_ptr(a[2]); local u = (prim_bits(a[3]) % UInt8)
        if p.base isa PMem && !isempty((p.base::PMem).v) && u == 0x00 && !(code_of_held(p.base::PMem))       # objects: none is set after this
            for i in p.at:8:p.at+count_of(a[4])-1; (p.base::PMem).v[i>>3+1] = UNDEF; end
            return a[2]
        end
        for i in 0:count_of(a[4])-1; set_byte!(p.base, p.at + i, u); end
        return a[2]
    elseif n === :memcmp
        local p, q = as_ptr(a[2]), as_ptr(a[3])
        for i in 0:count_of(a[4])-1
            local u, v = get_byte(p.base, p.at + i), get_byte(q.base, q.at + i)
            u == v || return u < v ? Int32(-1) : Int32(1)
        end
        return Int32(0)
    elseif n === :memchr || n === :memrchr
        local p = as_ptr(a[2]); local u = prim_bits(a[3]) % UInt8
        for i in (n === :memchr ? (0:1:count_of(a[4])-1) : (count_of(a[4])-1:-1:0))
            get_byte(p.base, p.at + i) == u && return PPtr(rt::PData, p.base, p.at + i)
        end
        return PPtr(rt::PData, nothing, 0)
    elseif n === :jl_genericmemory_copyto
        copy_elements!(a[2]::PMem, a[3], a[4]::PMem, a[5], count_of(a[6]))
        return nothing
    elseif n === :jl_genericmemory_copy_slice
        local m = a[2]::PMem; local p = as_ptr(a[3]); local k = count_of(a[4])
        local out = new_mem(m.type, k)
        copy_elements!(out, PPtr(T_.PtrNothing, out, 0), m, p, k)
        return out
    elseif n === :jl_genericmemory_owner
        return a[2]
    elseif n === :jl_symbol_n
        return Symbol(bytes_string(as_ptr(a[2]), count_of(a[3])))
    elseif n === :jl_symbol
        return Symbol(text_of(a[2]))
    elseif n === :jl_gensym
        return Symbol(string("##", COUNTS[3] += 1))
    elseif n === :jl_tagged_gensym
        return Symbol(string("##", a[3] === typemax(UInt64) ? text_of(a[2]) : bytes_string(as_ptr(a[2]), count_of(a[3])), "#", COUNTS[3] += 1))
    elseif n === :jl_type_unionall
        local v, t = a[2]::PVar, a[3]
        return t isa PVararg ? PVararg(make_all(v, t.T), t.N) : make_all(v, t)
    elseif n === :jl_type_intersection
        return meet(a[2], a[3])
    elseif n === :jl_has_empty_intersection
        return Int32(meet(a[2], a[3]) isa PBottomType)
    elseif n === :jl_types_equal
        return Int32(types_equal(a[2], a[3]))
    elseif n === :jl_type_morespecific
        return Int32(more_specific(a[2], a[3]))
    elseif n === :jl_has_typevar
        return Int32(has_var(a[2], a[3]))
    elseif n === :jl_field_index
        return Int32(field_at(a[2]::PData, a[3]) - 1)
    elseif n === :jl_get_fieldtypes
        return PSvec(field_types(a[2]::PData))
    elseif n === :jl_get_field_offset
        local T, i = a[2]::PData, count_of(a[3])
        has_layout(T) && 1 <= i <= length(field_types(T)) || bounds(T, i)
        return UInt64(offset_of(T, i))
    elseif n === :jl_get_nth_field_checked
        return get_field(a[2], count_of(a[3]) + 1)
    elseif n === :jl_set_nth_field
        (a[2]::PObj).f[count_of(a[3])+1] = a[4]
        return nothing
    elseif n === :jl_new_struct_uninit
        return new_object(a[2], Any[])
    elseif n === :jl_new_structv
        return new_object(a[2], Any[load(as_ptr(a[3]), NAMES.any, i) for i in 0:count_of(a[4])-1])
    elseif n === :jl_eqtable_get
        local i = table_find(a[2]::PMem, a[3])
        return i < 0 ? a[4] : (a[2]::PMem).v[i+2]
    elseif n === :jl_eqtable_put
        return table_put(a[2]::PMem, a[3], a[4], a[5])
    elseif n === :jl_eqtable_pop
        local m = a[2]::PMem; local i = table_find(m, a[3])
        store!(as_ptr(a[5]), T_.prims[6], Int32(i >= 0), 0)
        i < 0 && return a[4]
        local v = m.v[i+2]
        m.v[i+1] = GONE; m.v[i+2] = UNDEF
        return v
    elseif n === :jl_eqtable_nextind
        local m = a[2]::PMem; local i = count_of(a[3])
        while i < m.n
            m.v[i+1] isa Undef || m.v[i+1] === GONE || m.v[i+2] isa Undef || return UInt64(i)
            i += 2
        end
        return typemax(UInt64)
    elseif n === :jl_idtable_rehash
        return table_grown(a[2]::PMem, max(count_of(a[3]), (a[2]::PMem).n))
    elseif n === :jl_idtable_size
        return UInt64(2 * max(16, count_of(a[2])))
    elseif n === :jl_module_name
        return (a[2]::PModule).name
    elseif n === :jl_module_parent
        return (a[2]::PModule).parent
    elseif n === :jl_f_new_module
        return new_module(a[2]::Symbol, ROOT.Main, flag(a[3]))
    elseif n === :jl_get_module_binding || n === :jl_get_binding || n === :jl_get_module_binding_or_nothing
        local b = binding(a[2]::PModule, a[3]::Symbol)
        rt isa PData || return b
        rt.name === T_.Ptr || return b
        # one made on purpose is there from then on, as lowering reserves the names of a function's closures (module.c jl_get_module_binding)
        length(a) > 3 && flag(a[4]) && b.kind == GUARD && b.how == -1 && (b.how = RESERVED)
        return PPtr(rt, b.kind == GUARD && length(a) > 3 && !flag(a[4]) && b.how != RESERVED ? nothing : b, 0)
    elseif n === :jl_get_module_of_binding
        local b = binding(a[2]::PModule, a[3]::Symbol)
        b = b.kind == GUARD || b.kind == IMPORT ? resolve(b) : b
        return PPtr(rt::PData, b.kind == GUARD ? nothing : b.mod, 0)
    elseif n === :jl_method_def
        return define_method!(a[5]::PModule, a[2]::PSvec, a[4]::PObj, a[3])
    elseif n === :jl_macroexpand
        return macroexpand(a[2], a[3]::PModule, flag(a[4]), flag(a[5]), flag(a[6]))
    elseif n === :jl_copy_code_info
        return PObj((a[2]::PObj).type, copy((a[2]::PObj).f))
    elseif n === :jl_errno
        return ERRNO[]
    elseif n === :jl_set_errno
        ERRNO[] = count_of(a[2]) % Int32
        return nothing
    elseif n === :jl_module_exports_p
        return Int32(binding(a[2]::PModule, a[3]::Symbol).exported)
    elseif n === :jl_module_public_p
        local b = binding(a[2]::PModule, a[3]::Symbol)
        return Int32(b.exported || b.public)
    elseif n === :jl_module_public
        for i in 0:count_of(a[4])-1
            local b = binding(a[2]::PModule, load(as_ptr(a[3]), NAMES.any, i)::Symbol)
            flag(a[5]) ? (b.exported = true) : (b.public = true)
        end
        return nothing
    elseif n === :jl_toplevel_eval_in
        return call(Any[global_value(ROOT.Core, :_toplevel_eval), a[2], a[3]])
    elseif n === :jl_toplevel_eval
        return toplevel_eval(a[2]::PModule, a[3])
    elseif n === :jl_eval_thunk
        return eval_thunk(a[2]::PModule, a[3]::PObj)
    elseif n === :jl_begin_new_module
        return begin_module(a[2]::PModule, a[3]::Symbol, flag(a[4]))
    elseif n === :jl_end_new_module
        return end_module(a[2]::PModule)
    elseif n === :jl_resolve_typegroup
        return resolve_typegroup(a[2]::PModule, (a[3]::PSvec).v, (a[4]::PSvec).v, (a[5]::PSvec).v)
    elseif n === :jl_base_relative_to
        return base_relative_to(a[2]::PModule)
    elseif n === :jl_module_getloc
        local line = a[3]
        line isa PPtr && line.base !== nothing && store!(line, T_.prims[6], Int32(1), 0)
        return (a[2]::PModule).file
    elseif n === :jl_set_module_edition
        (a[2]::PModule).edition = a[3]::UInt32
        return nothing
    elseif n === :jl_get_module_edition
        return (a[2]::PModule).edition
    elseif n === :jl_module_next_counter
        return UInt32((a[2]::PModule).counter += 1)
    elseif n === :jl_object_in_image || n === :jl_ir_flag_has_image_globalref
        return zero_of(rt::PData)
    elseif n === :jl_check_top_level_effect || n === :jl_uv_flush || n === :jl_gc_disable_finalizers_internal || n === :jl_gc_enable_finalizers_internal ||
           n === :jl_gc_run_pending_finalizers || n === :jl_set_peek_cond || n === :jl_enter_threaded_region || n === :jl_exit_threaded_region || n === :jl_cpu_wake || n === :jl_cpu_suspend ||
           n === :jl_sigatomic_begin || n === :jl_sigatomic_end || n === :jl_iolock_begin || n === :jl_iolock_end || n === :uv_update_time
        return nothing
    elseif n === :jl_binding_resolved_p || n === :jl_boundp
        return Int32(global_defined(a[2]::PModule, a[3]::Symbol))
    elseif n === :jl_get_world_counter || n === :jl_get_tls_world_age
        return now()
    elseif n === :jl_is_in_pure_context || n === :jl_generating_output || n === :jl_is_debugbuild || n === :jl_is_assertsbuild
        n === :jl_generating_output && generating() && return Int32(1)
        return rt === T_.prims[1] ? false : n === :jl_is_assertsbuild || n === :jl_is_in_pure_context ? Int8(0) : Int32(0)
    elseif n === :jl_threadid
        return Int16(0)
    elseif n === :jl_gc_safepoint || n === :jl_gc_enable || n === :jl_cpu_pause || n === :jl_set_newly_inferred
        return rt === T_.Nothing ? nothing : zero_of(rt::PData)
    elseif n === :jl_value_ptr
        rt === NAMES.any && return (a[2]::PPtr).base               # the object back from its address
        return PPtr(rt::PData, a[2], 0)
    elseif n === :jl_strtod_c || n === :jl_strtof_c
        local x, used = c_strtod(as_ptr(a[2]))
        local at = as_ptr(a[3])
        at.base === nothing || store!(at, T_.PtrNothing, PPtr(T_.PtrNothing, as_ptr(a[2]).base, as_ptr(a[2]).at + used), 0)
        return n === :jl_strtof_c ? Float32(x) : x
    elseif n === :jl_typeof
        return type_of(a[2])
    elseif n === :jl_id_start_char
        return Int32(Base.is_id_start_char(Char(a[2]::UInt32)))
    elseif n === :jl_id_char
        return Int32(Base.is_id_char(Char(a[2]::UInt32)))
    elseif n === :jl_hrtime
        return time_ns()
    elseif n === :jl_gettimeofday                              # (seconds and microseconds, two `Int64`s)
        local t = time(); local whole = floor(t)
        local to = as_ptr(a[2])
        for (k, x) in ((0, unsafe_trunc(Int64, whole)), (1, unsafe_trunc(Int64, (t - whole) * 1.0e6))), j in 0:7
            set_byte!(to.base, to.at + 8k + j, (x >> 8j) % UInt8)
        end
        return Int32(0)
    elseif n === :jl_clock_now
        return time()
    elseif n === :jl_exit
        err(:ErrorException, "a page has no process to end")
    elseif n === :jl_gc_active_impl
        return PPtr(rt::PData, "the browser's collector", 0)
    elseif n === :page_fetch                                   # (what the build's packages.jl calls for a download)
        local bytes = fetched(text_of(a[2]))
        return bytes === nothing ? nothing : byte_vector(make_type(T_.Array, Any[T_.prims[3], 1]), bytes)
    elseif n === :page_library                                 # (whether the page's site has a library of this name)
        return library(a[2]::String) !== nothing
    elseif n === :page_ahead
        return fetch_ahead(text_of(a[2]))
    elseif n === :page_index                                   # (and for a registry's index)
        return registry_index(a[2]::String, count_of(a[3]))
    elseif n === :page_package                                 # (and for a package's file: src/package.jl)
        return package_uses(a[2]::String)
    elseif n === :page_restore
        return restore_package(a[2]::String)
    elseif n === :page_start
        return start_package(a[2]::String)
    elseif n === :page_record
        return begin_recording!(a[2]::String, a[3]::String, a[4]::UInt128)
    elseif n === :page_recording                               # (whether a package's file is being made)
        return !isempty(RECORDINGS)
    elseif n === :page_recorded
        return finish_recording(flag(a[2]))
    elseif n === :jl_crc32c
        return crc32c(a[2]::UInt32, as_ptr(a[3]), count_of(a[4]))
    elseif n === :JLJITGetJuliaOJIT
        return PPtr(rt::PData, nothing, 0)
    elseif n === :JLJITGetTripleString
        return PPtr(rt::PData, "wasm32-unknown-browser", 0)
    elseif n === :jl_reflect_clone_targets                     # one target, by its name, without features
        return byte_vector(rt::PData, UInt8[1, 0, 0, 0, 0, 0, 0, 0, 255, 255, 255, 255, 0, 0, 0, 0, 6, 0, 0, 0, codeunits("wasmgc")..., 0, 0, 0, 0])
    elseif n === :jl_feature_bits_to_string
        return ""
    elseif n === :uv_cpu_info                                  # one processor, about which a page is told nothing
        local T = (as_ptr(a[2]).type.params[1]::PData).params[1]::PData
        local one = PObj(T, Any[PPtr(field_types(T)[1]::PData, "WebAssembly", 0), Int32(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0)])
        local cpus = new_mem(make_type(T_.Memory, Any[:not_atomic, T, T_.CPU]), 1)
        mem_set!(cpus, 0, one)
        store!(as_ptr(a[2]), as_ptr(a[2]).type.params[1]::PData, PPtr(as_ptr(a[2]).type.params[1]::PData, cpus, 0), 0)
        store!(as_ptr(a[3]), T_.prims[6], Int32(1), 0)
        return Int32(0)
    elseif n === :_NSGetEnviron || n === :jl_environ
        local T = (rt::PData).params[1]::PData
        local none = new_mem(make_type(T_.Memory, Any[:not_atomic, T.params[1], T_.CPU]), length(ENVIRONMENT) + 1)
        local at = 0
        for (k, v) in ENVIRONMENT; mem_set!(none, at, PPtr(T.params[1]::PData, string(k, '=', v), 0)); at += 1; end
        mem_set!(none, at, PPtr(T.params[1]::PData, nothing, 0))
        local list = new_mem(make_type(T_.Memory, Any[:not_atomic, T, T_.CPU]), 1)
        mem_set!(list, 0, PPtr(T, none, 0))
        return PPtr(rt::PData, list, 0)
    elseif n === :uv_free_cpu_info
        return nothing
    elseif n === :jl_ptr_to_array
        return array_at(a[2]::PData, as_ptr(a[3]), (a[4]::PTuple).v)
    elseif n === :jl_dlopen || n === :jl_load_dynamic_library      # (a handle: a place in the library's memory that holds nothing)
        local l = library(text_of(a[2]))
        l === nothing || return PPtr(rt::PData, l, 1)
        short_name(text_of(a[2])) in OF_THE_PAGE && return PPtr(rt::PData, "a library of the page's own", 1)
        length(a) > 3 && !flag(a[4]) && return PPtr(rt::PData, nothing, 0)
        err(:ErrorException, string("could not load library \"", text_of(a[2]), "\"\nthe page's site has no library of this name"))
    elseif n === :jl_dlclose
        return Int32(0)
    elseif n === :jl_dlsym
        local l = as_ptr(a[2]).base; local f = Symbol(text_of(a[3]))
        local there = l isa Library ? library_symbol(l, f) : nothing
        there !== nothing || !flag(a[5]) || err(:ErrorException, string("could not load symbol \"", f, "\":\n", l isa Library ? string("the library ", l.name, " has nothing of this name") : "this is no library's handle"))
        store!(as_ptr(a[4]), T_.PtrNothing, there === nothing ? PPtr(T_.PtrNothing, nothing, 0) : there, 0)
        return Int32(there !== nothing)
    elseif n === :jl_ptr_to_array_1d
        return array_at(a[2]::PData, as_ptr(a[3]), count_of(a[4]))
    elseif n === :jl_resolve_definition_effects_in_ir
        resolve_calls!(array_elems(a[2]::PObj), a[3] isa PModule ? a[3]::PModule : (ROOT.Main::PModule), nothing)
        return nothing
    elseif n === :jl_get_backtrace
        return PSvec(entries(isempty(EXCEPTIONS) ? Place[] : last(EXCEPTIONS).places, 0))
    elseif n === :jl_backtrace_from_here
        return PSvec(entries(trace(), count_of(a[3])))
    elseif n === :jl_rethrow
        throw(last(EXCEPTIONS))
    elseif n === :jl_rethrow_other
        unwinding!(Place[])                                  # (its places are known, those of the functions it leaves again too)
        throw(thrown!(PageThrow(a[2], isempty(EXCEPTIONS) ? trace() : last(EXCEPTIONS).places)))
    elseif n === :jl_current_exception
        return isempty(EXCEPTIONS) ? nothing : last(EXCEPTIONS).value
    elseif n === :jl_get_current_task
        return current_page_task()
    elseif n === :jl_set_next_task
        NEXT_TASK[] = a[2]; return nothing
    elseif n === :jl_get_next_task
        return NEXT_TASK[] === nothing ? current_page_task() : NEXT_TASK[]
    elseif n === :jl_switch
        return switch_task!()
    elseif n === :jl_task_get_next
        return next_task(a[2], a[3])
    elseif n === :jl_is_task_started
        return Int32(a[2] === TASK[] || haskey(PARKED, a[2]) || (a[2]::PObj).f[TASK_STATE] !== 0x00)
    elseif n === :jl_get_task_tid                            # one thread, the first
        return Int16(0)
    elseif n === :jl_get_task_threadpoolid || n === :jl_threadpoolid      # (0 is the interactive pool, which has none)
        return Int8(1)
    elseif n === :jl_set_task_tid || n === :jl_set_task_threadpoolid
        return Int32(1)
    elseif n === :jl_process_events
        run_events!()
        return Int32(!isempty(CLOCKS))
    elseif startswith(String(n), "uv_timer_") || n === :uv_is_active || n === :uv_handle_get_data || n === :jl_uv_associate_julia_struct || n === :jl_uv_disassociate_julia_struct || n === :jl_close_uv
        return timer_call(n, a)
    elseif n === :jl_gc_num || n === :jl_gc_total_bytes || n === :jl_gc_get_total_bytes || n === :jl_gc_live_bytes || n === :jl_gc_total_hrtime || n === :jl_cumulative_compile_time_ns || n === :jl_cumulative_recompile_time_ns
        return zero_of(rt::PData)                            # nothing of this is measured in a page
    elseif n === :jl_cumulative_compile_timing_enable || n === :jl_cumulative_compile_timing_disable
        return nothing
    elseif n === :jl_global_event_loop
        return PPtr(rt::PData, nothing, 0)
    elseif n === :malloc || n === :jl_malloc
        return allocated(rt::PData, count_of(a[2]))
    elseif n === :calloc || n === :jl_calloc
        return allocated(rt::PData, Base.checked_mul(count_of(a[2]), count_of(a[3])), true)
    elseif n === :realloc || n === :jl_realloc
        return allocated_again(rt::PData, as_ptr(a[2]), count_of(a[3]))
    elseif n === :free || n === :jl_free
        return freed(as_ptr(a[2]))
    elseif n === :jl_get_excstack
        return exception_stack(a[2]::PObj, flag(a[3]))
    elseif n === :jl_uncompress_argnames
        return new_vector(rt::PData, Any[Symbol(s) for s in split(a[2]::String, '\0'; keepempty = true)[1:end-1]])
    elseif n === Symbol("llvm.powi")
        local x = a[2]; local k = count_of(a[3])
        return x isa Float64 ? x ^ k : (x::Float32) ^ k
    elseif n === :jl_copy_ast
        return copy_ast(a[2])
    elseif n === :utf8proc_decompose || n === :utf8proc_decompose_custom
        local s = region(as_ptr(a[2]), count_of(a[3]))
        if n === :utf8proc_decompose_custom                  # each character through the program's function first
            local f = function_at(as_ptr(a[7])); local mapped = IOBuffer()
            for c in s; isvalid(c) ? print(mapped, Char(call(Any[f, UInt32(c), a[8]])::UInt32)) : write(mapped, c); end
            s = String(take!(mapped))
        end
        local out = as_ptr(a[4]); local room = count_of(a[5])
        local b = zeros(UInt8, 4room)
        local words = ccall(:utf8proc_decompose, Int, (Ptr{UInt8}, Int, Ptr{UInt8}, Int, Cint), s, ncodeunits(s), b, room, a[6]::Int32)
        for i in 1:4min(room, max(words, 0)); set_byte!(out.base, out.at + i - 1, b[i]); end
        return Int64(words)
    elseif n === :utf8proc_reencode
        local at = as_ptr(a[2]); local words = count_of(a[3])
        local b = UInt8[get_byte(at.base, at.at + i) for i in 0:4words-1]; push!(b, 0x00, 0x00, 0x00, 0x00)
        local bytes = GC.@preserve b ccall(:utf8proc_reencode, Int, (Ptr{UInt8}, Int, Cint), pointer(b), words, a[4]::Int32)
        for i in 1:max(bytes, 0); set_byte!(at.base, at.at + i - 1, b[i]); end
        return Int64(bytes)
    elseif n === :utf8proc_grapheme_break
        return Base.Unicode.isgraphemebreak(char_of(a[2]), char_of(a[3]))
    elseif n === :utf8proc_grapheme_break_stateful
        local at = as_ptr(a[4]); local state = Ref(load(at, T_.prims[6]::PData, 0)::Int32)
        local out = Base.Unicode.isgraphemebreak!(state, char_of(a[2]), char_of(a[3]))
        store!(at, T_.prims[6]::PData, state[], 0)
        return out
    elseif n === :utf8proc_category
        return Base.Unicode.category_code(count_of(a[2]) % UInt32) % Int32
    elseif n === :utf8proc_charwidth
        return Int32(textwidth(char_of(a[2])))
    elseif n === :utf8proc_toupper || n === :utf8proc_tolower || n === :utf8proc_totitle
        local ch = char_of(a[2])
        return of_bits(rt::PData, UInt128(UInt32(n === :utf8proc_toupper ? uppercase(ch) : n === :utf8proc_tolower ? lowercase(ch) : titlecase(ch))))
    elseif n === :utf8proc_islower || n === :utf8proc_isupper
        local ch = char_of(a[2])
        return Int32(n === :utf8proc_islower ? islowercase(ch) : isuppercase(ch))
    end
    local s = String(n)
    startswith(s, "__gmp") && return gmp(n, a)
    startswith(s, "mpfr_") && return mpfr(n, a)
    startswith(s, "pcre2_") && return pcre(n, a)
    (startswith(s, "ios_") || n in STREAM_CALLS) && return stream_call(n, a)
    (startswith(s, "uv_fs_") || startswith(s, "jl_fs_") || startswith(s, "jl_uv_fs_") || startswith(s, "jl_stat_") || n in FILE_CALLS) && return file_call(n, a)
    local out = compiler_call(n, a)
    return out                                               # (`NOT_OURS`: a library's that is no part of the page, where there is one)
end
"Whether a memory holds numbers, which a page keeps one by one."
code_of_held(m::PMem)::Bool = (local T = m.type.params[2]; T isa PData && is_bits(T))
const GONE = PIntrinsic(-1, :gone)
count_of(@nospecialize(x))::Int = (prim_bits(x) % UInt64) % Int64
flag(@nospecialize(x))::Bool = x isa Bool ? x : prim_bits(x) != 0
char_of(@nospecialize(x))::Char = Char(prim_bits(x) % UInt32)
function offset_of(T::PData, i::Int)::Int
    local at = 0
    for (k, t) in enumerate(field_types(T))
        local s = elem_width(t); local al = align_of(t)
        at = (at + al - 1) ÷ al * al
        k == i && return at
        at += s + has_tag(t)
    end
    return at
end
function copy_bytes!(to::PPtr, from::PPtr, n::Int)::Nothing
    n <= 0 && return nothing
    local t, f = to.base, from.base
    if t isa PMem && !isempty(t.b)
        if f isa PMem && !isempty(f.b)
            copyto!(t.b, to.at + 1, f.b, from.at + 1, n)
            return nothing
        elseif f isa String
            copyto!(t.b, to.at + 1, codeunits(f), from.at + 1, n)
            return nothing
        end
    elseif t isa PMem && f isa PMem && t.kind > 3 && f.kind > 3 && mem_width(t) == mem_width(f) && to.at % mem_width(t) == 0 && from.at % mem_width(t) == 0
        copyto!(t.w, to.at ÷ mem_width(t) + 1, f.w, from.at ÷ mem_width(t) + 1, n ÷ mem_width(t))
        return nothing
    elseif t isa PMem && f isa PMem && has_values(t) && has_values(f) && mem_width(t) == mem_width(f)
        local w = mem_width(t)
        copyto!(t.v, to.at ÷ w + 1, f.v, from.at ÷ w + 1, n ÷ w)
        return nothing
    end
    if t === f && to.at > from.at
        for i in n-1:-1:0; set_byte!(t, to.at + i, get_byte(f, from.at + i)); end
    else
        for i in 0:n-1; set_byte!(t, to.at + i, get_byte(f, from.at + i)); end
    end
    return nothing
end
place(m::PMem, @nospecialize(p))::Int = p isa PPtr ? p.at ÷ max(1, mem_width(m)) : p::Int
function copy_elements!(to::PMem, @nospecialize(p), from::PMem, @nospecialize(q), n::Int)::Nothing
    n == 0 && return nothing
    local i, j = place(to, p), place(from, q)
    if to.kind > 3 && to.kind == from.kind
        copyto!(to.w, i + 1, from.w, j + 1, n)
    elseif has_values(to) && has_values(from)
        copyto!(to.v, i + 1, from.v, j + 1, n)
    elseif !isempty(to.b) && !isempty(from.b)
        copyto!(to.b, i + 1, from.b, j + 1, n)
    else
        for k in 0:n-1; mem_set!(to, i + k, mem_get(from, j + k)); end
    end
    return nothing
end

# the table of an IdDict (julia/src/iddict.c): keys at even places, their values after them
function table_find(m::PMem, @nospecialize(k))::Int
    local n = m.n ÷ 2
    n == 0 && return -1
    local i = (value_hash(k) % UInt(n)) % Int
    for _ in 1:n
        local e = m.v[2i+1]
        e isa Undef && return -1
        e !== GONE && values_egal(e, k) && return 2i
        i = i + 1 == n ? 0 : i + 1
    end
    return -1
end
function table_put(m::PMem, @nospecialize(k), @nospecialize(v), @nospecialize(inserted))::PMem
    local i = table_find(m, k)
    if inserted isa PPtr || inserted isa PObj
        store!(as_ptr(inserted), T_.prims[6], Int32(i < 0), 0)
    end
    i >= 0 && (m.v[i+2] = v; return m)
    local used = 0
    for j in 0:(m.n÷2-1); m.v[2j+1] isa Undef || (used += 1); end
    local into = 3used >= m.n ? table_grown(m) : m             # over two thirds
    table_add!(into, k, v)
    return into
end
function table_grown(m::PMem, room::Int = 2m.n)::PMem
    local big = new_mem(m.type, max(32, room))
    for j in 0:(m.n÷2-1)
        local e = m.v[2j+1]
        e isa Undef || e === GONE || table_add!(big, e, m.v[2j+2])
    end
    return big
end
function table_add!(m::PMem, @nospecialize(k), @nospecialize(v))::Nothing
    local n = m.n ÷ 2
    local i = (value_hash(k) % UInt(n)) % Int
    while !(m.v[2i+1] isa Undef); i = i + 1 == n ? 0 : i + 1; end
    m.v[2i+1] = k; m.v[2i+2] = v
    return nothing
end
"A variable of the C runtime, by its address (`cglobal`)."
function foreign_global(n::Symbol)::PPtr
    # (Julia's own allocator, for a library to call: to it, the library's)
    n in (:jl_malloc, :jl_calloc, :jl_realloc, :jl_free) && return PPtr(T_.PtrNothing, get!(() -> CFunction(Symbol(String(n)[4:end]), nothing), C_FUNCTIONS, n), 0)
    local m = get!(C_GLOBALS, n) do
        local x = n === :jl_n_threads ? Any[Int32(1)] : n === :jl_n_threadpools ? Any[Int32(2)] : n === :pools ? Any[Int32(0), Int32(1)] :
            n === :jl_n_threads_per_pool ? Any[PPtr(make_type(T_.Ptr, Any[T_.prims[6]]), foreign_global(:pools).base, 0)] : n === :jl_options ? Any[OPTIONS[]] : Any[UInt64(0)]
        local T = type_of(x[1])
        local mem = new_mem(make_type(T_.Memory, Any[:not_atomic, T, T_.CPU]), length(x))
        for i in eachindex(x); mem_set!(mem, i - 1, x[i]); end
        mem
    end
    return PPtr(T_.PtrNothing, m, 0)
end
const C_GLOBALS = Dict{Symbol,PMem}()
const C_FUNCTIONS = Dict{Symbol,CFunction}()
"The environment, which is empty as a page starts."
const ENVIRONMENT = Dict{String,String}()

idset_find(m::PMem, @nospecialize(k))::Int = (for i in 1:m.n; local e = m.v[i]; e isa Undef || values_egal(e, k) && return i - 1; end; -1)
function module_names(m::PModule, all::Bool, imported::Bool, usings::Bool)::Vector{Any}
    local out = Any[]
    all_names!(m)
    for b_ in values(m.bindings)
        local b = b_::PBinding
        # (an exported name is listed whether or not it was looked up yet: module.c append_module_names)
        local own = b.kind != IMPORT && b.kind != GUARD
        local main = m === ROOT.Main && b.name !== :eval && b.name !== :include
        local how = b.how >= 0 ? b.how & 31 : 5
        (b.exported || b.public || own && (all || main) || b.kind == IMPORT && (imported && (how == 1 || how == 6) || usings && how == 5)) || continue
        all || !startswith(String(b.name), '#') || continue
        push!(out, b.name)
    end
    usings || return out
    for u in m.usings                                          # append_exported_names
        all_names!(u)
        for b_ in values(u.bindings); (b_::PBinding).exported && push!(out, (b_::PBinding).name); end
    end
    return out
end
"The vector whose elements a pointer leads to: the memory's own where it is one of the page, a copy of a string's bytes."
array_at(T::PData, p::PPtr, n::Int)::PObj = array_at(T, p, Any[n])
function array_at(T::PData, p::PPtr, dims::Vector{Any})::PObj
    local E = T.params[1]::PData
    local m = p.base; local n = prod(count_of(d) for d in dims; init = 1)
    m isa Library && (local v = view_of(m, E, p.at, n); return PObj(T, Any[PRef(ref_to(v).type, v, 0), PTuple(dims)]))
    if m isa PMem && elem_type(m) === E && p.at % elem_width(E) == 0
        return PObj(T, Any[PRef(ref_to(m).type, m, p.at ÷ elem_width(E)), PTuple(dims)])
    end
    local own = new_mem(make_type(T_.Memory, Any[:not_atomic, E, T_.CPU]), n)
    for i in 0:n-1; mem_set!(own, i, load(p, E, i)); end
    return PObj(T, Any[PRef(ref_to(own).type, own, 0), PTuple(dims)])
end
"Who says what a call returns: the image, or the session that builds one."
abstract type ReturnTypes end
struct Recorded <: ReturnTypes end
return_type(::Recorded, @nospecialize(sig), ask::Vector{Any}) = recorded_return_type(sig, ask)
const RETURN_TYPES = Ref{ReturnTypes}(Recorded())
const OPTIONS = Ref{Any}(nothing)                            # Base.JLOptions, a value of the image
const PAGE_OUT = Ref{Any}(nothing)                           # what the page's `stdout` is
function free_vars!(out::Vector{Any}, @nospecialize(t), bound::Union{Nothing,Bound} = nothing)::Vector{Any}
    if t isa PVar
        local b = bound
        while b !== nothing; b.var === t && return out; b = b.up; end
        (for x in out; x === t && return out; end); push!(out, t)
    elseif t isa PAll; free_vars!(out, t.var.lb, bound); free_vars!(out, t.var.ub, bound); free_vars!(out, t.body, Bound(t.var, bound))
    elseif t isa PUnion; free_vars!(out, t.a, bound); free_vars!(out, t.b, bound)
    elseif t isa PTypeOf; free_vars!(out, t.T, bound)
    elseif t isa PVararg; free_vars!(out, t.T, bound); t.N isa PVar && free_vars!(out, t.N, bound)
    elseif t isa PData && t.free; for p in t.params; free_vars!(out, p, bound); end
    end
    return out
end

"An operator's precedence. The wrapping ones came with 1.14, after the Julia this runtime is compiled by."
is_wrapping(s::String)::Bool = s in ("+%", "-%", ".+%", ".-%", "*%", ".*%", "+%=", "-%=", "*%=")
wrapping_precedence(s::String)::Int = s in ("+%", "-%", ".+%", ".-%") ? 11 : s in ("*%", ".*%") ? 12 : s in ("+%=", "-%=", "*%=") ? 1 : Base.operator_precedence(Symbol(s))
"The operators that are syntax, not names of functions (julia-parser.scm syntactic-operators)."
const SYNTACTIC = let ops = ["&&", "||", "=", "+=", "-=", "*=", "/=", "//=", "\\=", "^=", "÷=", "%=", "<<=", ">>=", ">>>=", "|=", "&=", "⊻="]
    String[ops; "." .* ops; ":="; "\$="; "."; "..."; "->"]
end

"libuv's text of an error (uv.h UV_ERRNO_MAP), or its name."
uv_text(code::Int, text::Bool)::String =
    code == Base.UV_ENOENT ? (text ? "no such file or directory" : "ENOENT") : code == Base.UV_EACCES ? (text ? "permission denied" : "EACCES") :
    code == Base.UV_ENOSYS ? (text ? "function not implemented" : "ENOSYS") : code == Base.UV_EINVAL ? (text ? "invalid argument" : "EINVAL") :
    code == Base.UV_EBADF ? (text ? "bad file descriptor" : "EBADF") : code == Base.UV_EEXIST ? (text ? "file already exists" : "EEXIST") :
    code == Base.UV_EIO ? (text ? "i/o error" : "EIO") : code == Base.UV_EOF ? (text ? "end of file" : "EOF") :
    code == Base.UV_ENOTDIR ? (text ? "not a directory" : "ENOTDIR") : code == Base.UV_EISDIR ? (text ? "illegal operation on a directory" : "EISDIR") :
    code == Base.UV_ENOTEMPTY ? (text ? "directory not empty" : "ENOTEMPTY") : code == Base.UV_EPERM ? (text ? "operation not permitted" : "EPERM") : string("Unknown system error ", code)
"The values a value refers to, those of the values held inside it among them (datatype.c get_nth_pointer)."
function held_values!(out::Vector{Any}, @nospecialize(x), T::PData = type_of(x))::Vector{Any}
    local vs = x isa PObj ? x.f : x isa PTuple ? x.v : x isa PRef ? Any[UNDEF, x.mem] : Any[]
    for (i, t) in enumerate(field_types(T))
        bits_inside(t) && continue
        local v = i <= length(vs) ? vs[i] : UNDEF
        held_inline(t) ? held_values!(out, v, t::PData) : push!(out, v)
    end
    return out
end

# What was asked of two types and answered: how types relate never changes. Julia's printing of a type asks this of every alias it knows, and does
# so again for each method an error lists.
const MET = Dict{UInt,Vector{Tuple{Any,Any,PSvec}}}()
const MET_COUNT = Ref(0)
"The types both of two hold, and what the variables of the second are then."
function met_with_env(@nospecialize(x), @nospecialize(y))::PSvec
    local h = mix(hash_type(x), hash_type(y))
    local had = get(MET, h, nothing)
    if had !== nothing
        for (p, q, answer) in had; q === y && same_type(p, x) && return answer; end      # (the second's own variables are in the answer)
    end
    local both = subtype(x, y) ? x : meet(x, y)
    local answer = PSvec(Any[both, PSvec(both === BOTTOM ? Any[] : compiler_env(both, y))])
    (MET_COUNT[] += 1) > 20_000 && (empty!(MET); MET_COUNT[] = 1)
    push!(get!(() -> Tuple{Any,Any,PSvec}[], MET, h), (x, y, answer))
    return answer
end

"The methods a call of these types may reach, the most specific first (gf.c ml_matches)."
function matching_methods(@nospecialize(tt), @nospecialize(table), limit::Int, ambiguous::Bool, told::Union{Nothing,PPtr})
    local found = PMethod[]
    local seen = unwrap_all(tt)
    seen isa PData || return new_vector(T_.ArrayAny, Any[])
    seen.name === NAMES.Tuple && !isempty(seen.params) && seen.params[1] !== BOTTOM || return new_vector(T_.ArrayAny, Any[])
    if own_table(table) === nothing && any_callee(seen.params[1])                             # (more of them than any limit, but for a few odd questions; the answer is then less sharp, not wrong)
        limit >= 0 && return nothing
        err(:ErrorException, "a page cannot list the methods of every function of a type")
    end
    for ms in method_lists(seen.params[1], table), m_ in ms
        local m = m_::PMethod
        m in found && continue
        meet(tt, m.sig) isa PBottomType || push!(found, m)
    end
    reverse!(found)                                           # (the last one defined first, as in Julia's table)
    for i in 2:length(found)                                  # (in place, equals kept in order)
        local m = found[i]; local j = i
        while j > 1 && more_specific(m.sig, found[j-1].sig) && !(meet(m.sig, found[j-1].sig) isa PBottomType); found[j] = found[j-1]; j -= 1; end
        found[j] = m
    end
    local out = Any[]
    for (i, m) in enumerate(found)
        # one that a more specific one covers whole is never reached; one that is not, while it holds all of the call's types too, is
        # as good a method as the other: an ambiguity, which answers no call
        local covered, rival = false, false
        for k in eachindex(found)
            k != i && subtype(tt, found[k].sig) || continue
            more_specific(found[k].sig, m.sig) ? (covered = true; break) : (rival |= !more_specific(m.sig, found[k].sig))
        end
        covered && continue
        rival && told !== nothing && told.base !== nothing && store!(told, T_.prims[6]::PData, Int32(1), 0)
        rival && !ambiguous && continue
        local whole = subtype(tt, m.sig)
        local both = whole ? tt : meet(tt, m.sig)
        push!(out, PObj(T_.MethodMatch, Any[both, PSvec(compiler_env(both, m.sig)), m, whole]))
    end
    limit >= 0 && length(out) > limit && return nothing
    return new_vector(T_.ArrayAny, out)
end

"The lines of a body's statements, packed (ircode.c jl_compress_codelocs): a header of three Int32, then each in as few bytes as hold them all."
function code_place(@nospecialize(info), pc::Int)::PTuple       # and one statement's, read back: the first line for 0
    local none = PTuple(Any[Int32(pc == 0 ? 0 : -1), Int32(0), Int32(0)])
    local s = info isa PObj ? last(info.f) : info
    s isa String && ncodeunits(s) >= 12 || return none
    local get = (at, w) -> (local u = 0; for k in 0:w-1; u |= Int(codeunit(s, at + k)) << 8k; end; u)
    local base, span, far = get(1, 4), get(5, 4), get(9, 4)
    local lb, tb = span < 255 ? 1 : span < 65535 ? 2 : 4, far == 0 ? 0 : far < 255 ? 1 : far < 65535 ? 2 : 4
    local at = pc == 0 ? 13 : 13 + lb + (pc - 1) * (lb + 2tb)
    at + lb + (pc == 0 ? 0 : 2tb) - 1 <= ncodeunits(s) || return none
    local l = get(at, lb)
    return PTuple(Any[Int32(l == 0 ? 0 : base + l - 1), Int32(pc == 0 ? 0 : get(at + lb, tb)), Int32(pc == 0 ? 0 : get(at + lb + tb, tb))])
end
function compress_codelocs(first::Int, locs::Vector{Int})::String
    all(iszero, locs) && return ""
    local n = length(locs) ÷ 3
    local low, high, far = first <= 0 ? Int(typemax(Int32)) : first, 0, 0
    for i in 1:n
        local l = locs[3i-2]
        l > 0 && l < low && (low = l)
        high = max(high, l); far = max(far, locs[3i-1], locs[3i])
    end
    local base, span = low > high ? 0 : low, low > high ? 0 : high - low
    local lb = span < 255 ? 1 : span < 65535 ? 2 : 4
    local tb = far == 0 ? 0 : far < 255 ? 1 : far < 65535 ? 2 : 4
    local out = UInt8[]
    local put = (x, w) -> for k in 0:w-1; push!(out, (x >> 8k) % UInt8); end
    put(base, 4); put(span, 4); put(far, 4)
    put(first > 0 ? first - base + 1 : 0, lb)
    for i in 1:n
        put(locs[3i-2] > 0 ? locs[3i-2] - base + 1 : 0, lb)
        put(max(locs[3i-1], 0), tb); put(max(locs[3i], 0), tb)
    end
    return String(out)
end
