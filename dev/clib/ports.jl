# Write src/julia/runtime/libgmp_libmpfr.jl: the ports of the libgmp and libmpfr functions Base calls whose operands are numbers alone,
# read from Base's own methods, each foreign call with the C signature Base declares it by, and of those SpecialFunctions.jl calls.
#   julia --startup-file=no dev/clib/ports.jl [file to write instead]
# A function that needs more (a text, a pointer to write through, a result bounded first) or takes one pass over its limbs is
# written by hand in src/julia/runtime/gmp.jl and mpfr.jl; a call that neither file ports is an error here.
using Printf, Random

const RUNTIME = joinpath(@__DIR__, "..", "..", "src", "julia", "runtime")
const HAND = Set(Symbol(m[1]) for f in ("gmp.jl", "mpfr.jl") for m in eachmatch(r"@noinline (?:function )?(__gmp\w+|mpfr_\w+)\(", read(joinpath(RUNTIME, f), String)) if !(m[1] in ("mpfr_operand", "mpfr_take")))
# GMP.__init__'s two calls, which a module's initialization does not make (src/julia/construction.jl), and export!, an overlay
const NOT_PORTED = Set([:__gmp_set_memory_functions, :__gmp_set_alloc_overflow_function, :__gmpz_export])

const calls = Dict{Symbol,Tuple{Type,Vector{Type}}}()
c_type(T) = T <: Base.Enums.Enum ? Int32 : T <: Ref && !(T <: Ptr) ? Ptr{eltype(T)} : T
value(M, x) = x isa QuoteNode ? x.value : x isa GlobalRef ? getglobal(x.mod, x.name) :
    Meta.isexpr(x, :call) ? Tuple(value(M, a) for a in x.args[2:end]) : x
function visit(M, x)
    x isa Expr || return
    if x.head === :foreigncall
        name = value(M, x.args[1])
        if name isa Tuple && occursin(r"gmp|mpfr", string(name[2])) && !(Symbol(name[1]) in NOT_PORTED)
            rt, args = c_type(value(M, x.args[2])), Type[c_type(T) for T in x.args[3]]
            # _duplicate writes a rounding mode as its number (julia/base/mpfr.jl:315)
            get!(calls, Symbol(name[1]), (rt, args)) == (rt, args) || error("$name is declared twice, differently")
        end
    end
    foreach(a -> visit(M, a), x.args)
end
function each_method(f)
    mods = Module[]
    walk(M) = (push!(mods, M); for n in names(M; all = true)
        isdefined(M, n) || continue
        v = getfield(M, n)
        v isa Module && !(v in mods) && parentmodule(v) === M && walk(v)
    end)
    foreach(walk, (Base, Random, Printf))
    seen = Set{Method}()
    for M in mods, n in names(M; all = true, imported = true)
        isdefined(M, n) || continue
        v = getfield(M, n)
        v isa Union{Function,Type} && union!(seen, m for m in methods(v) if m.module in mods)
    end
    # a constructor's keyword body, a function of its type's module that no name's value lists
    foreach(f, seen)
end
each_method() do m
    isdefined(m, :source) && m.source !== nothing || return
    foreach(x -> visit(m.module, x), Base.uncompressed_ir(m).code)
end

# the functions of libmpfr that SpecialFunctions.jl calls (its src/bessel.jl, erf.jl, expint.jl, gamma.jl and gamma_inc.jl), with
# the signature it declares each by
let B = Ptr{BigFloat}, m = Int32
    for f in (:ai, :digamma, :zeta, :gamma, :lngamma, :eint, :erf, :erfc, :j0, :j1, :y0, :y1)
        get!(calls, Symbol(:mpfr_, f), (Int32, Type[B, B, m]))
    end
    foreach(f -> get!(calls, f, (Int32, Type[B, Clong, B, m])), (:mpfr_jn, :mpfr_yn))
    foreach(f -> get!(calls, f, (Int32, Type[B, B, B, m])), (:mpfr_beta, :mpfr_gamma_inc))
    get!(calls, :mpfr_lgamma, (Int32, Type[B, Ptr{Int32}, B, m]))
