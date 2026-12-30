# One slot of Julia's exception stack, a backtrace or an exception: a type of its own, so what the program throws is
# told from what its own Any arrays hold (src/julia/type_flow.jl keeps one set of types per element type)
@quarantine pin"julia/src/julia_internal.h:1534 _jl_excstack_t" "a slot of Julia's exception stack has its own C type, never a boxed array's element" Core.Any struct jl_excstack_slot_t
    value::Any
end

# Julia's exception stack (julia/src/julia_internal.h:1534 _jl_excstack_t): its top's index, the size
# of its buffer and the buffer, each entry two slots, the backtrace and then the exception (Julia's: the
# backtrace's raw frames, their count and the exception)
@quarantine pin"julia/src/julia_internal.h:1534 _jl_excstack_t" "Julia's task holds a stack of the exceptions thrown and not yet handled, its entries in one growable buffer" Core.Memory mutable struct jl_excstack_t
    top::Int
    escaped::Int       # the top as an exception left an export (jl_escape_excstack), 0 once another is pushed
    reserved_size::Int
    raw::Memory{jl_excstack_slot_t}
end

# the task's exception stack (julia/src/julia_threads.h:284, jl_task_t's `excstack`), none until its
# first push; a module's one task holds it, one per instance
@quarantine pin"julia/src/julia_internal.h:1534 _jl_excstack_t" "Julia's exception stack belongs to the task, outliving every call (julia/src/julia_threads.h:284 jl_task_t.excstack)" Core.Ref const jl_current_task_excstack = Ref{Union{Nothing,jl_excstack_t}}(nothing)

# ---- Julia's runtime: libjulia's functions the code generator calls, each rooted in every closed world (RUNTIME_ROOTS) ----
# The functions of Julia's own C runtime (src/rtutils.c, src/runtime_intrinsics.c, julia.h, builtins.c)
# which Julia's codegen calls: the raises where a builtin or an intrinsic fails, each building Julia's
# exception and throwing it through the runtime's thrower (src/runtime/common/errors_patch.jl
# Error._throwWithCurrentStackTrace), jl_egal where === compares no inline, and a type tag's type.
# They have no dart counterpart: dart raises its own errors in dart code (boxed_int.dart's
# `throw IntegerDivisionByZeroException()`), where Julia's are raised by its runtime, so they are
# quarantined, each naming Julia's own function. libjulia is linked whole into every Julia process, so
# each is in every closed world (dev/skeleton.jl roots every function of this section), and the code
# generator emits one only where its code calls it.

# jl_diverror_exception, raised by checked_sdiv_int and its kin at a zero divisor (runtime_intrinsics.c)
@quarantine pin"julia/src/runtime_intrinsics.c:1245 jl_intrinsiclambda_checkeddiv" "Julia's runtime raises DivideError where a checked integer division fails" Core.DivideError @noinline throw_divide_error()::Union{} =
    Runtime.Error__throw_with_current_stack_trace(DivideError())

# the ArgumentError Julia's codegen raises where memorynew's element count is negative or its byte size
# too large for the address width (cgutils.cpp emit_memorynew's error_unless over jlargumenterror_func,
# genericmemory.c _new_genericmemory_'s jl_exceptionf), its message Julia's
@quarantine pin"julia/src/cgutils.cpp:4563 emit_memorynew" "julia/src/cgutils.cpp:4563 emit_memorynew raises ArgumentError where a GenericMemory's size is invalid, as julia/src/genericmemory.c:55 _new_genericmemory_ does" Core.ArgumentError @noinline throw_invalid_memory_size()::Union{} =
    Runtime.Error__throw_with_current_stack_trace(ArgumentError("invalid GenericMemory size: the number of elements is either negative or too large for system address width"))

# jl_memory_exception (julia.h), the OutOfMemoryError Julia's allocator throws where a memory's
# allocation (genericmemory.c jl_alloc_genericmemory_unchecked, through jl_gc_managed_malloc) cannot be
# satisfied
@quarantine pin"julia/src/genericmemory.c:30 jl_alloc_genericmemory_unchecked" "julia/src/genericmemory.c:30 jl_alloc_genericmemory_unchecked raises Julia's OutOfMemoryError where a memory's allocation cannot be satisfied" Core.OutOfMemoryError @noinline throw_out_of_memory()::Union{} =
    Runtime.Error__throw_with_current_stack_trace(OutOfMemoryError())

# jl_atomic_error, raised by Julia's codegen (cgutils.cpp emit_atomic_error) where an access's atomic
# ordering does not fit its field, with codegen's message
@quarantine pin"julia/src/rtutils.c:181 jl_atomic_error" "julia/src/rtutils.c:181 jl_atomic_error raises ConcurrencyViolationError with codegen's message" Core.ConcurrencyViolationError @noinline throw_atomic_error(msg::String)::Union{} =
    Runtime.Error__throw_with_current_stack_trace(ConcurrencyViolationError(msg))

# jl_error (julia/src/rtutils.c:35), which the builtins raise where Julia's runtime refuses an operation
# with a message (jl_errorf, :73; get_checked_fieldindex's refusals of a write, julia/src/builtins.c:999):
# ErrorException of the message
@quarantine pin"julia/src/rtutils.c:35 jl_error" "Julia's runtime raises ErrorException with the message of a refused operation" Core.ErrorException @noinline jl_error(msg::String)::Union{} =
    Runtime.Error__throw_with_current_stack_trace(ErrorException(msg))

# jl_undefref_exception, raised where an undefined field or array element is read (rtutils.c)
@quarantine pin"julia/src/cgutils.cpp:1640 null_pointer_check" "Julia's runtime raises UndefRefError where an undefined reference is read" Core.UndefRefError @noinline throw_undef_ref_error()::Union{} =
    Runtime.Error__throw_with_current_stack_trace(UndefRefError())

# jl_undefined_var_error, which Julia's codegen calls where a variable is read before it is assigned
# (julia/src/cgutils.cpp:1596 undef_var_error_ifnot): UndefVarError of the variable, the task's world
# age and the scope it was looked up in (a symbol such as :local, or a module), built by Base's
# constructor, whose world is jl_get_tls_world_age's (julia/base/boot.jl UndefVarError). dart raises a
# late local read before its write in dart code (sdk/lib/_internal/wasm/common/error_utils.dart:188
# _throwLateErrorLocalNI, LateError.localNI); Julia's error is its runtime's
@quarantine pin"julia/src/rtutils.c:142 jl_undefined_var_error" "julia/src/rtutils.c:142 jl_undefined_var_error raises UndefVarError with the variable, the task's world age and the scope" Core.UndefVarError @noinline jl_undefined_var_error(var::Symbol, @nospecialize(scope::Union{Module,Symbol}))::Union{} =
    Runtime.Error__throw_with_current_stack_trace(UndefVarError(var, scope))

# jl_bounds_error_int, raised with the indexed value and the integer index where a bounds check fails
# (rtutils.c); BoundsError's constructor specializes on its index, so the index is an Int, as the C
# runtime's size_t
@quarantine pin"julia/src/rtutils.c:189 jl_bounds_error" "Julia's runtime raises BoundsError with the value and the index where a bounds check fails" Core.BoundsError @noinline throw_bounds_error(@nospecialize(a::Any), i::Int)::Union{} =
    Runtime.Error__throw_with_current_stack_trace(BoundsError(a, i))

# jl_has_no_field_error (julia/src/rtutils.c:169), raised by jl_field_index (julia/src/datatype.c:1781)
# where a type has no field of the name: FieldError of the type and the name
@quarantine pin"julia/src/rtutils.c:169 jl_has_no_field_error" "julia/src/rtutils.c:169 jl_has_no_field_error raises FieldError with the type and the field's name" Core.FieldError @noinline throw_field_error(t::DataType, fld::Symbol)::Union{} =
    Runtime.Error__throw_with_current_stack_trace(FieldError(t, fld))

# jl_type_error (julia/src/rtutils.c:135), raised by jl_new_structv (julia/src/datatype.c:1639) where a
# value given to a struct is not of its field's type: TypeError of the function's name, the empty
# context jl_type_error_rt passes (:113), the expected type and the value
@quarantine pin"julia/src/rtutils.c:135 jl_type_error" "Julia's runtime raises TypeError with the function's name, an empty context, the expected type and the value" Core.TypeError @noinline jl_type_error(fname::Symbol, @nospecialize(expected::Type), @nospecialize(got::Any))::Union{} =
    Runtime.Error__throw_with_current_stack_trace(TypeError(fname, "", expected, got))

# get_checked_fieldindex's error for a field named by neither an index nor a Symbol
@quarantine pin"julia/src/builtins.c:994 get_checked_fieldindex" "julia/src/builtins.c:994 get_checked_fieldindex raises TypeError of getfield, a Union of Int and Symbol expected" Core.TypeError @noinline throw_field_name_error(@nospecialize(name::Any))::Union{} =
    Runtime.Error__throw_with_current_stack_trace(TypeError(:getfield, "", Union{Int,Symbol}, name))

# jl_method_error (julia/src/gf.c:3057), raised by the builtin throw_methoderror (builtins.c:604) where
# Julia's inference proved no method matches a call: MethodError of the function and its arguments'
# tuple (jl_f_tuple). Julia records the task's world age, by which its message tells such an error from one a program
# makes itself (MethodError's two-argument constructor's, typemax(UInt)); a module has one world, its first
@quarantine pin"julia/src/gf.c:3057 jl_method_error" "julia/src/gf.c:3057 jl_method_error raises MethodError with the function and the tuple of its arguments" Core.MethodError @noinline throw_method_error(@nospecialize(f::Any), @nospecialize(args::Tuple))::Union{} =
    Runtime.Error__throw_with_current_stack_trace(MethodError(f, args, UInt(1)))

# Julia's egal of two values of any classes, which Julia's codegen calls for `===` where it cannot
# compare its operands inline (julia/src/codegen.cpp:3379 emit_box_compare: the pointers, then the
# type tags, then jl_egal__unboxed): jl_egal_ (julia.h:1885), its pointer and tag tests and
# jl_egal__unboxed_'s switch over the value's class, the intrinsifier's egal arm (wasm_egal), each
# class's arm builtins.c's own. A root of every closed world, as every function of this section
@quarantine pin"julia/src/julia.h:1885 jl_egal_" "julia/src/julia.h:1885 jl_egal_ compares two values by their pointers, their type tags and then jl_egal__unboxed_'s arm for their class" Core.Bool @noinline jl_egal(@nospecialize(a::Any), @nospecialize(b::Any))::Bool =
    wasm_egal(a, b)

"""
    wasm_egal(a, b) -> Bool

jl_egal_'s body, which the intrinsifier writes as a class-id switch over the closed world's
classes (src/intrinsics.jl, the egal arm): each class's arm Julia's own (builtins.c:243
jl_egal__bitstag, :100 compare_fields), a field that holds a reference compared by jl_egal again.
Natively Julia's `===`.
"""
@quarantine pin"julia/src/builtins.c:237 jl_egal__unboxed" "julia/src/builtins.c:237 jl_egal__unboxed compares two values of one type by that type's arm; WasmTarget's arm is a class-id switch the intrinsifier writes" Core.:(===) @noinline wasm_egal(@nospecialize(a::Any), @nospecialize(b::Any))::Bool = a === b

# Julia's type of a type tag: a value's header holds its tag, the type read from the table of tags'
# types (julia.h:971 jl_to_typeof over jl_small_typeof). A class id is WasmTarget's tag of every
# class, its type read from the table of each class's type value, translator.classes by id; the code
# generator lowers the call to that read
# (src/intrinsics.jl), and natively no tag exists, so the body raises
@quarantine pin"julia/src/julia.h:971 jl_to_typeof" "julia/src/julia.h:971 jl_to_typeof reads a type tag's type from the table of tags' types (jl_small_typeof)" Core.DataType @noinline jl_to_typeof(tag::Int32)::DataType =
    _wasm_only(Core.DataType)

# JL_TYPECHK (julia.h), the check Julia's isa and typeassert builtins make of their type argument
# (builtins.c:584 in jl_f_isa, :591 in jl_f_typeassert): the value itself where it is a type, else
# Julia's TypeError naming the builtin; the code generator calls it before a run-time type test
@quarantine pin"julia/src/builtins.c:581 jl_f_isa" "julia/src/builtins.c:581 jl_f_isa checks its type argument (JL_TYPECHK), raising TypeError naming the builtin, as jl_f_typeassert does" Core.TypeError @noinline jl_typechk_type(fname::Symbol, @nospecialize(t::Any))::Type =
    jl_typetagis(t, Type) ? Runtime.unsafe_cast(Type, t) : Runtime.Error__throw_with_current_stack_trace(TypeError(fname, "", Type, t))

# A tuple's field tested as Julia tests the tuple: jl_isa(x, T) of a tuple is jl_subtype(jl_typeof(x), T)
# (julia/src/subtype.c:2511), a tuple's type holding each field's jl_typeof, so subtype_tuple tests a
# field by its type. A field holding a type value is tested by the value's kind (DataType, Union, UnionAll
# or TypeofBottom), never by itself as jl_isa's Type{T} arm takes a value outside a tuple:
# (Int64, 1) isa Tuple{Type{Int64},Int64} is false. Any other value is a subtype by its type exactly
# where jl_isa holds it. `nothing` is the null reference, which has no tag to read. The field test of Record._checkRecordType (src/intrinsics.jl), where dart calls
# _isSubtype.
@quarantine pin"julia/src/subtype.c:1348 subtype_tuple" "julia/src/subtype.c:1348 subtype_tuple tests a tuple's fields by their types, each field's jl_typeof, so a type value in a field by its kind" Core.Bool @noinline jl_subtype_typeof(@nospecialize(o::Any), t::Type)::Bool =
    o !== nothing && jl_typetagis(o, Type) ? Runtime._TypeUniverse_is_subtype(jl_to_typeof(Runtime.ClassID_get_id(o)), t, nothing) : Runtime._is_subtype(o, t)

# jl_egal of two host references, a field of a class the egal arm compares (src/intrinsics.jl): wasm
# reads no externref's bits, so the two are compared as dart compares two JS values, JSValue's ==, by
# areEqualInJS, JS's === (Runtime.are_equal_in_js)
@quarantine pin"sdk/lib/_internal/wasm/js_common/js_helper.dart:42 JSValue.==" "sdk/lib/_internal/wasm/js_common/js_helper.dart:42 JSValue.== compares two JS values by areEqualInJS, JS's ===, where Julia's jl_egal compares a field's bits (julia/src/builtins.c:100 compare_fields), which wasm cannot read of a host reference" Core.Bool @noinline jl_egal_host_references(l::WasmExternRef, r::WasmExternRef)::Bool =
    Runtime.are_equal_in_js(l, r)

# compiler-rt's 128-bit division and remainder (compiler-rt/lib/builtins at the llvm pin), the libcalls
# LLVM's WebAssembly backend makes for an i128 SDIV, SREM, UDIV and UREM (src/llvm/legalize_integer_types.jl,
# ExpandIntRes_SDIV and its kin: wasm has no UDIVREM of an i128), each ported over WasmTarget's 128-bit
# integers (src/intrinsics.jl's int128 arm) and their 64-bit halves, utwords' s.low and s.high, a
# remainder returned beside the quotient where the C stores it through a pointer. Julia's checks run
# first (checked_sdiv_int and its kin raise DivideError), so no divisor is 0

# The 128-bit dividend (u1, u0) divided by v where the quotient fits in 64 bits, and the remainder
# (Hacker's Delight's divlu: Knuth's Algorithm D in 32-bit digits)
@quarantine pin"compiler-rt/lib/builtins/udivmodti4.c:23 udiv128by64to64default" "compiler-rt/lib/builtins/udivmodti4.c:23 udiv128by64to64default divides a 128-bit dividend by a 64-bit divisor in 32-bit digits, Knuth's Algorithm D" Core.UInt64 @noinline function udiv128by64to64default(u1::UInt64, u0::UInt64, v::UInt64)::Tuple{UInt64,UInt64}
    local n_udword_bits = 64
    local b = UInt64(1) << (n_udword_bits ÷ 2)   # Number base (32 bits)
    local un64::UInt64 = u1; local un10::UInt64 = u0
    # Shift amount for normalization
    local s = leading_zeros(v)
    if s > 0
        # Normalize the divisor
        v = v << s
        un64 = (u1 << s) | (u0 >> (n_udword_bits - s))
        un10 = u0 << s   # Shift dividend left
    else
        # Avoid undefined behavior of (u0 >> 64)
        un64 = u1
        un10 = u0
    end
    # Break divisor up into two 32-bit digits
    local vn1 = v >> (n_udword_bits ÷ 2)
    local vn0 = v & 0xFFFFFFFF
    # Break right half of dividend into two digits
    local un1 = un10 >> (n_udword_bits ÷ 2)
    local un0 = un10 & 0xFFFFFFFF
    # Compute the first quotient digit, q1
    local q1 = div(un64, vn1)
    local rhat = un64 - q1 * vn1
    # q1 has at most error 2. No more than 2 iterations
    while q1 >= b || q1 * vn0 > b * rhat + un1
        q1 = q1 - UInt64(1)
        rhat = rhat + vn1
        rhat >= b && break
    end
    local un21 = un64 * b + un1 - q1 * v
    # Compute the second quotient digit
    local q0 = div(un21, vn1)
    rhat = un21 - q0 * vn1
    # q0 has at most error 2. No more than 2 iterations
    while q0 >= b || q0 * vn0 > b * rhat + un0
        q0 = q0 - UInt64(1)
        rhat = rhat + vn1
        rhat >= b && break
    end
    return (q1 * b + q0, (un21 * b + un0 - q0 * v) >> s)
end

# The 128-by-64 step: x86-64's divq where the target is x86-64, udiv128by64to64default elsewhere, wasm among them
@quarantine pin"compiler-rt/lib/builtins/udivmodti4.c:84 udiv128by64to64" "compiler-rt/lib/builtins/udivmodti4.c:84 udiv128by64to64 takes udiv128by64to64default on a target other than x86-64" Core.UInt64 @noinline udiv128by64to64(u1::UInt64, u0::UInt64, v::UInt64)::Tuple{UInt64,UInt64} =
    udiv128by64to64default(u1, u0, v)

# a / b and a % b
@quarantine pin"compiler-rt/lib/builtins/udivmodti4.c:100 __udivmodti4" "compiler-rt/lib/builtins/udivmodti4.c:100 __udivmodti4 is the quotient and remainder of two 128-bit integers, a 64-bit divisor through the 128-by-64 step, a wider one by shift and subtract" Core.UInt128 @noinline function udivmodti4(a::UInt128, b::UInt128)::Tuple{UInt128,UInt128}
    local n_utword_bits = 128
    local dividend = a
    local divisor = b
    local quotient_low = UInt64(0); local quotient_high = UInt64(0); local remainder_low = UInt64(0)
    if divisor > dividend
        return (UInt128(0), dividend)
    end
    local dividend_low = dividend % UInt64
    local dividend_high = (dividend >> 64) % UInt64
    local divisor_low = divisor % UInt64
    local divisor_high = (divisor >> 64) % UInt64
    # When the divisor fits in 64 bits, we can use an optimized path
    if divisor_high == UInt64(0)
        if dividend_high < divisor_low
            # The result fits in 64 bits
            (quotient_low, remainder_low) = udiv128by64to64(dividend_high, dividend_low, divisor_low)
            quotient_high = UInt64(0)
        else
            # First, divide with the high part to get the remainder in dividend.s.high. After that
            # dividend.s.high < divisor.s.low
            quotient_high = div(dividend_high, divisor_low)
            dividend_high = rem(dividend_high, divisor_low)
            (quotient_low, remainder_low) = udiv128by64to64(dividend_high, dividend_low, divisor_low)
        end
        # remainder.s.high = 0
        return ((UInt128(quotient_high) << 64) | UInt128(quotient_low), UInt128(remainder_low))
    end
    # 0 <= shift <= 63
    local shift = leading_zeros(divisor_high) - leading_zeros(dividend_high)
    divisor <<= shift
    quotient_high = UInt64(0)
    quotient_low = UInt64(0)
    while shift >= 0
        quotient_low <<= 1
        # Branch free version of: if (dividend.all >= divisor.all) dividend.all -= divisor.all, carry = 1
        local s = reinterpret(UInt128, reinterpret(Int128, divisor - dividend - UInt128(1)) >> (n_utword_bits - 1))
        quotient_low |= (s % UInt64) & UInt64(1)
        dividend -= divisor & s
        divisor >>= 1
        shift -= 1
    end
    return ((UInt128(quotient_high) << 64) | UInt128(quotient_low), dividend)
end

# a / b
@quarantine pin"compiler-rt/lib/builtins/udivti3.c:19 __udivti3" "compiler-rt/lib/builtins/udivti3.c:19 __udivti3 is __udivmodti4's quotient" Core.UInt128 @noinline udivti3(a::UInt128, b::UInt128)::UInt128 = udivmodti4(a, b)[1]

# a % b
@quarantine pin"compiler-rt/lib/builtins/umodti3.c:19 __umodti3" "compiler-rt/lib/builtins/umodti3.c:19 __umodti3 is __udivmodti4's remainder" Core.UInt128 @noinline umodti3(a::UInt128, b::UInt128)::UInt128 = udivmodti4(a, b)[2]

# a / b, signed: the magnitudes' quotient, negated where the signs differ
@quarantine pin"compiler-rt/lib/builtins/divti3.c:24 __divti3" "compiler-rt/lib/builtins/divti3.c:24 __divti3 returns compiler-rt/lib/builtins/int_div_impl.inc:73 __divXi3, the magnitudes' quotient (COMPUTE_UDIV, __udivmodti4's) with the operands' signs' xor" Core.Int128 @noinline function divti3(a::Int128, b::Int128)::Int128
    local N = 127
    local s_a = a >> N   # s_a = a < 0 ? -1 : 0
    local s_b = b >> N   # s_b = b < 0 ? -1 : 0
    local a_u = reinterpret(UInt128, a ⊻ s_a) + reinterpret(UInt128, -s_a)   # negate if s_a == -1
    local b_u = reinterpret(UInt128, b ⊻ s_b) + reinterpret(UInt128, -s_b)   # negate if s_b == -1
    s_a ⊻= s_b   # sign of quotient
    return reinterpret(Int128, (udivmodti4(a_u, b_u)[1] ⊻ reinterpret(UInt128, s_a)) + reinterpret(UInt128, -s_a))   # negate if s_a == -1
end

# a % b, signed: the magnitudes' remainder, the dividend's sign
@quarantine pin"compiler-rt/lib/builtins/modti3.c:24 __modti3" "compiler-rt/lib/builtins/modti3.c:24 __modti3 returns compiler-rt/lib/builtins/int_div_impl.inc:85 __modXi3, the magnitudes' remainder (ASSIGN_UMOD, __udivmodti4's) with the dividend's sign" Core.Int128 @noinline function modti3(a::Int128, b::Int128)::Int128
    local N = 127
    local s = b >> N   # s = b < 0 ? -1 : 0
    local b_u = reinterpret(UInt128, b ⊻ s) + reinterpret(UInt128, -s)   # negate if s == -1
    s = a >> N   # s = a < 0 ? -1 : 0
    local a_u = reinterpret(UInt128, a ⊻ s) + reinterpret(UInt128, -s)   # negate if s == -1
    local res = udivmodti4(a_u, b_u)[2]
    return reinterpret(Int128, (res ⊻ reinterpret(UInt128, s)) + reinterpret(UInt128, -s))   # negate if s == -1
end

# _jl_symbol (julia/src/symbol.c:78), the Symbol of a name holding no NUL: the symbol table's node of the
# name where it is one (symtab_lookup), or a new one
# (mk_symbol) stored through the slot the lookup found (:96), the table's root or a node's child. One
# thread runs a module, so the lock and the second lookup under it (:90-93) have nothing to wait for.
# The code generator calls it for every symbol constant, as Julia's image loader interns each symbol of
# the image by its name (julia/src/staticdata.c:2044 jl_read_symbols, :2055 `_jl_symbol(str, len)`), so
# a symbol a program makes at run time (jl_symbol_n) is the constant of its name, one object. Julia's check of
# a name too long for a symbol (:83, ArgumentError past MAX_SYM_LEN :21, INTPTR_MAX less jl_sym_t's three
# words, the tag and the NUL) cannot fire here: a String's length is its data array's, a wasm array's u32
# (array.len), far under it, so the comparison is false for every String, as LLVM folds an i32's zero extension
# compared past its range; the port leaves it out, and with it the thrower no symbol constant's initializer needs
@quarantine pin"julia/src/symbol.c:78 _jl_symbol" "Julia's _jl_symbol answers the symbol table's node of a name, made and stored where it is none; Julia's image loader interns every symbol of the image by its name (julia/src/staticdata.c:2044 jl_read_symbols)" Core.Symbol @noinline function _jl_symbol(name::String)::Symbol
    local node, parent, right = symtab_lookup(name)
    if node === nothing
        node = mk_symbol(name)
        parent === nothing ? (jl_symtab.root = node) : wasm_symbol_set_child!(parent, right, node)
    end
    return node
end