end
# the functions of libgmp that Combinatorics.jl (its src/factorials.jl and numbers.jl) and IntegerMathUtils.jl, which Primes.jl asks, call, with the
# signature gmp.h declares each by, whose `unsigned long` is a Culong
let B = Ptr{BigInt}
    foreach(f -> get!(calls, Symbol(:__gmpz_, f), (Nothing, Type[B, UInt64])), (Symbol("2fac_ui"), :fib_ui, :lucnum_ui, :primorial_ui))
    get!(calls, :__gmpz_mfac_uiui, (Nothing, Type[B, UInt64, UInt64]))
    foreach(f -> get!(calls, Symbol(:__gmpz_, f), (Int32, Type[B, B])), (:jacobi, :legendre))
    get!(calls, :__gmpz_kronecker_si, (Int32, Type[B, Int64]))
    get!(calls, :__gmpz_si_kronecker, (Int32, Type[Int64, B]))
    get!(calls, :__gmpz_perfect_power_p, (Int32, Type[B]))
    get!(calls, :__gmpz_probab_prime_p, (Int32, Type[B, Int32]))
    get!(calls, :__gmpz_root, (Int32, Type[B, B, UInt64]))
    get!(calls, :__gmpz_rootrem, (Nothing, Type[B, B, B, UInt64]))
end

# how many of its first numbers a function writes
const WRITES = Dict(:__gmpz_tdiv_qr => 2, :__gmpz_gcdext => 3, :mpfr_sin_cos => 2, :mpfr_modf => 2, :__gmpz_root => 1, :__gmpz_rootrem => 2)
const Z, Q, F = Ptr{BigInt}, Ptr{Base.GMP.MPQ._MPQ}, Ptr{BigFloat}
writes(f, rt, args) = get(WRITES, f) do
    s = string(f)
    startswith(s, "__gmpz") ? Int(rt === Nothing || f === :__gmpz_invert) :
        startswith(s, "__gmpq") ? Int(rt === Nothing) :
        Int(f === :mpfr_get_z || rt === Int32 && !endswith(s, "_p") && !startswith(s, "mpfr_cmp") && !startswith(s, "mpfr_set_em"))
end
# functions C declares void where Base's call reads an Int32 it never uses (julia/base/mpfr.jl nextfloat!, prevfloat!)
const VOID = Set([:mpfr_nextabove, :mpfr_nextbelow])
# where GMP raises a division by zero (gmp-6.3.0/errno.c __gmp_divide_by_zero, and __gmp_sqrt_of_negative, both the one signal),
# which Julia's signal handler makes a DivideError: the operands it raises for, tested before the call
const RAISES = Dict{Symbol,String}(:__gmpz_sqrt => "gmp_siz(a2) < 0", :__gmpq_div => "gmp_siz(gmp_num(a3)) == 0",
    # (and an even root of a negative number, or the 0th root)
    :__gmpz_root => "a3 == 0 || gmp_siz(a2) < 0 && iseven(a3)", :__gmpz_rootrem => "a4 == 0 || gmp_siz(a3) < 0 && iseven(a4)",
    :__gmpz_powm => "gmp_siz(a4) == 0 || gmp_siz(a3) < 0 && ccall((:__gmpz_invert, \"julia_c\"), Int32, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a4)) == 0",
    (Symbol("__gmpz_", d, "div_", r) => "gmp_siz(a$(r == "qr" ? 4 : 3)) == 0" for d in "tfc" for r in ("q", "r", "qr"))...)