# The task's exception stack (julia/src/julia_internal.h:1534 _jl_excstack_t, the task's `excstack`,
# julia_threads.h:284): Julia's own array of entries and the index of its top, each entry the
# backtrace its throw recorded and then the exception. A throw pushes its entry (task.c:756
# throw_internal; the runtime's Error._throw, src/intrinsics.jl), an enter records the top
# (codegen.cpp:9359) and its pop_exception restores it (codegen.cpp:6231), the_exception reads the
# top (codegen.cpp:6675), rethrow() and rethrow(e) raise it without pushing (src/code_generator.jl
# visit_rethrow), and an export's entry empties it (src/functions.jl), as the host's JL_CATCH restores
# it after a call that escaped (julia.h:2555). An entry's backtrace is one object, the embedder's stack
# trace, where Julia's is its raw frames and their count. formal(dev/formal/TaskExcStack.tla) Agrees

# jl_copy_excstack: the entries below `src`'s top copied into `dest`, whose top becomes `src`'s
@quarantine pin"julia/src/rtutils.c:379 jl_copy_excstack" "Julia's exception stack grows by copying its entries into a larger buffer" Core.Nothing @noinline function jl_copy_excstack(dest::jl_excstack_t, src::jl_excstack_t)::Nothing
    for i in 1:src.top
        @inbounds dest.raw[i] = src.raw[i]
    end
    dest.top = src.top
    return nothing
end

# jl_reserve_excstack: the task's stack, made where it has none, replaced by one of exactly
# `reserved_size` slots, its entries copied, where its own is smaller
@quarantine pin"julia/src/rtutils.c:386 jl_reserve_excstack" "Julia's task holds its exception stack in a buffer reserved to the size a push needs" Core.Memory @noinline function jl_reserve_excstack(reserved_size::Int)::Nothing
    local s = jl_current_task_excstack[]
    s !== nothing && s.reserved_size >= reserved_size && return nothing
    local new_s = jl_excstack_t(0, 0, reserved_size, Memory{jl_excstack_slot_t}(undef, reserved_size))
    s === nothing || jl_copy_excstack(new_s, s)
    jl_current_task_excstack[] = new_s
    return nothing
end

# jl_push_excstack: an entry pushed above the top, its backtrace and then its exception
@quarantine pin"julia/src/rtutils.c:402 jl_push_excstack" "every throw pushes its exception and backtrace on the task's exception stack (julia/src/task.c:756 throw_internal)" Core.Nothing @noinline function jl_push_excstack(@nospecialize(exception::Any), @nospecialize(bt::Any))::Nothing
    jl_reserve_excstack(jl_excstack_state() + 2)
    local s = jl_current_task_excstack[]::jl_excstack_t
    @inbounds s.raw[s.top + 1] = jl_excstack_slot_t(bt)
    @inbounds s.raw[s.top + 2] = jl_excstack_slot_t(exception)
    s.top += 2
    s.escaped = 0
    return nothing
end

# jl_excstack_state: the top's index, 0 where the task has no stack
@quarantine pin"julia/src/rtutils.c:364 jl_excstack_state" "Julia's codegen records the exception stack's depth at a try region's enter (julia/src/codegen.cpp:9359)" Core.Int @noinline function jl_excstack_state()::Int
    local s = jl_current_task_excstack[]
    return s === nothing ? 0 : s.top
end

# jl_restore_excstack: the top set back to `state`, the index an enter recorded
@quarantine pin"julia/src/rtutils.c:370 jl_restore_excstack" "Julia's codegen restores the exception stack's depth at a pop_exception (julia/src/codegen.cpp:6231), and the host's JL_CATCH after a call that escaped (julia/src/julia.h:2555)" Core.Int @noinline function jl_restore_excstack(state::Int)::Nothing
    local s = jl_current_task_excstack[]
    s === nothing || (s.top = state)
    return nothing
end

# jl_escape_excstack: an exception leaves the export the host called. The host is the catching frame, so the top is set back to `state`; where the
# host lets the exception pass to a Julia frame that called the host, it is not caught there, and `escaped` keeps the top it had
@quarantine pin"julia/src/rtutils.c:370 jl_restore_excstack" "the host's JL_CATCH restores the depth of the stack (julia/src/julia.h:2555), but WebAssembly's cannot be told from a host that lets the exception pass" Core.Int @noinline function jl_escape_excstack(state::Int)::Nothing
    local s = jl_current_task_excstack[]
    s === nothing && return nothing
    s.escaped == 0 && (s.escaped = s.top)
    s.top = state
    return nothing
end

# jl_escaped_bt_data: the backtrace of the exception that left an export, `nothing` where another was pushed since. Each throw makes its own, and a
# rethrow keeps it, so a catch knows by it whether that exception is the one it lands with
@quarantine pin"julia/src/julia_internal.h:1558 jl_excstack_bt_data" "an entry's backtrace lies below its exception" Core.Any @noinline function jl_escaped_bt_data()::Any
    local s = jl_current_task_excstack[]::jl_excstack_t
    return s.escaped == 0 ? nothing : @inbounds s.raw[s.escaped - 1].value
end

# jl_land_excstack: a catch lands, `same` whether with the exception that left an export: its entry is the top again, as in Julia, whose throw
# leaves its entry on the stack whatever C frames it passes. A slot above the top keeps its value until a push, which sets `escaped` to 0, writes it
@quarantine pin"julia/src/task.c:756 throw_internal" "a throw's entry is the top of the stack where a catch lands, whatever frames of C it passed" Core.Nothing @noinline function jl_land_excstack(same::Bool)::Nothing
    local s = jl_current_task_excstack[]::jl_excstack_t
    same && (s.top = s.escaped)
    s.escaped = 0
    return nothing
end

# jl_excstack_exception: the exception of the entry whose top is `itr`
@quarantine pin"julia/src/julia_internal.h:1549 jl_excstack_exception" "an entry's exception is its last slot" Core.Int @noinline jl_excstack_exception(s::jl_excstack_t, itr::Int)::Any =
    @inbounds s.raw[itr].value

# jl_excstack_bt_data, of the top's entry: the backtrace its throw recorded, the slot below its exception
@quarantine pin"julia/src/julia_internal.h:1558 jl_excstack_bt_data" "an entry's backtrace lies below its exception" Core.Any @noinline function jl_excstack_bt_data()::Any
    local s = jl_current_task_excstack[]::jl_excstack_t
    return @inbounds s.raw[s.top - 1].value
end

# jl_current_exception: the top's exception, `nothing` where the stack is empty, which Julia's
# the_exception reads (julia/src/codegen.cpp:6675)
@quarantine pin"julia/src/jlapi.c:193 jl_current_exception" "Julia's the_exception reads the top of the task's exception stack" Core.Any @noinline function jl_current_exception()::Any
    local s = jl_current_task_excstack[]
    return s !== nothing && s.top != 0 ? jl_excstack_exception(s, s.top) : nothing
end

# jl_rethrow up to its raise: the top's exception, Julia's ErrorException raised (jl_error, a throw,
# which pushes) where the stack is empty; the code generator raises it without a push
# (throw_internal(ct, NULL), src/code_generator.jl visit_rethrow)
@quarantine pin"julia/src/task.c:801 jl_rethrow" "Julia's rethrow() raises the top of the task's exception stack, or ErrorException where it is empty" Core.ErrorException @noinline function jl_rethrow()::Any
    local s = jl_current_task_excstack[]
    (s === nothing || s.top == 0) && Runtime.Error__throw_with_current_stack_trace(ErrorException("rethrow() not allowed outside a catch block"))
    return jl_excstack_exception(s, s.top)
end

# jl_rethrow_other up to its raise: the top's exception overwritten with `e`, Julia's ErrorException
# raised where the stack is empty; the code generator raises it without a push
@quarantine pin"julia/src/task.c:810 jl_rethrow_other" "Julia's rethrow(e) overwrites the exception on the top of the task's exception stack and raises it, or ErrorException where it is empty" Core.ErrorException @noinline function jl_rethrow_other(@nospecialize(e::Any))::Any
    local s = jl_current_task_excstack[]
    (s === nothing || s.top == 0) && Runtime.Error__throw_with_current_stack_trace(ErrorException("rethrow(exc) not allowed outside a catch block"))
    @inbounds s.raw[s.top] = jl_excstack_slot_t(e)
    return e
end

# ---- end of Julia's runtime ----

# Julia's symbol table (julia/src/symbol.c:19 `static _Atomic(jl_sym_t*) symtab = NULL`): the root of the
# binary tree of every symbol, ordered by hash and then by name (symtab_lookup), none before the first
# symbol is made. A C static is initialized, never undefined, so its cell is a struct whose one field every
# constructor sets (no `new()` leaving it #undef, as RefValue's has, whose read Julia's codegen null-checks
# and raises UndefRefError from); a final binding holds the one cell, as object_patch's counter
# (src/runtime/common/object_patch.jl Object__hash_code_rnd). Natively never written: Julia's own table is
# the one every native symbol lives in, and the bodies that walk this one raise natively
@quarantine pin"julia/src/symbol.c:19 symtab" "Julia's symbol table (julia/src/symbol.c:19 symtab), which symtab_lookup walks, is one static root of a binary tree of jl_sym_t nodes, initialized to NULL; WasmTarget's is a cell whose one field, always set, holds the root Symbol" Core.Symbol mutable struct SymbolTable
    root::Union{Nothing,Symbol}
end

@quarantine pin"julia/src/symbol.c:19 symtab" "Julia's symbol table (julia/src/symbol.c:19 symtab) is one static root, NULL before the first symbol; WasmTarget's final binding holds its one cell, none in its root" Core.nothing const jl_symtab = SymbolTable(nothing)

# strncmp(str, jl_symbol_name(node), len) (julia/src/symbol.c:60), C's: the difference of the first
# differing bytes as unsigned chars, a name shorter than `len` ending at its NUL (the byte 0), else 0;
# `str` holds no NUL (jl_symbol_n's check)
@quarantine pin"julia/src/symbol.c:51 symtab_lookup" "Julia's symtab_lookup compares a name with a node's by strncmp up to the name's length, the node's NUL-terminated" Base.ncodeunits function symtab_strncmp(str::String, node_name::String, len::Int)::Int
    local n = ncodeunits(node_name)
    for i in 0:len-1
        local a = wasm_string_codeunit(str, i)
        local b = i < n ? wasm_string_codeunit(node_name, i) : 0x00
        a == b || return Int(a) - Int(b)
        a == 0x00 && return 0
    end
    return 0
end

# symtab_lookup (julia/src/symbol.c:51): the node of `name` in the symbol table, walked from its root by
# (hash, name), a node's hash subtracted as an intptr_t (:57) and its name compared by strncmp where the
# hashes meet (:59-60), the name found when the two agree to its length and the node's name ends there
# (:61); less goes left, else right (:67-70). Answers the node, or nothing, and the slot the walk ended
# at: the node it would hang below (nothing for the root) and whether as its right child
@quarantine pin"julia/src/symbol.c:51 symtab_lookup" "Julia's symtab_lookup walks the symbol table's binary tree by (hash, strncmp of the name), answering the node and the slot it ended at" Core.Symbol function symtab_lookup(name::String)::Tuple{Union{Nothing,Symbol},Union{Nothing,Symbol},Bool}
    local len = ncodeunits(name)
    local h = hash_symbol(name)
    local parent::Union{Nothing,Symbol} = nothing
    local right = false
    local node = jl_symtab.root
    while node !== nothing
        local x = reinterpret(Int, h - wasm_symbol_hash(node))
        if x == 0
            local node_name = String(node)
            x = symtab_strncmp(name, node_name, len)
            x == 0 && ncodeunits(node_name) == len && return (node, parent, right)
        end
        parent = node
        right = !(x < 0)
        node = wasm_symbol_child(node, right)
    end
    return (nothing, parent, right)
end

# mk_symbol (julia/src/symbol.c:35): a new symbol of a copy of the name's bytes (:45 memcpy), no
# children, its hash hash_symbol's (:44)
@quarantine pin"julia/src/symbol.c:35 mk_symbol" "Julia's mk_symbol allocates a symbol of the name's bytes copied, no children and the name's hash" Core.Symbol function mk_symbol(name::String)::Symbol
    local len = ncodeunits(name)
    local copy = Base._string_n(len)
    wasm_string_copy!(copy, 0, name, 0, len)
    return wasm_symbol_new(copy, hash_symbol(name))
end

# jl_pchar_to_string (julia/src/array.c:307): a new String of `len` bytes (jl_alloc_string) and, where `len` is
# positive, memcpy of the bytes at `p` into it; over WasmTarget's managed pointer (src/julia/classes.jl
# managed_pointer) each byte read through it (pointerref, src/intrinsics.jl) and written into the String's data
# array (wasm_string_write!), as memcpy copies them in order
@quarantine pin"julia/src/array.c:307 jl_pchar_to_string" "Julia's jl_pchar_to_string allocates a String of len bytes and copies the bytes at the pointer into it (memcpy)" Base.unsafe_load function jl_pchar_to_string(p::Ptr{UInt8}, len::Int)::String
    local s = Base._string_n(len)
    for i in 0:len-1
        wasm_string_write!(s, i, unsafe_load(p, i + 1))
    end
    return s
end

# the C library's strlen, which Base calls for a Symbol's name (julia/base/io.jl:886): the bytes before the NUL
# eight random bytes, the host's own (js/julia_host.mjs random_word, over crypto.getRandomValues). C's come of a generator seeded as Julia
# starts, which a module would have to seed from its host too
@quarantine pin"julia/src/sys.c:884 jl_rand" "Julia's runtime draws its own random words from a state the OS seeds; a wasm module has its host's" Core.UInt64 @noinline jl_rand()::UInt64 =
    ccall((:random_word, "julia"), UInt64, ())

# a package's own call of the function Base takes a byte Memory as a String by (JSON.jl's, of a text it unescaped)
@quarantine pin"julia/src/genericmemory.c:189 jl_genericmemory_to_string" "the first n bytes of a byte Memory as a String, the empty one where n is 0 (genericmemory.c:195)" Core.Memory jl_genericmemory_to_string(m::Memory{UInt8}, n::Int64)::String =
    n == 0 ? "" : wasm_memory_string(m, n)
@quarantine pin"julia/base/io.jl:884 write" "Base's write of a Symbol asks the C library's strlen of its name; WasmGC reads the bytes through the managed pointer" Base.unsafe_load function strlen(p::Cstring)::Csize_t
    local bytes = convert(Ptr{UInt8}, p)
    local n = 0
    while unsafe_load(bytes, n + 1) != 0x00
        n += 1
    end
    return Csize_t(n)
end

# the C library's memchr and memrchr, by which Base finds a byte in a dense array of them, from its start and from its end
# (julia/base/strings/search.jl:81, :135): the address of the first, or the last, of the `n` bytes at `p` that is `c`, or NULL
@quarantine pin"julia/base/strings/search.jl:81 _search" "Base finds a byte of an array by the C library's memchr; WasmGC reads the bytes through the managed pointer" Base.unsafe_load function memchr(p::Ptr{UInt8}, c::Int32, n::Csize_t)::Ptr{UInt8}
    local wanted = c % UInt8
    for i in 1:Int(n)
        unsafe_load(p, i) == wanted && return p + (i - 1)
    end
    return Ptr{UInt8}(0)
end
@quarantine pin"julia/base/strings/search.jl:135 _rsearch" "Base finds a byte of an array from its end by the C library's memrchr; WasmGC reads the bytes through the managed pointer" Base.unsafe_load function memrchr(p::Ptr{UInt8}, c::Int32, n::Csize_t)::Ptr{UInt8}
    local wanted = c % UInt8
    for i in Int(n):-1:1
        unsafe_load(p, i) == wanted && return p + (i - 1)
    end
    return Ptr{UInt8}(0)
end

# the C library's memcmp: below zero, zero or above it as the first bytes that differ, of `n`, do
@quarantine pin"julia/base/cmem.jl:54 memcmp" "Base compares two strings' bytes by the C library's memcmp; WasmGC reads them through the managed pointers" Base.unsafe_load function memcmp(a::Ptr{UInt8}, b::Ptr{UInt8}, n::Csize_t)::Int32
    for i in 1:Int(n)
        local x, y = unsafe_load(a, i), unsafe_load(b, i)
        x == y || return x < y ? Int32(-1) : Int32(1)
    end
    return Int32(0)
end

# C's malloc and its kin, by their own names (Base.Libc's functions, julia/base/libc.jl) and as Julia's runtime exports them
# (jl_malloc, julia/src/gc-common.c:543): memory the program frees by hand, here a Memory{UInt8} its pointers keep, so that
# `free` has nothing to do. NULL where there is no such room, as C answers. An object of Julia's cannot be stored in it.
@quarantine pin"julia/src/gc-common.c:543 jl_malloc" "a block of memory C gives, here a Memory{UInt8}, or NULL" Base.pointer @noinline function malloc(n::Csize_t)::Ptr{Cvoid}
    n > Csize_t(typemax(Int32)) && return C_NULL
    try
        return Ptr{Cvoid}(pointer(Memory{UInt8}(undef, Int(n))))
    catch
        return C_NULL
    end
end
@quarantine pin"julia/src/gc-common.c:554 jl_calloc" "a block of zeros C gives, or NULL where the two sizes' product is too large" Base.C_NULL @noinline function calloc(count::Csize_t, n::Csize_t)::Ptr{Cvoid}
    local whole, over = Core.Intrinsics.checked_umul_int(count, n)
    over && return C_NULL
    local p = malloc(whole)
    # a new Memory of WasmGC's is zeros already, which Julia's need not be
    p == C_NULL || for i in 1:Int(whole)
        unsafe_store!(Ptr{UInt8}(p), 0x00, i)
    end
    return p
end
@quarantine pin"julia/src/gc-common.c:569 jl_realloc" "a block of another size holding what the old one held" Base.unsafe_copyto! @noinline function realloc(p::Ptr{Cvoid}, n::Csize_t)::Ptr{Cvoid}
    local q = malloc(n)
    q == C_NULL || p == C_NULL || unsafe_copyto!(Ptr{UInt8}(q), Ptr{UInt8}(p), min(Int(n), wasm_pointer_extent(p)))
    return q
end
@quarantine pin"julia/src/gc-common.c:561 jl_free" "memory given back, which the collector does once no pointer into it is left" Core.Ptr free(p::Ptr{Cvoid})::Nothing = nothing
@quarantine pin"julia/src/gc-common.c:543 jl_malloc" "malloc, as Julia's runtime exports it" Base.Csize_t jl_malloc(n::Csize_t)::Ptr{Cvoid} = malloc(n)
@quarantine pin"julia/src/gc-common.c:554 jl_calloc" "calloc, as Julia's runtime exports it" Base.Csize_t jl_calloc(count::Csize_t, n::Csize_t)::Ptr{Cvoid} = calloc(count, n)
@quarantine pin"julia/src/gc-common.c:569 jl_realloc" "realloc, as Julia's runtime exports it" Base.Csize_t jl_realloc(p::Ptr{Cvoid}, n::Csize_t)::Ptr{Cvoid} = realloc(p, n)
@quarantine pin"julia/src/gc-common.c:561 jl_free" "free, as Julia's runtime exports it" Core.Ptr jl_free(p::Ptr{Cvoid})::Nothing = free(p)

# the C library's strcmp, by which Base orders two Symbols (julia/base/strings/basic.jl:365): the difference of the first bytes that differ
@quarantine pin"julia/base/strings/basic.jl:368 isless" "Base orders Symbols by the C library's strcmp of their names; WasmGC reads the bytes through the managed pointers" Base.unsafe_load function strcmp(a::Cstring, b::Cstring)::Cint
    local x, y = convert(Ptr{UInt8}, a), convert(Ptr{UInt8}, b)
    local n = 1
    while true
        local c, d = unsafe_load(x, n), unsafe_load(y, n)
        (c != d || c == 0x00) && return Cint(c) - Cint(d)
        n += 1
    end
end

# jl_cstr_to_string (julia/src/array.c:315): the String of the bytes at `p` up to their NUL, strlen's count
# (each byte read through the pointer until a 0) given to jl_pchar_to_string
@quarantine pin"julia/src/array.c:315 jl_cstr_to_string" "Julia's jl_cstr_to_string copies the NUL-terminated bytes at the pointer, strlen's count, into a String (jl_pchar_to_string)" Base.unsafe_load function jl_cstr_to_string(p::Ptr{UInt8})::String
    local n = 0
    while unsafe_load(p, n + 1) != 0x00
        n += 1
    end
    return jl_pchar_to_string(p, n)
end

# jl_symbol_n (julia/src/symbol.c:113), the Symbol a program makes of `len` bytes at `str`, Core's _Symbol's
# foreign call (julia/base/boot.jl:683), which Symbol of a String (:687, the String's jl_string_ptr), of a
# Vector{UInt8} (:692, its MemoryRef's address) and of a SubString{String} (julia/base/strings/substring.jl:195,
# its pointer) make: memchr's search of the bytes for a NUL (:115) raises ArgumentError (:116), else
# _jl_symbol's Symbol of them (:117). Over WasmTarget's managed pointer (src/julia/classes.jl managed_pointer)
# each byte is read through it (pointerref, src/intrinsics.jl), as memchr reads them in order; _jl_symbol's port
# takes the name as a String, its bytes copied by jl_pchar_to_string as mk_symbol copies them (:45). Under
# minify a symbol constant's name is its ordinal (src/symbols.jl get_mangled_symbol_name), so the walk's read of
# a name rejects there, located (src/intrinsics.jl, the symbol_name arm)
@quarantine pin"julia/src/symbol.c:113 jl_symbol_n" "Julia's jl_symbol_n refuses a name holding a NUL (memchr) and interns the rest (_jl_symbol)" Base.unsafe_load function jl_symbol_n(str::Ptr{UInt8}, len::Int)::Symbol
    for i in 1:len
        unsafe_load(str, i) == 0x00 &&
            Runtime.Error__throw_with_current_stack_trace(ArgumentError("Symbol name may not contain \\0"))
    end
    return _jl_symbol(jl_pchar_to_string(str, len))
end

# Julia's test of a value's kind by its type tag (julia.h:136 jl_typetagis, as jl_is_datatype and
# jl_is_uniontype read it): the value's class id against the classes under `K` (getConcreteClassIdRange,
# a kind's one class, or every kind for Type), the intrinsifier's class-id range check. The runtime's
# type code tests a type value's kind by it, holding no type test of its own (`isa`), as dart's type.dart
# tests by ClassID.getID. Natively no tag exists, so the body raises
@quarantine pin"julia/src/julia.h:136 jl_typetagis" "julia/src/julia.h:136 jl_typetagis tests a value's type tag" Core.Bool @noinline (jl_typetagis(@nospecialize(x::Any), ::Type{K})::Bool) where {K} =
    _wasm_only(Bool)

# A module's name and parent, which Julia holds in its jl_module_t: the fields of a Module's class, read by the
# intrinsifier (src/intrinsics.jl, the module_field arm). A root module, its own parent, holds `nothing` there
@quarantine pin"julia/src/module.c:2018 jl_module_name" "a module's name lies outside Julia's fields, in WasmTarget's Module class" Base.nameof @noinline module_name_field(m::Module)::Symbol =
    nameof(m)

@quarantine pin"julia/src/module.c:2019 jl_module_parent" "a module's parent lies outside Julia's fields, in WasmTarget's Module class" Base.parentmodule @noinline module_parent_field(m::Module)::Union{Nothing,Module} =
    parentmodule(m) === m ? nothing : parentmodule(m)

# the foreign calls jl_module_name and jl_module_parent, Base's nameof and parentmodule of a module only run time knows
@quarantine pin"julia/src/module.c:2018 jl_module_name" "Julia's runtime reads a module's name" Core.Module jl_module_name(m::Module)::Symbol =
    module_name_field(m)

@quarantine pin"julia/src/module.c:2019 jl_module_parent" "Julia's runtime reads a module's parent, a root's itself" Core.Module function jl_module_parent(m::Module)::Module
    local p = module_parent_field(m)
    return p === nothing ? m : p
end

# the DataType one type implies, or nothing (the foreign call jl_argument_datatype, which fieldnames and fieldcount of a
# type only run time knows make): itself, a variable's bound's, a UnionAll's body's, or before
# Julia 1.14 a Union's where its members' have one name
@static if VERSION < v"1.14-"
@quarantine pin"julia/src/rtutils.c:678 jl_argument_datatype" "Julia's runtime finds the DataType a type implies" Core.DataType function jl_argument_datatype(@nospecialize(t::Any))::Union{Nothing,DataType}
    if t isa DataType
        return t
    elseif t isa TypeVar
        return jl_argument_datatype(t.ub)
    elseif t isa UnionAll
        return jl_argument_datatype(t.body)
    elseif t isa Union
        local a = jl_argument_datatype(t.a)
        a === nothing && return nothing
        local b = jl_argument_datatype(t.b)
        return b === nothing || !jl_datatype_same_name(a, b) ? nothing : a
    end
    return nothing