jl(T) = T === Z ? "Ptr{BigInt}" : T === F ? "Ptr{BigFloat}" : T === Q ? "Ptr{Base.GMP.MPQ._MPQ}" : T === Nothing ? "Nothing" : T === Ptr{Int32} ? "Ptr{Int32}" : string(T)
function port(io, f, rt, args)
    out = writes(f, rt, args)
    gmp = startswith(string(f), "__gmpz") || startswith(string(f), "__gmpq")
    pin = startswith(string(f), "__gmpq") ? "julia/base/gmp.jl:923 gmpq" : gmp ? "julia/base/gmp.jl:154 gmpz" : "julia/base/mpfr.jl:246 rounding_raw"
    passed, types, taken = String[], String[], String[]
    pointers = count(T -> T <: Ptr, args)
    pointers <= 8 || error("$f of $pointers numbers")
    for (i, T) in enumerate(args)
        k = "UInt32($(i - 1))"
        if T === Z
            push!(passed, i <= out ? "mpz_result($k)" : "mpz_operand($k, a$i)")
            i <= out && push!(taken, "mpz_take(a$i, $k)")
        elseif T === Q
            push!(passed, i <= out ? "mpz_result($k)" : "mpq_operand($k, a$i)")
            i <= out && push!(taken, "mpq_take(a$i)")
        elseif T === F
            push!(passed, "mpfr_operand($k, a$i)")
            i <= out && push!(taken, "mpfr_take(a$i, $k)")
        elseif T === Ptr{Int32} # one number the function writes
            push!(passed, "c_room($k, UInt32(4))")
            push!(taken, "unsafe_store!(a$i, c_load32(c_room($k, UInt32(4))) % Int32)")
        elseif T in (Int32, Int64, UInt64, Float64)
            push!(passed, "a$i")
        else
            error("$f takes a $T: write its port by hand")
        end
        push!(types, T <: Ptr ? "UInt32" : string(T))
    end
    Z in args[1:min(out, end)] && push!(taken, "mpz_done(a1)")
    F in args[1:min(out, end)] && push!(taken, "mpfr_done(a1)")
    rt in (Nothing, Int32, Int64, UInt64, Float64) || error("$f returns a $rt: write its port by hand")
    tuple = length(types) == 1 ? "($(types[1]),)" : "($(join(types, ", ")))"
    call = "ccall((:$f, \"julia_c\"), $(rt === Nothing || f in VOID ? "Cvoid" : rt), $(join([tuple; passed], ", ")))"
    # GMP's 64-bit integers are C's `long`, 32 bits wide on Windows, where Base passes and takes one of that size
    long(T) = startswith(string(f), "__gmp") && !startswith(string(f), "__gmpfr") ? (T === UInt64 ? "Culong" : T === Int64 ? "Clong" : jl(T)) : jl(T)
    long(rt) == "Culong" && (call *= " % Culong")
    params = join(("a$i::$(long(T))" for (i, T) in enumerate(args)), ", ")
    print(io, "@quarantine pin\"$pin\" \"$(gmp ? "libgmp" : "libmpfr")'s $f, its own code over copies of its operands\" $(pointers == 0 ? "Core.$rt" : "Core.UInt32") @noinline ")
    if isempty(taken)
        println(io, "$f($params)::$(long(rt)) =\n    $call")
    else
        println(io, "function $f($params)::$(long(rt))\n    ", haskey(RAISES, f) ? "$(contains(RAISES[f], "||") ? "($(RAISES[f]))" : RAISES[f]) && throw_divide_error()\n    " : "", rt === Nothing || f in VOID ? "" : "local r = ", call)
        foreach(t -> println(io, "    ", t), taken)
        println(io, "    return ", rt === Nothing ? "nothing" : f in VOID ? "Int32(0)" : "r", "\nend")
    end
end

names_ = sort!(collect(keys(calls)))
open(isempty(ARGS) ? joinpath(RUNTIME, "libgmp_libmpfr.jl") : ARGS[1], "w") do io
    println(io, """
    # Written by dev/clib/ports.jl from Base's own foreign calls: the ports of the libgmp and libmpfr functions whose operands are
    # numbers alone, each GMP's or MPFR's own compiled code over copies of its operands (src/julia/runtime/gmp.jl, mpfr.jl).
    """)
    for f in names_
        f in HAND || port(io, f, calls[f]...)
    end
    println(io, """

    # every port of a function of the C libraries Base calls, by its name and its library as Base names it (src/julia/subset.jl
    # runtime_port_rows, whose rows these are)""")
    println(io, "@quarantine pin\"julia/src/ccall.cpp:571 interpret_symbol_arg\" \"Julia's codegen finds a library's function by its name; a module's are the ports of the functions Base calls\" Core.Symbol const C_LIBRARY_PORTS = Dict{Tuple{Symbol,String},Function}(")
    for f in sort!(union(names_, [:__gmpz_clear, :__gmpq_canonicalize, :mpfr_custom_get_size, :__gmpn_set_str, :mpfr_strtofr]))
        lib = startswith(string(f), "__gmpz") || startswith(string(f), "__gmpq") || startswith(string(f), "__gmpn") ? "Base.GMP.libgmp" : "Base.MPFR.libmpfr"
        println(io, "    (:$f, $lib) => $f,")
    end
    for m in eachmatch(r"@noinline (?:function )?(pcre2_\w+_8)\(", read(joinpath(RUNTIME, "pcre2.jl"), String))
        println(io, "    (:$(m[1]), Base.PCRE.PCRE_LIB) => $(m[1]),")
    end
    println(io, ")")
end
println(length(names_), " functions, ", count(in(HAND), names_), " by hand; by hand and not called: ", setdiff(HAND, names_))