end
else
# (Julia 1.14's answers for `Type{T}` what T implies, and nothing for a Union)
@quarantine pin"julia/src/rtutils.c:678 jl_argument_datatype" "Julia's runtime finds the DataType a type implies" Core.DataType function jl_argument_datatype(@nospecialize(t::Any))::Union{Nothing,DataType}
    if t isa DataType
        return t
    elseif t isa Core.TypeEq
        local T = t.T
        T === Union{} && return Core.TypeofBottom
        T isa TypeVar && return jl_argument_datatype(T.ub)
        T isa UnionAll && return jl_argument_datatype(T.body)
        return T isa DataType ? T : nothing
    elseif t isa TypeVar
        return jl_argument_datatype(t.ub)
    elseif t isa UnionAll
        return jl_argument_datatype(t.body)
    end
    return nothing
end
end

# Julia's test of whether a DataType is a tuple type (julia.h:1837 jl_is_tuple_type, its name the tuple's
# type name): the class the type value denotes, its classId, against the tuple classes of the closed
# world (each class that is a Tuple type), the intrinsifier's class-id range check; dart's
# `isRecord`, its _RecordType's class id. Natively no class id exists, so the body raises
@quarantine pin"julia/src/julia.h:1837 jl_is_tuple_type" "julia/src/julia.h:1837 jl_is_tuple_type tests whether a type is a tuple type" Core.Bool @noinline jl_is_tuple_type(t::DataType)::Bool =
    _wasm_only(Bool)

# Julia's test of whether a DataType is a Type{X} (julia.h:1855 jl_is_type_type, its name Type's): the
# class the type value denotes, its classId, against the closed world's Type{X} classes, the
# intrinsifier's class-id range check. Natively no class id exists, so the body raises
@quarantine pin"julia/src/julia.h:1855 jl_is_type_type" "julia/src/julia.h:1855 jl_is_type_type tests whether a type is a Type{X}" Core.Bool @noinline jl_is_type_type(t::DataType)::Bool =
    _wasm_only(Bool)

"""
    open_type(T, world) -> Bool

Whether neither the class table nor a tuple's fields decide a test against the type `T`: a UnionAll or a type of a free
type variable, which Julia decides by its environment (julia/src/subtype.c:1419 subtype), a tuple type with a Vararg
field (:1348 subtype_tuple), and the `Type{X}` of one or of a type that equals another (only_equal_to_itself). A Union is decided by its members, a tuple type by its fields.
"""
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment and a Vararg by its length, where dart's class table and record rule decide every type" Base.has_free_typevars function open_type(@nospecialize(T), world::NirWorld)::Bool
    (T isa UnionAll || T isa TypeVar) && return true
    # (Julia 1.14's types of one type value, no DataTypes, are decided by its own answers alone)
    T isa DataType || return Base.isType(T)
    Base.has_free_typevars(T) && return true
    Base.isType(T) && return open_type(T.parameters[1], world) || !only_equal_to_itself(T.parameters[1], world)
    return T <: Tuple && any(p -> p isa Core.TypeofVararg, T.parameters)
end

# whether no other type equals `X`: a tuple type with fields equals the UnionAll Tuple{<:A} (a tuple's fields are covariant, subtype.c:1348
# subtype_tuple), and Tuple{Union{A,B}} the Union of Tuple{A} and Tuple{B}; Union{}'s own and Type{Union{}} (subtype.c:438 obviously_unequal)
# are two equal types, and so are two of a name with such parameters
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "Julia's Type{X} holds every type equal to X (jl_types_equal), of which a tuple with fields has several" Core.Union function only_equal_to_itself(@nospecialize(X), world::NirWorld)::Bool
    X isa Union && return only_equal_to_itself(X.a, world) && only_equal_to_itself(X.b, world)
    X isa UnionAll && return false
    X isa DataType || return true
    (X === Core.TypeofBottom || X === Core.TypeofBottom.super) && return false
    X <: Tuple && return isempty(X.parameters)
    return !(X in world.respelled) && all(P -> only_equal_to_itself(P, world), X.parameters)
end

# `X` with each of its variables that allows one type replaced by that type, which Julia calls equal to it: `Vector{T} where Int<:T<:Int`
# is `Vector{Int}`, and `Vector{T} where T<:Union{}` is `Vector{Union{}}`
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "Julia's Type{X} holds every type equal to X (jl_types_equal), a UnionAll of one instance among them" Core.UnionAll function one_type_spelling(@nospecialize(X::Type))::Type
    X isa UnionAll || return X
    local v = X.var
    (v.ub === Union{} || v.lb === v.ub) && !Base.has_free_typevars(v.ub) && return one_type_spelling(X{v.ub})
    local body = X.body isa UnionAll ? one_type_spelling(X.body) : X.body
    return UnionAll(v, body)
end

# the class of the values of `Type{X}`: X's kind, or the open Type where a type equal to X is of another kind, as Tuple{<:A}
# is a UnionAll and Tuple{A} a DataType
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "Julia's Type{X} holds every type equal to X, of whatever kind; a WasmGC reference is of one class" Core.DataType function type_value_class(@nospecialize(X), world::NirWorld)::DataType
    local one_kind = only_equal_to_itself(X, world) || X === Core.TypeofBottom || X === Core.TypeofBottom.super
    if X isa UnionAll
        local body = X
        one_kind = true
        while body isa UnionAll
            one_kind &= body.var.lb === Union{} && body.var.ub !== Union{}      # (one that allows a single type equals the type made of it)
            body = body.body
        end
        one_kind &= body isa DataType && body.name !== Tuple.name
    end
    return one_kind ? typeof(X) : supertype(DataType)
end

"""
    OpenTypeTables(held, rows, bits)

Julia's own `<:` and `isa` between each open type of the module (open_type) and every type value it holds, asked when
the module is compiled. A type value's number is its class id, or for one that is no DataType its place in `held` past
the class ids. `rows` holds, per number, its type's place among the open types (-1 for one that is not open), then per
open type its four answers: the word of `bits` where the types below it start, then the type values that are instances
of it, then the types above it, each a bit per number, and how a tuple is tested (open_type_tuples). Equal rows of bits
are stored once.
"""
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment; WasmCodegen (src/reflection.jl finish_type_isa!) answers whether a type object is of a type from a table over the module's types, each entry Julia's answer when it compiles" Core.SimpleVector struct OpenTypeTables
    held::Core.SimpleVector
    rows::Vector{Int32}
    bits::Vector{UInt32}
end

"""
    open_type_tuples(S) -> Int32

How a tuple held in an open slot, whose type is its fields', is tested against the open type `S`: 0 where no tuple is of
it, 1 where every tuple is, 2 by the tuple's type, 3 field by field (a tuple type with a Vararg and no variable), 4 by its
fields' types together (one_element_type).
"""
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "Julia tests a tuple by its type, whose fields a WasmTarget record holds" Base.typeintersect function open_type_tuples(@nospecialize(S::Type))::Int32
    Base.has_free_typevars(S) && return Int32(2)
    Tuple <: S && return Int32(1)
    typeintersect(S, Tuple) === Union{} && return Int32(0)
    return S isa DataType ? Int32(3) : one_element_type(S) ? Int32(4) : Int32(2)
end

# whether `S` is a tuple type of one element type at every place, for some length or a fixed one, where a variable is that type or
# the length: NTuple{N,Real} where N, and NTuple{3,T} where T<:Real, whose values have fields of one type
@quarantine pin"julia/src/subtype.c:1348 subtype_tuple" "Julia tests a tuple's fields together where one variable is the type of each" Base.has_free_typevars function one_element_type(@nospecialize(S::Type))::Bool
    local variables = TypeVar[]
    local body = S
    while body isa UnionAll
        push!(variables, body.var)
        body = body.body
    end
    body isa DataType && body.name === Tuple.name && !isempty(body.parameters) || return false
    local first_ = body.parameters[1]
    local element, len = first_ isa Core.TypeofVararg ? (isdefined(first_, :T) ? first_.T : Any, isdefined(first_, :N) ? first_.N : nothing) : (first_, nothing)
    (first_ isa Core.TypeofVararg ? length(body.parameters) == 1 : all(p -> p === element, body.parameters)) || return false
    (element isa TypeVar ? element.lb === Union{} && !Base.has_free_typevars(element.ub) : !Base.has_free_typevars(element)) || return false
    return all(v -> v === element || v === len && v.lb === Union{} && v.ub === Any, variables)
end

# the tables of the module's open types (OpenTypeTables), over its classes by their ids and the type values of the
# other kinds its constants hold (src/julia/classes.jl closed_world_classes, `named_types`)
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment; WasmCodegen (src/reflection.jl finish_type_isa!) fills a type's table with Julia's answer for each type object of the module once they are all known" Core.svec function open_type_tables(translator)::OpenTypeTables
    local numbering = translator.class_id_numbering[]
    local held = Any[T for T in translator.component.named_types if T isa Type]
    push!(held, Union{})
    local first_held = numbering.max_class_id + 1
    local types = Vector{Any}(nothing, first_held + length(held))
    for (cls, id) in numbering.class_ids
        types[id + 1] = cls
    end
    copyto!(types, first_held + 1, held, 1, length(held))
    local words = cld(length(types), 32)
    local bits = UInt32[]
    local stored = Dict{Vector{UInt32},Int32}()
    # `S` is an argument, never captured: a closure's type names the type it captures, and Julia 1.12 compiles `T isa S` for such an `S`
    # to a test for the one object (julia/src/cgutils.cpp:1933 emit_isa), false where its jl_isa is true: Tuple{<:Int} isa Type{Tuple{Int}}
    local row(answer::Function, @nospecialize(S))::Int32 = begin
        local line = zeros(UInt32, words)
        for (k, T) in enumerate(types)
            T isa Type && answer(T, S) && (line[(k - 1) >> 5 + 1] |= UInt32(1) << ((k - 1) & 31))
        end
        get!(stored, line) do
            append!(bits, line)
            Int32(length(bits) - words)
        end
    end
    local rows = fill(Int32(-1), length(types))
    local open = 0
    for (k, S) in enumerate(types)
        S isa Type && open_type(S, translator.component) || continue
        rows[k] = open
        open += 1
        push!(rows, row(<:, S), row(isa, S), row(>:, S), open_type_tuples(S))
    end
    return OpenTypeTables(Core.svec(held...), rows, bits)
end

# the module's tables of its open types (OpenTypeTables), read by the intrinsifier; natively no module exists, so each
# body raises
@quarantine pin"julia/src/subtype.c:1419 subtype" "the type values of the module that are no class, numbered past its classes" Core.SimpleVector @noinline held_types()::Core.SimpleVector =
    _wasm_only(Core.SimpleVector)

@quarantine pin"julia/src/subtype.c:1419 subtype" "where each open type's answers stand" WasmTarget.WasmArray @noinline open_type_rows()::WasmArray{WasmI32} =
    _wasm_only(WasmArray{WasmI32})

@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia's answers for each open type, a bit per type value" WasmTarget.WasmArray @noinline open_type_bits()::WasmArray{WasmI32} =
    _wasm_only(WasmArray{WasmI32})

# a type value's number in the tables, -1 for a type the program made as it ran, which no table holds
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment; WasmCodegen (src/reflection.jl finish_type_isa!) numbers the module's type objects and finds an object's number as it runs" Core.DataType function type_number(t::Type)::Int32
    jl_typetagis(t, DataType) && return Runtime._InterfaceType_class_id(Runtime.unsafe_cast(DataType, t))
    local held = held_types()
    local n = length(held)
    for i in 1:n
        Runtime.unsafe_cast(Type, held[i]) === t && return Int32(first_open_row() - n + i - 1)
    end
    return Int32(-1)
end

# where the open types' answers start in open_type_rows, past the entry of each number
@quarantine pin"julia/src/subtype.c:1419 subtype" "the number of type values the tables hold" Core.Int32 @noinline first_open_row()::Int32 =
    _wasm_only(Int32)

"""
    open_type_row(t) -> Int32

Where the open type `t`'s answers stand in open_type_rows, or -1 where `t` is not open. A UnionAll the program made as it
ran is in no table: loud, never an answer.
"""
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment; a module holds Julia's answer for each it was compiled with" Core.UnionAll function open_type_row(t::Type)::Int32
    local n = type_number(t)
    if n < Int32(0)
        jl_typetagis(t, UnionAll) && throw_unnumbered_type()
        return Int32(-1)
    end
    local k = Runtime.wasm_array_read(open_type_rows(), Int(n))
    return k < Int32(0) ? k : first_open_row() + k * Int32(4)
end

@quarantine pin"julia/src/subtype.c:1419 subtype" "a type made as the program runs is in no table of the module" Core.ErrorException @noinline throw_unnumbered_type()::Union{} =
    Runtime.Error__throw_with_current_stack_trace(ErrorException("WasmTarget: a type test of a UnionAll the program made as it ran, which only Julia's subtype can decide"))

# the answer of the row at `row` for the type value of number `n`: `question` 0 whether it is below the row's type, 1
# whether it is an instance of it, 2 whether it is above it
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment; WasmCodegen (src/reflection.jl finish_type_isa!) reads whether a type object is of a type from that type's row of the table" Base.Int function open_type_answer(row::Int32, question::Int32, n::Int32)::Bool
    n < Int32(0) && throw_unnumbered_type()
    local word = Runtime.wasm_array_read(open_type_rows(), Int(row + question)) + (n >> 5)
    return (Runtime.wasm_array_read(open_type_bits(), Int(word)) >> (n & Int32(31))) & Int32(1) == Int32(1)
end

"""
    open_subtype(s, t) -> Int32

Julia's `s <: t` where either is open (open_type), 1 or 0, from the module's tables; -1 where neither is, or where one is a
Union the tables do not number, which its members decide.
"""
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia decides a UnionAll by its environment; a module holds Julia's answer for each it was compiled with" Core.Int32 function open_subtype(s::Type, t::Type)::Int32
    local above = open_type_row(t)
    local below = open_type_row(s)
    if above >= Int32(0)
        local n = type_number(s)
        n < Int32(0) && return Int32(-1)
        return open_type_answer(above, Int32(0), n) ? Int32(1) : Int32(0)
    elseif below >= Int32(0)
        local n = type_number(t)
        n < Int32(0) && return Int32(-1)
        return open_type_answer(below, Int32(2), n) ? Int32(1) : Int32(0)
    end
    return Int32(-1)
end

"""
    open_isa(o, t, row) -> Bool

Whether `o` is of the open type `t`, whose answers stand at `row`: a type value by the instances' bits, any other value
by its class's, a tuple as open_type_tuples says.
"""
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "Julia tests a value by its type; a module holds Julia's answer for each class it was compiled with" Core.typeof function open_isa(@nospecialize(o::Any), t::Type, row::Int32)::Bool
    jl_typetagis(o, Type) && return open_type_answer(row, Int32(1), type_number(Runtime.unsafe_cast(Type, o)))
    local id = Runtime.ClassID_get_id(o)
    Runtime._is_record_class_id(id) || return open_type_answer(row, Int32(0), id)
    local how = Runtime.wasm_array_read(open_type_rows(), Int(row + Int32(3)))
    how == Int32(0) && return false
    how == Int32(1) && return true
    how == Int32(2) && return open_type_answer(row, Int32(0), Runtime._InterfaceType_class_id(typeof(o)))
    how == Int32(4) && return one_element_type_isa(Runtime.unsafe_cast(Tuple, o), t)
    return vararg_tuple_isa(Runtime.unsafe_cast(Tuple, o), Runtime.unsafe_cast(DataType, t).parameters)
end

# whether the tuple `o` is of the tuple type of the parameters `ps`, whose last is a Vararg: each field by its type
# (jl_subtype_typeof), those from the last place on by the Vararg's element type
@quarantine pin"julia/src/subtype.c:1348 subtype_tuple" "Julia tests a tuple's fields by their types, those past the last parameter by the Vararg's element type" Core.TypeofVararg function vararg_tuple_isa(@nospecialize(o::Tuple), ps::Core.SimpleVector)::Bool
    local last = length(ps)
    local va = Runtime.unsafe_cast(Core.TypeofVararg, ps[last])
    local rest = isdefined(va, :T) ? Runtime.unsafe_cast(Type, va.T) : Any
    local n = nfields(o)
    n >= last - 1 || return false
    for i in 1:n
        jl_subtype_typeof(getfield(o, i, false), i < last ? Runtime.unsafe_cast(Type, ps[i]) : rest) || return false
    end
    return true
end

# whether the tuple `o` is of `t`, a tuple type of one element type at every place (one_element_type): each field of it, and where a
# variable is that type, all of one
@quarantine pin"julia/src/subtype.c:1348 subtype_tuple" "Julia tests a tuple's fields together where one variable is the type of each" Core.TypeofVararg function one_element_type_isa(@nospecialize(o::Tuple), t::Type)::Bool
    local body = t
    while jl_typetagis(body, UnionAll)
        body = Runtime.unsafe_cast(Type, Runtime.unsafe_cast(UnionAll, body).body)
    end
    local ps = Runtime.unsafe_cast(DataType, body).parameters
    local n = nfields(o)
    local element = ps[1]
    if jl_typetagis(element, Core.TypeofVararg)
        local va = Runtime.unsafe_cast(Core.TypeofVararg, element)
        element = isdefined(va, :T) ? va.T : Any
    elseif n != length(ps)
        return false
    end
    local one = jl_typetagis(element, TypeVar)
    local bound = one ? Runtime.unsafe_cast(Type, Runtime.unsafe_cast(TypeVar, element).ub) : Runtime.unsafe_cast(Type, element)
    for i in 1:n
        jl_subtype_typeof(getfield(o, i, false), bound) || return false
        !one || i == 1 || same_typeof(getfield(o, i - 1, false), getfield(o, i, false)) || return false
    end
    return true
end

# whether two values are of one type: their class, and for tuples, which an open slot holds as records, their fields'
@quarantine pin"julia/src/julia.h:117 jl_typeof" "two values are of one type where their tags are one; a tuple held in an open slot has its fields' types" Core.Tuple function same_typeof(@nospecialize(a::Any), @nospecialize(b::Any))::Bool
    a isa Tuple && b isa Tuple && return same_field_types(Runtime.unsafe_cast(Tuple, a), Runtime.unsafe_cast(Tuple, b))
    # nothing is the null reference, of no class to read
    a === nothing && return b === nothing
    b === nothing && return false
    return Runtime.ClassID_get_id(a) == Runtime.ClassID_get_id(b)
end
@quarantine pin"julia/src/julia.h:117 jl_typeof" "two tuples are of one type where their fields are" Core.nfields @noinline function same_field_types(@nospecialize(a::Tuple), @nospecialize(b::Tuple))::Bool
    local n = nfields(a)
    n == nfields(b) || return false
    for i in 1:n
        same_typeof(getfield(a, i, false), getfield(b, i, false)) || return false
    end
    return true
end

"""
    emit_phi_incoming!(self, value, phi_type, reg, at)

One incoming value of a phi written into its register, Julia's emit_function's phi edges
(julia/src/codegen.cpp:9504-9511), visit_block's COPY and an Upsilon's store into its PhiC (src/code_generator.jl;
emit_upsilonnode's emit_varinfo_assign with allow_mismatch, where a mismatch does not trap): a value whose run-time
type may not be the phi's ("must be careful to emit undef here (rather than a bitcast or load of val) if the runtime
type of val isn't phiType") is stored only where emit_isa_and_defined holds (emit_guarded_test), the phi undef on
this edge otherwise: no value of it is observed there, since inference may type the phi below the value on an edge
where the phi is never read (`φ (#15 => %25)::Int64`, %25::Union{Nothing,Int64}). A type of none of the phi's values
stores nothing, as an Upsilon with no value does (codegen.cpp:6060); one that may be either is held in a local and
stored under Julia's isa test (types.dart emitIsTest), converted by the phi's own type (emit_unbox(ctx,
VN->getType(), val, phiType): convertType's boxed_class the phi's class, so a register of a wasm value type unboxes
it), the register keeping what it held where the test fails, never a checked cast or unbox that traps; a subtype's
is translated to the register's type and stored.
"""
@quarantine pin"julia/src/cgutils.cpp:2018 emit_isa_and_defined" "Julia's emit_function, its phi edges (julia/src/codegen.cpp:9490-9511), stores an incoming value whose run-time type may not be the phi's only where emit_isa_and_defined holds, the phi undef on that edge otherwise; WasmTarget's register keeps what it held there" Base.typeintersect function emit_phi_incoming!(self, value::NirValue, phi_type, reg, at::String)::Nothing
    local b = self.b[]
    local vt = nir_value_type(self.body, value)
    if vt === Union{} || vt <: phi_type
        Dart2Wasm.translate_expression(self, value, reg.type)
        WasmBuilder.local_set(b, reg)
    elseif typeintersect(vt, phi_type) !== Union{}
        local held = Dart2Wasm.add_local(self, Nothing <: vt ? self.translator.top_type[] : self.translator.top_type_non_nullable[])
        Dart2Wasm.translate_expression(self, value, held.type)
        WasmBuilder.local_tee(b, held)
        Dart2Wasm.emit_is_test(self.translator.types[], self, phi_type, vt; location = at)
        WasmBuilder.if_(b)
        WasmBuilder.local_get(b, held)
        Dart2Wasm.convert_type(self.translator, b, held.type, reg.type; boxed_class = phi_type isa DataType ? phi_type : nothing)
        WasmBuilder.local_set(b, reg)
        WasmBuilder.var"end"(b)
    end
    return nothing
end

"""
    run_time_type_value!(code_gen, value, fname)

Pushes a type only run time knows for the runtime's type test: the value checked a type as Julia's isa and typeassert check it
(jl_typechk_type, JL_TYPECHK naming `fname`). The type's own value where dart's makeType builds a type
from the type parameters in scope (types.dart:349).
"""
@quarantine pin"julia/src/builtins.c:581 jl_f_isa" "julia/src/builtins.c:581 jl_f_isa checks its type argument (JL_TYPECHK); dart's makeType builds a type from its parameters in scope (pkg/dart2wasm/lib/types.dart:349 Types.makeType)" Base.string function run_time_type_value!(code_gen, value::NirValue, fname::Symbol)::Nothing
    local t = code_gen.translator
    local at = "$(julia_text(code_gen.enclosing_member))"
    Dart2Wasm.instantiate_constant(code_gen, NirConst(Core.Const(fname)), Dart2Wasm.translate_type(t, Symbol))
    Dart2Wasm.translate_expression(code_gen, value, t.top_type[])
    Dart2Wasm.call(code_gen, nir_runtime_member(t.component, jl_typechk_type, at))
    return nothing
end

"""
    nir_runtime_member(world, f) -> Core.MethodInstance

The MethodInstance of the runtime's function `f` in the closed world `world`: an entry point's
(RUNTIME_ROOTS keeps each) or a callee one reaches, its one specialization there, the method
dart2wasm's KernelNodes names by `index.getProcedure`. None, or more than one, is WasmTarget's own
defect.
"""
@quarantine pin"pkg/kernel/lib/library_index.dart:132 LibraryIndex.getProcedure" "the runtime's method is found among the closed world's CodeInstances, by its Method" Core.MethodInstance function nir_runtime_member(world::NirWorld, f::Function, at::String)::Core.MethodInstance
    local ms = methods(f)
    local hits = Core.MethodInstance[b.ci.def for b in world if b.ci.def.def in ms]
    length(hits) == 1 || reject!(Internal("src/julia/runtime/rtutils.jl nir_runtime_member: $f has $(length(hits)) specializations in the closed world, not one"), at)
    return only(hits)
end

# the exception tag's export name (src/tags.jl _define_dart_exception_tag): a host matches a Julia
# exception by the tag the main module exports under it. `$` keeps it apart from every export a
# program names, a Julia identifier holding none
@quarantine pin"llvm/lib/Target/WebAssembly/WebAssemblyAsmPrinter.cpp:225 WebAssemblyAsmPrinter::getOrCreateWasmSymbol" "dart exports no tag for its host; a Julia program's host matches its exceptions by the exported tag" Core.String const EXCEPTION_TAG_EXPORT::Core.String = "\$exceptionTag"

# the module of the JS string builtins (`builtins: ['js-string']`, the JS String Builtins proposal's
# `wasm:js-string`), which the engine supplies or the JS runtime's polyfill stands in for
# (src/js/runtime_generator.jl's JS_POLYFILL_IMPORT): one name for both
@quarantine pin"pkg/dart2wasm/lib/js/runtime_blob.dart:126 jsStringPolyfill" "dart's runtime imports its JS string polyfill (pkg/dart2wasm/lib/js/runtime_blob.dart:126 jsStringPolyfill) under the JS string builtins' module name (runtime_generator.dart:150); WasmTarget's host imports read the same name" Core.String const JS_STRING_BUILTINS_MODULE::Core.String = "wasm:js-string"

# the standalone embedder's module, which every import of dart's standalone embedder library names
# (`@pragma("wasm:import", "dart.<name>")`), its functions the embedder's own
@quarantine pin"sdk/lib/_internal/wasm/standalone/embedder.dart:238 stackTraceGetCurrent" "dart's standalone embedder library names its imports' module (sdk/lib/_internal/wasm/standalone/embedder.dart:238 stackTraceGetCurrent); WasmTarget's host imports read the same name" Core.String const STANDALONE_EMBEDDER_MODULE::Core.String = "dart"

# the module of what Julia's own runtime takes from its host, which dart's embedder library has no twin of: a byte
# written to standard output or standard error (`write_byte(fd: i32, byte: i32)`, libuv's jl_uv_putb), the monotonic
# clock (`hrtime() -> i64`, nanoseconds) and the time of day (`clock_now() -> f64`, seconds since the Unix epoch). The
# names and signatures are JuliaWASM/WasmCodegen.jl's `:js` host interface (its src/host.jl HOST_PRIMITIVES and
# js/julia.mjs at 11757379, MIT; LEDGER D59 admits it), so one host file serves modules of both compilers. One is WasmTarget's
# own: eight random bytes (`random_word() -> i64`), which seed the generators and are what a RandomDevice reads. A module
# imports each only where its program reaches it, so a host that supplies none fails at instantiation, naming it
@quarantine pin"julia/src/jl_uv.c:760 jl_uv_putb" "Julia's runtime writes its standard streams through libuv and reads its clocks from the OS; a wasm module takes each from its host" Core.String const JULIA_HOST_MODULE::Core.String = "julia"

# the module of the host's stack switches (src/julia/runtime/task.jl), WasmCodegen.jl's js/julia_task.mjs
@quarantine pin"julia/src/task.c:665 jl_switch" "Julia's runtime switches C stacks itself; a wasm module's stacks are its host's to switch" Core.String const JULIA_TASK_MODULE::Core.String = "julia_task"
@quarantine pin"julia/src/jl_uv.c:384 jl_process_events" "libuv waits in the kernel for its next event; a wasm module waits in its host" Core.String const JULIA_EVENT_MODULE::Core.String = "julia_event"

# the library a port's foreign call names for dart's inline JS (`JS<T>(code, ...)` of dart:_js_helper):
# the runtime's internal interop module, whose name the interop namer gives at the import
# (interop_module_name, "dart2wasm" or "_" when minified), its symbol the JS code itself
# (nir_js_sites), as Julia's own llvmcall carries its IR text as an argument of the call
# (julia/src/ccall.cpp:721 emit_llvmcall). Only the runtime's ports may name it, as only dart's internal
# libraries may import dart:_js_helper (nir_foreign_import)
@quarantine pin"pkg/dart2wasm/lib/namer.dart:108 _InteropHelperMemberNamer.interopModuleName" "dart's inline JS is an import of the internal interop module (pkg/dart2wasm/lib/namer.dart:108 _InteropHelperMemberNamer.interopModuleName); a Julia port names it in its foreign call" Core.String const JS_INTEROP_LIBRARY::Core.String = "dart2wasm"

# dart:core's StackTrace (sdk/lib/core/stacktrace.dart:14, `abstract interface class StackTrace`), the
# type of the stack trace every throw carries beside its exception: dart:core is no runtime file of the
# pin table, so its declaration is quarantined here and imported into the module Runtime (its block in
# src/julia/packages.jl), where the runtime's ports name it, and each target's patch library implements
# it: the standalone runtime's _EmbedderStackTrace (src/runtime/standalone/stack_trace_patch.jl) and the
# JS runtime's JavaScriptStack (src/runtime/js_common/js_helper.jl). Translator.stackTraceInfo is its class.
@quarantine pin"sdk/lib/core/stacktrace.dart:14 StackTrace" "dart:core declares StackTrace an abstract interface class (sdk/lib/core/stacktrace.dart:14 StackTrace), which each target's patch library implements; Julia differs: Julia's exceptions carry no stack trace object and a type has one supertype, so an abstract type stands for dart's interface and each target's implementation is its subtype" Core.DataType abstract type StackTrace end
# its hierarchy closed: the two targets' patch classes are its subtypes, and no other type is, as dart's
# runtime implements StackTrace in its patch libraries alone (check_closed_hierarchy)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "StackTrace's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:StackTrace})::Int =
    check_closed_hierarchy(StackTrace, (Runtime._EmbedderStackTrace, Runtime.JavaScriptStack), @__MODULE__)

"""
The current stack trace, as dart:core declares it (sdk/lib/core/stacktrace.dart:42, `external static
StackTrace get current`): an external getter whose body the target's patch library supplies, the
standalone patch's (`StackTrace_current`, src/runtime/standalone/stack_trace_patch.jl) or the JS patch's
(`current`, src/runtime/js_common/stack_trace_patch.jl). dart's front end binds a call of it to the patch
of the one library set it compiles a program with (pkg/dart2wasm/lib/target.dart:156
WasmTarget.extraRequiredLibraries); WasmTarget loads both patches into the module Runtime, so the call
is the code generator's to bind: its row of the functions lowered at their call (src/julia/lowered.jl)
calls KernelNodes.stackTraceCurrent's method, the target's patch. Never inlined, so its call stays a call
the code generator finds; natively it raises, a compiled module's alone.
"""
@quarantine pin"sdk/lib/core/stacktrace.dart:42 StackTrace.current" "dart:core declares StackTrace.current external (sdk/lib/core/stacktrace.dart:42 StackTrace.current) and each target's patch library supplies its body, the front end binding a call to the one patch it compiles; Julia differs: both patches are methods of one module, so the call of the declaration is a call the code generator binds to the target's patch" WasmTarget._wasm_only @noinline StackTrace_get_current()::StackTrace =
    _wasm_only(StackTrace)

"""
    nir_statement_frame(body, k) -> Tuple{Method,Int}

Where statement `k` of `body` was written: the innermost of the frames Julia builds for it from its
debug info (src/julia/nir.jl nir_statement_frames, the one reader of where a statement was written),
the inlined callee's where Julia inlined it, else the body's own method's: its method and line, that in the macro
whose expansion wrote it where one did.
"""
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "Julia records where each statement was written, its frames innermost first (julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes)" Core.Method function nir_statement_frame(body::NirBody, k::Int)::Tuple{Method,Int}
    local frames = nir_statement_frames(body.ci, k, Core.Compiler.TrimVerifier.ParentMap())
    local own = body.ci.def.def::Method
    # Julia's frames for a statement are never empty: verify_create_stackframes pushes a frame for every scope
    # append_scopes! reads, at least the body's own (julia/Compiler/src/ssair/show.jl:382 append_scopes!)
    isempty(frames) && reject!(Internal("src/julia/runtime/rtutils.jl nir_statement_frame: Julia built no frame for statement %$k of $(own.name)"), "nir_statement_frame")
    # (a frame of a macro's expansion names no method: the one it is in is the next frame's that does)
    for f in frames
        local linfo = f.linfo isa Core.CodeInstance ? f.linfo.def : f.linfo
        local m = linfo isa Core.MethodInstance ? linfo.def : linfo
        m isa Method && return (m, Int(first(frames).line))
    end
    return (own, Int(first(frames).line))
end

"""
    nir_js_site(method, line) -> String

An inline JS site's key, where it was written: its method, by its module, name and signature (two
methods of one name are two), and its line, `"<module>.<name><signature>:<line>"`. Julia's debug info
records no column, so two sites on one line are one key (nir_js_sites refuses two codes at one).
"""
@quarantine pin"pkg/dart2wasm/lib/js/inline_expander.dart:21 InlineExpander.expand" "dart makes one inline JS procedure per written site (pkg/dart2wasm/lib/js/inline_expander.dart:21 InlineExpander.expand); Julia records a statement's method and line in its debug info, no column" Core.Method nir_js_site(m::Method, line::Int)::String =
    "$(m.module).$(m.name)$(Base.unwrap_unionall(m.sig).parameters[2:end]):$line"

"""
    nir_js_sites(world, mi) -> Vector{Tuple{String,String,String}}

The inline JS sites `mi`'s body hands its host (dart's JsCodeData, the `wasm:js-code` pragma
JsInteropMemberData.fromMember reads from the procedure dart's inline expander makes of each JS<T>
site, js/util.dart:33, one `_JS_Inline_<n>` per site, inline_expander.dart:64): each foreign call to the internal interop
module (JS_INTEROP_LIBRARY), in statement order, as `(site, name, code)`. A site is where it was
written, the innermost frame of its debug info (nir_statement_frame), its method and line
(nir_js_site), so a site Julia inlined into several callers is one site, as dart's is one procedure;
`name` is its method's, the base of its import's name; `code` its symbol. Two codes at one site, two
sites written on one line, refuse, located.
"""
@quarantine pin"pkg/dart2wasm/lib/js/inline_expander.dart:21 InlineExpander.expand" "dart makes one inline JS procedure per written site (pkg/dart2wasm/lib/js/inline_expander.dart:21 InlineExpander.expand); Julia records a site's method and line in its debug info" Core.String function nir_js_sites(world::NirWorld, mi::Core.MethodInstance)::Vector{Tuple{String,String,String}}
    local body = nir_body_of(world, mi)
    local out = Tuple{String,String,String}[]
    for (k, st) in enumerate(body.stmts)
        st isa NirForeignCall && st.args[1] isa NirConst || continue
        local name = st.args[1].c.val
        name isa Tuple{Union{Symbol,String},Union{Symbol,String}} && String(name[2]) == JS_INTEROP_LIBRARY || continue
        local (m, line) = nir_statement_frame(body, k)
        local site = nir_js_site(m, line)
        local code = String(name[1])
        local seen = findfirst(x -> x[1] == site, out)
        if seen === nothing
            push!(out, (site, String(m.name), code))
        elseif out[seen][3] != code
            # two sites on one line, whose debug info tells them apart by no column: one name would run
            # the first's JS for both
            reject!(Internal("src/julia/runtime/rtutils.jl nir_js_sites: two inline JS sites at $site, $(repr(out[seen][3])) and $(repr(code)): a runtime port writes each on its own line"), "nir_js_sites")
        end
    end
    return out
end

"""
    host_modules() -> Vector{String}

The modules a WasmTarget host supplies to a module's imports: the property names of the JS runtime's
`baseImports` object (src/js/runtime_blob.jl, dart's runtime_blob.dart:84), read by dart's mini JS
parser (src/julia/js_parser.jl, pkg/js_ast's MiniJsParser) from the template instantiated as the
runtime generator instantiates it for a program with no interop methods and no string constants (every
variable empty but the internal imports' module name, a hole `#`, the runtime's own, never a program's
host library), the JS string builtins' module, which the engine or the runtime's polyfill supplies
(the generator's JS_POLYFILL_IMPORT, JS_STRING_BUILTINS_MODULE), and the standalone embedder's module
(STANDALONE_EMBEDDER_MODULE), which a module compiled without JavaScript imports from, and Julia's own
runtime's (JULIA_HOST_MODULE). Read once (HOST_MODULES).
"""
@quarantine pin"pkg/dart2wasm/lib/js/runtime_blob.dart:5 jsRuntimeBlobTemplate" "Julia's foreign call names a library; the host's libraries are the import object dart's runtime blob declares (its baseImports in pkg/dart2wasm/lib/js/runtime_blob.dart:5 jsRuntimeBlobTemplate), read by dart's own JS parser from the template's one statement declaring it, found by that declaration's text: the template is a module with a class, no program the mini parser takes whole, so the statement is not read as its parseVariableDeclarationList reads one (pkg/js_ast/lib/src/builder.dart:1142 MiniJsParser.parseVariableDeclarationList)" Base.findfirst function host_modules()::Vector{String}
    local template = Dart2Wasm.js_runtime_blob_template[]
    local vars = Dict{String,String}(p.variable => (p.variable == "INTERNAL_IMPORTS_MODULE_NAME" ? "#$(p.variable)" : "")
                                     for p in template._parts if p isa Dart2Wasm._TemplateVariablePart)
    local text = Dart2Wasm.instantiate(template, vars)
    local declaration = "const baseImports = "
    local at = findfirst(declaration, text)
    at === nothing && reject!(Internal("src/julia/runtime/rtutils.jl host_modules: the JS runtime's template declares no baseImports object"), "host_modules")
    local parser = MiniJsParser(text[last(at)+1:end])
    js_expect_category!(parser, :lbrace)
    local out = String[name for name in js_parse_object_initializer!(parser) if name !== nothing]
    push!(out, JS_STRING_BUILTINS_MODULE, STANDALONE_EMBEDDER_MODULE, JULIA_HOST_MODULE, JULIA_TASK_MODULE, JULIA_EVENT_MODULE)
    return out
end

# the host's modules, read once from the template (host_modules), as dart's runtime generator holds
# its template once
@quarantine pin"pkg/dart2wasm/lib/js/runtime_blob.dart:5 jsRuntimeBlobTemplate" "the host's modules are read once, the template being fixed (pkg/dart2wasm/lib/js/runtime_blob.dart:5 jsRuntimeBlobTemplate)" Core.String const HOST_MODULES = Late{Vector{String}}(late"dart2wasm/lib/js/runtime_blob.dart:5 jsRuntimeBlobTemplate", host_modules)

"""
    NirForeignImport

The callee of a foreign call to a library the host supplies, as Julia's ccall lowering reads it at
the call site (julia/src/ccall.cpp:1419 emit_ccall): its library and symbol (interpret_symbol_arg),
the Julia type each argument crosses as (`params`) and the declared return type (`rt`). A wasm
import: dart2wasm's ffi transformer makes a `@Native<sig>(symbol:, asset:)` declaration a synthesized
procedure `@pragma("wasm:import", "<asset>.<symbol>")` typed by its native signature
(pkg/dart2wasm/lib/ffi_native_transformer.dart:159 visitProcedure), which getFunction imports; this is
that procedure for one call site, typed, as dart types it, by the declared signature. An argument
declared `Any` crosses by one rule keyed by its operand's class (nir_foreign_param_type): the top
reference type, as julia_to_native passes every boxed argument as one jl_value_t*
(julia/src/ccall.cpp:528 julia_to_native), but for a class of dart:_wasm's, which crosses as that
wasm type, nullable, as dart declares such a parameter (`WasmArray<WasmI16>? array`,
sdk/lib/_internal/wasm/js_common/js_string.dart:858 jsStringFromCharCodeArray).

precedent(julia: src/ccall.cpp:1980 function_sig_t::emit_a_ccall, which declares the callee in
the module by its symbol and the call site's signature, getOrInsertFunction). Julia's differs: a
foreign call is a statement, not a declaration, so each call site names its import.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's ccall lowering reads a foreign call's callee at its call site (julia/src/ccall.cpp:1419 emit_ccall); dart2wasm's ffi transformer makes the callee a wasm:import procedure (pkg/dart2wasm/lib/ffi_native_transformer.dart:160 WasmFfiNativeTransformer.visitProcedure)" Core.Type struct NirForeignImport
    lib::String
    name::String
    params::Vector{Type}
    rt::Type
    # an inline JS site's place and its method's name (nir_js_sites), "" for a host call
    site::String
    site_name::String
end

# what a function type is made for (_makeFunctionType, _getInputTypes, typeOfReturnValue): dart's
# Reference, a member or a field's accessor, and the import procedure dart2wasm's ffi transformer
# synthesizes for a foreign declaration (NirForeignImport), a closed sum matched @exhaustive
@quarantine pin"pkg/dart2wasm/lib/functions.dart:890 _makeFunctionType" "dart types a function for a member's Reference (pkg/dart2wasm/lib/functions.dart:890 _makeFunctionType), the ffi transformer's import procedure among them; a closed sum is a Union in Julia" Core.Union @closed const FunctionTarget = Union{MethodInstance, FieldReference, NirForeignImport}

"""
    nir_foreign_operands(node) -> Vector{NirValue}

The arguments a foreign call passes, one per declared argument type, Julia's `args[6:5+nccallargs]`
(julia/src/ccall.cpp:1419 emit_ccall); the GC roots after them are no argument.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's foreigncall lists its arguments after its five header operands (julia/src/ccall.cpp:1419 emit_ccall)" Core.SimpleVector function nir_foreign_operands(node::NirForeignCall)::Vector{NirValue}
    local at = node.args[3]
    local types = at isa NirConst ? at.c.val : nothing
    types isa Core.SimpleVector ||
        reject!(Internal("src/julia/runtime/rtutils.jl nir_foreign_operands: a foreign call whose argument types are no constant svec"), "nir_foreign_operands")
    return node.args[6:5 + length(types)]
end

"""
    nir_foreign_import(body, node, extra_host_modules = String[]) -> Union{NirForeignImport,Nothing}

The host import a foreign call of `body` calls (NirForeignImport), read as Julia's ccall lowering
reads it (julia/src/ccall.cpp:1419 emit_ccall): its name a literal `(symbol, library)`
(interpret_symbol_arg) whose library is a host module (`host_modules`) or one declared by the caller
(`extra_host_modules`, from `ClosedWorld.host_modules`), its calling convention C
(convert_cconv), its argument count fixed. A call to any other library is no import, nothing, and the
code generator rejects it, located; a host call by another convention or with C varargs, which a
wasm import cannot take, rejects here, located.
"""
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "Julia's ccall lowering reads the callee's name, convention and signature from the foreigncall (julia/src/ccall.cpp:571 interpret_symbol_arg)" Core.SimpleVector function nir_foreign_import(body::NirBody, node::NirForeignCall, extra_host_modules::Vector{String} = String[])::Union{NirForeignImport,Nothing}
    local at = "src/julia/runtime/rtutils.jl nir_foreign_import"
    local sym = node.args[1]
    sym isa NirConst && sym.c.val isa Tuple{Union{Symbol,String},Union{Symbol,String}} || return nothing
    local item, lib = String(sym.c.val[1]), String(sym.c.val[2])
    lib in HOST_MODULES[] || lib in extra_host_modules || lib == JS_INTEROP_LIBRARY || lib == WASM_LIBRARY || return nothing
    # inline JS is the runtime's own (dart:_js_helper, an internal library no program imports): a call to
    # the interop module written outside Runtime's ports is the program's error, located
    local site, site_name = "", ""
    if lib == JS_INTEROP_LIBRARY
        local k = findfirst(st -> st === node, body.stmts)
        local frame = k === nothing ? nothing : nir_statement_frame(body, k)
        frame !== nothing && frame[1].module === Runtime ||
            reject!(ProgramError("src/julia/runtime/rtutils.jl nir_foreign_import: the foreign call $(repr(item)) of the runtime's internal interop module $lib, written outside WasmTarget's runtime, as no program may import dart's internal dart:_js_helper"), at)
        # the site is where it was written (nir_js_sites), one name per written site
        site, site_name = nir_js_site(frame...), String(frame[1].name)
    end
    local rt, argtypes, nreq, cc = node.args[2], node.args[3], node.args[4], node.args[5]
    rt isa NirConst && rt.c.val isa Type && argtypes isa NirConst && argtypes.c.val isa Core.SimpleVector ||
        reject!(Internal("$at: the foreign call $lib.$item, whose return and argument types are no constants"), at)
    # convert_cconv: `ccall` is C's convention, the one a wasm import has
    local conv = cc isa NirConst ? (cc.c.val isa Tuple ? cc.c.val[1] : cc.c.val) : nothing
    conv === :ccall || conv === :cdecl ||
        reject!(Unquarantined("$at: the foreign call $lib.$item by the convention $(repr(conv)), where a wasm import takes C's"), at)
    # nreqargs > 0 is a C varargs function, which no wasm import's fixed arity takes
    nreq isa NirConst && nreq.c.val == 0 ||
        reject!(Unquarantined("$at: the foreign call $lib.$item of a C varargs function, which no wasm import's fixed arity takes"), at)
    all(t -> t isa Type, argtypes.c.val) ||
        reject!(Internal("$at: the foreign call $lib.$item, an argument type of which is no type: $(argtypes.c.val)"), at)
    local operands = nir_foreign_operands(node)
    local params = Type[t === Any ? nir_foreign_param_type(nir_value_type(body, operands[i])) : t for (i, t) in enumerate(argtypes.c.val)]
    return NirForeignImport(lib, item, params, rt.c.val, site, site_name)
end

"""
    nir_libjulia_func(node) -> Union{Symbol,Nothing}

The libjulia function a foreign call names, as Julia's ccall lowering reads it: a name with no
library is looked up in Julia's own runtime (julia/src/ccall.cpp:623 interpret_symbol_arg, "just
symbol, default to JuliaDLHandle"), and emit_ccall's special functions are keyed by that name
(ccall.cpp:1464 _is_libjulia_func). Narrower than Julia's: a `(name, library)` tuple naming one of
Julia's own libraries (libjulia, libjulia-internal, the executable) is libjulia's too in
_is_libjulia_func, and is read here as no libjulia function, nothing, so it reaches
nir_foreign_import and rejects, located.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's ccall lowering reads a name with no library as libjulia's own function and keys its special functions by that name (julia/src/ccall.cpp:1419 emit_ccall)" Core.Symbol function nir_libjulia_func(node::NirForeignCall)::Union{Symbol,Nothing}
    local sym = node.args[1]
    sym isa NirConst || return nothing
    local v = sym.c.val
    v isa Tuple{Union{Symbol,String}} && (v = v[1])
    return v isa Union{Symbol,String} ? Symbol(v) : nothing
end

"""
    nir_runtime_port_key(node) -> Union{Symbol,Tuple{Symbol,String},Nothing}

The key of the one table of runtime ports (src/julia/subset.jl runtime_port_rows) a foreign call names: the libjulia
function it calls (nir_libjulia_func), or the `(name, library)` of a library Julia's process links as Base writes it
(julia/src/ccall.cpp:571 interpret_symbol_arg); nothing for a name of neither.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's ccall lowering reads a name with no library as libjulia's own function and a `(name, library)` as that library's (julia/src/ccall.cpp:571 interpret_symbol_arg), and keys its special functions by the name (julia/src/ccall.cpp:1419 emit_ccall)" Core.Symbol function nir_runtime_port_key(node::NirForeignCall)::Union{Symbol,Tuple{Symbol,String},Nothing}
    local libjulia = nir_libjulia_func(node)
    libjulia === nothing || return libjulia
    local name = node.args[1]
    return name isa NirConst ? library_function(name.c.val) : nothing
end

@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "pre-codegen scan of all NirForeignCall statements in a NirWorld, rejecting every unported C/JLL foreign call at once with exact file:line provenance before Translator starts" WasmTarget.NirWorld function verify_nir_foreign_calls(world::NirWorld, standalone::Bool, standalone_module::String)::Nothing
    local missing_calls = String[]
    local seen_keys = Set{String}()
    local first_loc = ""
    local entry_mis = Base.IdSet{Core.MethodInstance}(first(e) for e in world.entries)
    for body in world
        local mi = body.ci.def
        # Base.rethrow() / Base.rethrow(e) is lowered at its call site by visit_rethrow (src/code_generator.jl:978)
        # so its own body (ccall(:jl_rethrow)) is never translated unless rethrow itself is an entry.
        if mi isa Core.MethodInstance && !(mi in entry_mis) &&
                (mi.specTypes <: Tuple{typeof(rethrow)} || mi.specTypes <: Tuple{typeof(rethrow),Any})
            continue
        end
        for (idx, st) in enumerate(body.stmts)
            st isa NirForeignCall || continue
            local key = nir_runtime_port_key(st)
            local entry = key === nothing ? nothing : libjulia_func(key)
            (entry !== nothing && entry[1] !== nothing) && continue
            local target = nir_foreign_import(body, st, world.host_modules)
            if target === nothing
                local fc = format_foreign_call(st)
                if !(fc in seen_keys)
                    push!(seen_keys, fc)
                    local loc = locate_rejection(body.ci.def, body, idx, st, nothing; component = world)
                    isempty(first_loc) && (first_loc = loc)
                    push!(missing_calls, "  - $(fc) at $(loc)")
                end
            end
        end
    end
    if !isempty(missing_calls)
        if length(missing_calls) == 1
            local fc = first(seen_keys)
            if startswith(fc, "standalone:")
                local sym = fc[12:end]
                reject!(Unquarantined("src/julia/runtime/rtutils.jl: the standalone embedder's $(sym) outside standalone mode"), first_loc)
            else
                reject!(Unquarantined("src/julia/runtime/rtutils.jl nir_foreign_import: a foreign call of $(fc), whose library no host supplies"), first_loc)
            end
        else
            reject!(Unquarantined("src/julia/runtime/rtutils.jl nir_foreign_import: $(length(missing_calls)) unported foreign calls whose library no host supplies:
$(join(missing_calls, "
"))"), first_loc)
        end
    end
    return nothing
end

"""
    nir_foreign_param_type(T) -> Type

The type a foreign call's argument declared `Any` crosses as, given its operand's inferred type `T`,
one rule keyed by class, so every call site of a foreign function passing one class shares one
import type: a class of dart:_wasm's (a WasmArray, WasmExternRef), the operand `nothing` aside,
crosses as that wasm type, nullable, as dart declares such a parameter; any other is Julia's top type,
`Any`, the one jl_value_t* julia_to_native passes for a boxed argument.
"""
@quarantine pin"julia/src/ccall.cpp:528 julia_to_native" "Julia passes an Any argument as one boxed reference (julia/src/ccall.cpp:528 julia_to_native); dart declares a wasm-typed parameter as its nullable wasm type (sdk/lib/_internal/wasm/js_common/js_string.dart:858 jsStringFromCharCodeArray)" Core.Union function nir_foreign_param_type(@nospecialize(T::Type))::Type
    local cls = T isa Union ? Base.nonnothingtype(T) : T
    cls isa DataType && (cls <: WasmArray || cls === WasmExternRef) && return Union{Nothing, cls}
    return Any
end
