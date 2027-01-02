# A kernel's typed, optimized and nested code (IRStructurizer.jl) -> WGSL, WebGPU's language. No LLVM.
# WGSL has whole numbers and floats of 32 bits: a 64-bit whole number is two words, by the helpers of WebGPU.jl (prelude.jl, MIT).
# A struct or tuple is never written: it is taken apart into its numbers (`Parts`), and the kernel's arguments are read where they are used.

"What a kernel does that a GPU cannot, or that is not written yet."
struct NotForTheGPU <: Exception; why::String; place::String; end
NotForTheGPU(why::String) = NotForTheGPU(why, "")
Base.showerror(io::IO, e::NotForTheGPU) = print(io, "this kernel cannot run on the GPU: ", e.why, e.place)
refuse(s...) = throw(NotForTheGPU(string(s...)))

struct Parts; type::Any; vals::Vector{Any}; end              # a struct, tuple or singleton, as its fields
struct InArgs; type::Any; at::Int; end                       # a part of the arguments, by its byte
# A Float64 that WebGPU does not have but that Float32 answers for. `once` false: it is a Float32 made wider, or a constant that is one. `once` true: one
# operation on two of those, which rounded to Float32 is that operation in Float32 (Figueroa 1995: 53 bits are more than 2 * 24 + 1),
# for / and sqrt as far as the GPU's own are right: WGSL allows them an error in the last place or two.
struct Wider; narrow::String; once::Bool; end
struct Exactly; x::Float64; end                              # a constant that is no Float32
const Value = Union{String,Parts,InArgs,Wider,Exactly}
# A primitive type that is no number, such as a character or a value of an @enum, is held as the unsigned number of its bits. (A pointer and a float of
# another size are not: what is done with those is not done with their bits.)
held(@nospecialize(T)) = T isa DataType && isprimitivetype(T) && !(T <: Union{Integer,AbstractFloat,Ptr}) && sizeof(T) in (1, 2, 4, 8) ?
    (UInt8, UInt16, Nothing, UInt32, Nothing, Nothing, Nothing, UInt64)[sizeof(T)] : T
wide(T) = (T = held(T); T === Int64 || T === UInt64)
small(T) = (T = held(T); T === Int8 || T === UInt8 || T === Int16 || T === UInt16)          # held in 32 bits, always as the number it is
function ty(@nospecialize(given))::String
    T = held(given)
    T === Float32 ? "f32" : T in (Int32, Int16, Int8) ? "i32" : T in (UInt32, UInt16, UInt8) ? "u32" : T === Bool ? "bool" : wide(T) ? "vec2<u32>" :
    T === Float64 ? refuse("it computes with a Float64, and WebGPU has none. Write numbers as 0.5f0 and convert with Float32(x)") :
    refuse("it computes with a value of type ", T)
end
number(@nospecialize(T)) = T isa DataType && isprimitivetype(T)

mutable struct Writer
    out::IOBuffer; depth::Int; n::Int
    vals::Dict{Any,Value}; types::Dict{Any,Any}
    helpers::Vector{Symbol}; group::Int; own::Int; atomic::Bool; barrier::Bool; flag::Bool
    loops::Vector{Any}; live::Set{Any}; together::Set{Any}
    at::Int                                                  # the statement being written, for its line in the source
end
say(w::Writer, s...) = println(w.out, "  "^w.depth, s...)
fresh!(w, p) = string(p, w.n += 1)
bound!(w, e) = (v = fresh!(w, "v"); say(w, "let ", v, " = ", e, ";"); v)
function helper!(w, n::Symbol)
    if !(n in w.helpers)
        hasproperty(WGSL_PRELUDE, n) || refuse("no helper ", n)
        foreach(d -> helper!(w, d), getproperty(WGSL_PRELUDE, n).deps); push!(w.helpers, n)
    end
    return string(n)
end

# --- constants, arguments, and the parts of a value
function literal(w, x)::Value
    T = typeof(x)
    x isa Float32 && return isfinite(x) && x !== -0f0 ? (signbit(x) ? "(-$(-x)f)" : "$(x)f") : "$(helper!(w, :jl_nonfinite))($(reinterpret(UInt32, x))u)"
    x isa Int32 && return x == typemin(Int32) ? "(-2147483647i - 1i)" : "($(x)i)"
    held(T) === T || return literal(w, reinterpret(held(T), x))
    x isa Union{UInt32,UInt16,UInt8} && return "$(Int(x))u"
    x isa Union{Int16,Int8} && return "($(x)i)"
    x isa Bool && return string(x)
    x isa Union{Int64,UInt64} && (u = x % UInt64; return "vec2<u32>($(Int(u % UInt32))u, $(Int((u >> 32) % UInt32))u)")
    x isa Float64 && return Float64(Float32(x)) === x ? Wider(literal(w, Float32(x))::String, false) : Exactly(x)
    number(T) && ty(T)
    (x isa Union{Type,Symbol,Module} || Base.issingletontype(T)) && return Parts(T, [])
    isbits(x) && return Parts(T, Any[literal(w, getfield(x, k)) for k in 1:fieldcount(T)])
    return Parts(T, [])                                      # (a string of an error's text and the like: refused where it is used)
end
function read_arg(w, x::InArgs)::Value
    T, k = x.type, x.at >> 2
    number(T) || return x
    wide(T) && return bound!(w, "vec2<u32>(args[$k], args[$(k + 1)])")
    T === Bool && return bound!(w, "((args[$k] >> $(8 * (x.at & 3))u) & 1u) != 0u")
    small(T) && return bound!(w, as(T, UInt32, "(args[$k] >> $(8 * (x.at & 3))u)"))
    return bound!(w, T === UInt32 ? "args[$k]" : "bitcast<$(ty(T))>(args[$k])")
end
read_arg(w, x) = x
field(w, x::Parts, i::Int)::Value = 1 <= i <= length(x.vals) ? x.vals[i] : refuse("it reads part $i of a value of type ", x.type)
field(w, x::InArgs, i::Int)::Value = read_arg(w, InArgs(fieldtype(x.type, i), x.at + Int(fieldoffset(x.type, i))))
field(w, x::String, i::Int)::Value = refuse("it reads a part of a number")
count_fields(x::Parts) = length(x.vals); count_fields(x::InArgs) = fieldcount(x.type)
kind(x::Parts, i) = fieldtype(x.type, i); kind(x::InArgs, i) = fieldtype(x.type, i)
# the same over every number of values of one shape
function each(f, w, T, xs...)::Value
    number(T) && (T === Float64 && refuse(NO_FLOAT64); return f(T, xs...))
    return Parts(T, Any[each(f, w, fieldtype(T, k), (field(w, x, k) for x in xs)...) for k in 1:shape(T)])
end
shape(@nospecialize(T)) = T isa DataType && isconcretetype(T) && (isbitstype(T) || Base.issingletontype(T)) ? fieldcount(T) :
    T === Union{} ? 0 : refuse("it has a value whose type is ", T, ", which is known only as it runs or lives on the heap")

value(w, x)::Value = x isa Core.SSAValue ? w.vals[x.id] : x isa I.BlockArgument ? w.vals[(:arg, x.id)] : x isa Core.Argument ? w.vals[(:par, x.n)] :
    x isa I.Undef ? zero_of(w, x.type) : literal(w, constant(x))
zero_of(w, T) = each((P, ) -> "$(ty(P))()", w, T)
type_of(w, @nospecialize(x)) = x isa Core.SSAValue ? w.types[x.id] : x isa I.BlockArgument ? widen(x.type) : x isa Core.Argument ? w.types[(:par, x.n)] :
    x isa I.Undef ? widen(x.type) : typeof(constant(x))
widen(@nospecialize(T)) = Core.Compiler.widenconst(T)
# A global's value is read as the shader is written, so it has to be a constant. Julia 1.14's optimized code has what the global is in a world in place of
# its name, a `BindingPartition`.
function constant(@nospecialize(x))
    x isa QuoteNode && return x.value
    if x isa GlobalRef; isconst(x.mod, x.name) && return getglobal(x.mod, x.name); not_constant(x.name); end
    if x isa Core.BindingPartition
        CC.is_defined_const_binding(CC.binding_kind(x)) && return CC.partition_restriction(x)
        b = x; while b isa Core.BindingPartition; b = b.next; end
        not_constant(b isa Core.Binding ? b.globalref.name : :global)
    end
    return x
end
not_constant(name) = refuse("it reads the global `", name, "`, which is not a constant. Give it to the kernel as an argument, or define it with `const`")

# --- arithmetic
const INTRINSICS = IdDict{Any,Symbol}(getglobal(Core.Intrinsics, n) => n for n in names(Core.Intrinsics; all = true) if
    isdefined(Core.Intrinsics, n) && getglobal(Core.Intrinsics, n) isa Core.IntrinsicFunction)
const FLOATS = Dict(:add_float => "+", :sub_float => "-", :mul_float => "*", :div_float => "/", :lt_float => "<", :le_float => "<=", :eq_float => "==", :ne_float => "!=")
const ROUNDS = Dict(:abs_float => "abs", :floor_llvm => "floor", :ceil_llvm => "ceil", :trunc_llvm => "trunc", :rint_llvm => "round", :sqrt_llvm => "sqrt")
const WHOLES = Dict(:add_int => "+", :sub_int => "-", :mul_int => "*", :and_int => "&", :or_int => "|", :xor_int => "^")
fit(T, x) = (T = held(T); T === UInt8 ? "($x & 0xffu)" : T === UInt16 ? "($x & 0xffffu)" : T === Int8 ? "(($x << 24u) >> 24u)" : T === Int16 ? "(($x << 16u) >> 16u)" : x)
# a number of type F as one of T: of 32 bits from fewer, its bits (T unsigned) or its value (T signed); of fewer from more, the low bits
function as(T, F, x)
    T, F = held(T), held(F)
    T === F && return x
    F === Bool && return as(T, UInt32, "select(0u, 1u, $x)")
    T === Bool && return "($(as(UInt32, F, x)) != 0u)"
    if small(F) && !small(T)
        T === UInt32 && return F <: Unsigned ? x : "(bitcast<u32>($x) & $(sizeof(F) == 1 ? "0xffu" : "0xffffu"))"
        return F <: Signed ? x : (s = 32 - 8 * sizeof(F); "(bitcast<i32>($x << $(s)u) >> $(s)u)")
    end
    return fit(T, ty(T) == ty(F) ? x : "bitcast<$(ty(T))>($x)")
end
low(T, x) = wide(T) ? "$x.x" : as(UInt32, T, x)
# a shift by `s` of type S, as a u32 of at most 64
amount(S, s) = wide(S) ? "select(64u, $s.x, $s.y == 0u)" : as(UInt32, S, s)
function shift(w, n, T, x, S, s)
    a = bound!(w, amount(S, s))
    if wide(T)
        f = helper!(w, n === :shl_int ? :jl_i64_shl : n === :lshr_int ? :jl_i64_lshr : :jl_i64_ashr)
        return n === :ashr_int ? "$f($x, min($a, 63u))" : "select(vec2<u32>(), $f($x, $a & 63u), $a < 64u)"
    end
    n === :ashr_int && return as(T, Int32, "($(as(Int32, T, x)) >> min($a, 31u))")
    n === :shl_int && return fit(T, "select($(ty(T))(), $x << ($a & 31u), $a < 32u)")
    return as(T, UInt32, "select(0u, $(as(UInt32, T, x)) >> ($a & 31u), $a < 32u)")
end
function less(w, T, a, b; signed)
    wide(T) && return signed ? "$(helper!(w, :jl_i64_slt))($a, $b)" : "(($a.y < $b.y) || ($a.y == $b.y && $a.x < $b.x))"
    U = signed ? Int32 : UInt32
    return "($(as(U, T, a)) < $(as(U, T, b)))"
end
function divide(w, n, T, a, b)
    signed = !occursin("udiv", n) && !occursin("urem", n); rem = occursin("rem", n)
    if wide(T)
        signed && return "$(helper!(w, rem ? :jl_i64_srem : :jl_i64_sdiv))($a, $b)"
        return "$(helper!(w, :jl_i64_udivrem))($a, $b).$(rem ? "r" : "q")"
    end
    U = signed ? Int32 : UInt32
    return as(T, U, "($(as(U, T, a)) $(rem ? "%" : "/") $(as(U, T, b)))")
end
same(w, T, a, b) = (wide(T) ? "all($a == $b)" : T === Float32 ? "(bitcast<u32>($a) == bitcast<u32>($b))" : "($a == $b)")
function convert_whole(w, n, T, F, x)
    if F === Bool; x, F = n === :sext_int ? ("select(0i, -1i, $x)", Int32) : ("select(0u, 1u, $x)", UInt32); end
    if n === :trunc_int
        l = low(F, x)
        return T === Bool ? "(($l & 1u) != 0u)" : as(T, UInt32, l)
    elseif wide(T)
        wide(F) && return x
        n === :zext_int && return "vec2<u32>($(as(UInt32, F, x)), 0u)"
        v = bound!(w, as(Int32, F, x)); return "vec2<u32>(bitcast<u32>($v), bitcast<u32>($v >> 31u))"
    end
    return n === :zext_int ? as(T, UInt32, as(UInt32, F, x)) : as(T, Int32, as(Int32, F, x))
end
const NO_FLOAT64 = "it computes with a Float64, and WebGPU has none. Write numbers as 0.5f0 and convert with Float32(x)"
"An operation on Float64s, where Float32 gives the same answer."
function in_float64(w, m::Symbol, args)::Value
    x = args[1]; y = length(args) > 1 ? args[2] : nothing
    tiny(c) = 0 < abs(c.x) < floatmin(Float32)               # (a GPU may take a Float32 this small for zero)
    if m in (:lt_float, :le_float, :eq_float, :ne_float)
        x isa Wider && !x.once && y isa Wider && !y.once && return "($(x.narrow) $(FLOATS[m]) $(y.narrow))"
        if y isa Exactly && x isa Wider && !x.once           # no Float32 lies between the constant and its neighbours
            isnan(y.x) && return m === :ne_float ? "true" : "false"
            m in (:eq_float, :ne_float) && return m === :ne_float ? "true" : "false"
            tiny(y) && return y.x > 0 ? "($(x.narrow) <= 0f)" : "($(x.narrow) < 0f)"
            return "($(x.narrow) <= $(literal(w, Float32(y.x, RoundDown))))"
        elseif x isa Exactly && y isa Wider && !y.once
            isnan(x.x) && return m === :ne_float ? "true" : "false"
            m in (:eq_float, :ne_float) && return m === :ne_float ? "true" : "false"
            tiny(x) && return x.x > 0 ? "($(y.narrow) > 0f)" : "($(y.narrow) >= 0f)"
            return "($(y.narrow) >= $(literal(w, Float32(x.x, RoundUp))))"
        end
    elseif m in (:add_float, :sub_float, :mul_float, :div_float)
        x isa Wider && !x.once && y isa Wider && !y.once && return Wider(bound!(w, m === :div_float ? "$(helper!(w, :jl_div))($(x.narrow), $(y.narrow))" : "($(x.narrow) $(FLOATS[m]) $(y.narrow))"), true)
    elseif m === :sqrt_llvm; x isa Wider && !x.once && return Wider(bound!(w, "sqrt($(x.narrow))"), true)
    elseif m === :neg_float; x isa Wider && return Wider("(-$(x.narrow))", x.once)
    elseif m === :abs_float; x isa Wider && return Wider("abs($(x.narrow))", x.once)
    elseif m in (:floor_llvm, :ceil_llvm, :trunc_llvm, :rint_llvm); x isa Wider && !x.once && return Wider("$(ROUNDS[m])($(x.narrow))", false)
    end
    refuse(NO_FLOAT64)
end
function intrinsic(w, n::Symbol, a, args)::Value
    s = replace(string(n), "_fast" => ""); m = Symbol(s)
    if n === :fpext; (constant(a[1]) === Float64 && type_of(w, a[2]) === Float32) || refuse(NO_FLOAT64); return Wider(args[2], false)
    elseif n === :fptrunc
        x = args[2]; constant(a[1]) === Float32 && x isa Union{Wider,Exactly} || refuse(NO_FLOAT64); return x isa Wider ? x.narrow : literal(w, Float32(x.x))
    elseif n !== :have_fma && any(x -> x isa Union{Wider,Exactly}, args); return in_float64(w, m, args); end
    if n === :div_float && type_of(w, a[1]) === Float32 && !((y = constant(a[2])) isa Float32 && abs(y) <= 0x1p126); return "$(helper!(w, :jl_div))($(args[1]), $(args[2]))"; end
    if n in (:bitcast, :sitofp, :uitofp, :fptosi, :fptoui, :trunc_int, :sext_int, :zext_int, :fptrunc, :fpext)
        T, F = held(constant(a[1])), held(type_of(w, a[2])); x = args[2]; ty(T); ty(F)
        n === :bitcast && return (wide(T) != wide(F) || T === Bool) && T !== F ? refuse("it reads a ", F, " as a ", T) : wide(T) ? x : as(T, F, x)
        n in (:trunc_int, :sext_int, :zext_int) && return convert_whole(w, n, T, F, x)
        if n === :sitofp || n === :uitofp
            F === Bool && return "select(0f, 1f, $x)"
            f = n === :sitofp ? (wide(F) ? :jl_i64_to_f32 : :jl_i32_to_f32) : (wide(F) ? :jl_u64_to_f32 : :jl_u32_to_f32)
            return "$(helper!(w, f))($(wide(F) ? x : n === :sitofp ? as(UInt32, Int32, as(Int32, F, x)) : as(UInt32, F, x)))"
        end
        wide(T) && return "$(helper!(w, n === :fptosi ? :jl_f32_to_i64 : :jl_f32_to_u64))($x)"
        return as(T, n === :fptosi ? Int32 : UInt32, "$(n === :fptosi ? "i32" : "u32")($x)")
    end
    n === :have_fma && return "false"
    T = held(type_of(w, a[1])); ty(T); x = args[1]; y = length(args) > 1 ? args[2] : ""
    haskey(FLOATS, m) && return "($x $(FLOATS[m]) $y)"
    haskey(ROUNDS, m) && return "$(ROUNDS[m])($x)"
    m === :neg_float && return "(-$x)"
    if m in (:min_float, :max_float)
        f = m === :min_float ? "min" : "max"; n !== m && return "$f($x, $y)"                      # (the fast ones leave NaN open)
        nan = helper!(w, :jl_isnan); u(z) = "bitcast<u32>($z)"
        return "select(select($(f == "min" ? "min" : "max")($x, $y), bitcast<f32>($(u(x)) $(f == "min" ? "|" : "&") $(u(y))), $x == $y), select($y, $x, $nan($x)), $nan($x) || $nan($y))"
    end
    m === :fma_float && refuse(typeof(NO_FMA).parameters[1])
    m === :muladd_float && return "fma($x, $y, $(args[3]))"
    n === :fpiseq && return same(w, T, x, y)
    n === :copysign_float && return "bitcast<f32>((bitcast<u32>($x) & 0x7fffffffu) | (bitcast<u32>($y) & 0x80000000u))"
    if haskey(WHOLES, n)
        T === Bool && return n === :xor_int ? "($x != $y)" : "($x $(WHOLES[n]) $y)"
        wide(T) && n in (:add_int, :sub_int, :mul_int) && return "$(helper!(w, Symbol(:jl_i64_, s[1:3])))($x, $y)"
        return fit(T, "($x $(WHOLES[n]) $y)")
    end
    n === :not_int && return T === Bool ? "(!$x)" : fit(T, "(~$x)")
    n === :neg_int && return wide(T) ? "$(helper!(w, :jl_i64_sub))(vec2<u32>(), $x)" : fit(T, T <: Unsigned ? "(0u - $x)" : "(-$x)")
    n === :flipsign_int && return (S = type_of(w, a[2]); "select($x, $(intrinsic(w, :neg_int, a[1:1], args[1:1])), $(wide(S) ? "bitcast<i32>($y.y) < 0i" : "$y < 0i"))")
    n === :eq_int && return same(w, T, x, y)
    n === :ne_int && return "(!$(same(w, T, x, y)))"
    n in (:slt_int, :ult_int) && return less(w, T, x, y; signed = n === :slt_int)
    n in (:sle_int, :ule_int) && return "(!$(less(w, T, y, x; signed = n === :sle_int)))"
    n in (:shl_int, :lshr_int, :ashr_int) && return shift(w, n, T, x, type_of(w, a[2]), y)
    if occursin(r"^(checked_)?[su](div|rem)_int$", s)
        d = constant(a[2])
        if startswith(s, "checked")
            bad = d isa Integer && d != 0 ? String[] : [same(w, T, y, "$(ty(T))()")]
            occursin("sdiv", s) && !(d isa Integer && d != -1) && push!(bad, "($(same(w, T, x, literal(w, typemin(T)))) && $(same(w, T, y, literal(w, T(-1)))))")
            isempty(bad) || fail_if!(w, join(bad, " || "))
        end
        return divide(w, s, T, x, y)
    end
    if n in (:ctpop_int, :ctlz_int, :cttz_int)
        f = n === :ctpop_int ? "countOneBits" : n === :ctlz_int ? "countLeadingZeros" : "countTrailingZeros"
        if !wide(T)
            k = 32 - 8 * sizeof(T); u = as(UInt32, T, x)
            return as(T, UInt32, n === :ctlz_int ? "($f($u) - $(k)u)" : n === :cttz_int ? "min($f($u), $(8 * sizeof(T))u)" : "$f($u)")
        end
        n === :ctpop_int && return "vec2<u32>($f($x.x) + $f($x.y), 0u)"
        h, l = n === :ctlz_int ? ("y", "x") : ("x", "y")
        return "vec2<u32>(select($f($x.$h), 32u + $f($x.$l), $x.$h == 0u), 0u)"
    end
    if n in (:checked_sadd_int, :checked_ssub_int, :checked_uadd_int, :checked_usub_int, :checked_smul_int)
        R = Tuple{T,Bool}
        if small(T)                                          # (the answer in 32 bits is exact: it fits, or it does not)
            v = bound!(w, "($x $(occursin("mul", s) ? "*" : occursin("add", s) ? "+" : "-") $y)"); return Parts(R, Any[bound!(w, fit(T, v)), bound!(w, "$(fit(T, v)) != $v")])
        end
        if n === :checked_smul_int
            wide(T) && refuse("it multiplies 64-bit numbers with a check for overflow")
            p = bound!(w, "$(helper!(w, :jl_smul_wide))($(as(UInt32, T, x)), $(as(UInt32, T, y)))"); v = bound!(w, as(T, UInt32, "$p.x"))
            return Parts(R, Any[v, bound!(w, "$p.y != bitcast<u32>(bitcast<i32>($p.x) >> 31u)")])
        end
        add = occursin("add", s); v = bound!(w, intrinsic(w, add ? :add_int : :sub_int, a, args))
        o = startswith(s, "checked_u") ? (add ? less(w, T, v, x; signed = false) : less(w, T, x, y; signed = false)) :
            (t = wide(T) ? z -> "bitcast<i32>($z.y)" : z -> as(Int32, T, z); "((($(t(x)) ^ $(t(v))) & ($(add ? "$(t(y)) ^ $(t(v))" : "$(t(x)) ^ $(t(y))"))) < 0i)")
        return Parts(R, Any[v, bound!(w, o)])
    end
    refuse("the operation ", n, " is not written yet")
end

# --- calls
function failed!(w)                                          # as on every other GPU: the error is seen when the array is read
    w.flag = true
    say(w, w.atomic ? "atomicStore(&heap[0], 1u);" : "heap[0] = 1u;")
    say(w, w.barrier ? "failed = true;" : "return;")         # (a barrier must be reached by all of a group, or by none)
end
fail_if!(w, c) = (say(w, "if (", c, ") {"); w.depth += 1; failed!(w); w.depth -= 1; say(w, "}"))
# beside a barrier a work-item that failed goes on, and writes nothing more that another can see
writes!(w, s) = (say(w, w.barrier ? "if (!failed) { $s }" : s); nothing)
written!(w, e, otherwise = "0u") = w.barrier ? (v = fresh!(w, "v"); say(w, "var $v = $otherwise;"); writes!(w, "$v = $e;"); v) : e
heap(w, at) = w.atomic ? "atomicLoad(&heap[$at])" : "heap[$at]"
function primitive(w, f, a)::Union{Nothing,Value}
    v(i) = value(w, a[i])::String
    name(i) = string(typeof(constant(a[i])).parameters[1])
    f === heap_load && return heap(w, v(1))
    f === heap_store && return writes!(w, w.atomic ? "atomicStore(&heap[$(v(1))], $(v(2)));" : "heap[$(v(1))] = $(v(2));")
    f === heap_atomic && return written!(w, "$(name(1))(&heap[$(v(2))], $(v(3)))")
    f === heap_cas && return written!(w, "heap_cas($(v(1)), $(v(2)), $(v(3)))", v(2))      # (as if it was exchanged, so that what tries again ends)
    f === group_memory && (at = w.group; w.group += typeof(constant(a[1])).parameters[1]; return "$(at)u")
    f === own_memory && (at = w.own; w.own += typeof(constant(a[1])).parameters[1]; return "$(at)u")
    f === group_load && return "group_memory[$(v(1))]"
    f === own_load && return "own_memory[$(v(1))]"
    f === group_store && return writes!(w, "group_memory[$(v(1))] = $(v(2));")
    f === own_store && return (say(w, "own_memory[$(v(1))] = $(v(2));"); nothing)
    f === group_barrier && return (say(w, "workgroupBarrier(); storageBarrier();"); nothing)
    f === math1 && return "$(name(1))($(v(2)))"
    f === math2 && return "$(name(1))($(v(2)), $(v(3)))"
    what, d = split(name(1), '_')                            # place
    what == "size" && return "size_$d"
    return "$(what)_id.$d"
end
function call(w, f, a, T)::Union{Nothing,Value}
    any(p -> p === f, PRIMITIVES) && return primitive(w, f, a)
    f isa Core.IntrinsicFunction && return intrinsic(w, INTRINSICS[f], a, Any[i == 1 && constant(a[1]) isa Type ? "" : value(w, x) for (i, x) in enumerate(a)])
    if f === getfield
        x = value(w, a[1]); i = constant(a[2]); x isa String && refuse("it reads the part $i of a $(type_of(w, a[1]))")
        i isa Symbol && (i = Base.fieldindex(x.type, i))
        i isa Integer && return field(w, x, Int(i))
        k = value(w, a[2])::String; K = type_of(w, a[2]); n = count_fields(x)
        (n > 0 && allequal(kind(x, j) for j in 1:n)) || refuse("it picks a field by a number known only as it runs")
        length(a) > 2 && value(w, a[3]) == "false" ||
            fail_if!(w, "!($(less(w, K, literal(w, zero(K)), k; signed = true)) && $(less(w, K, k, literal(w, K(n + 1)); signed = true)))")
        out = field(w, x, 1)
        for j in 2:n; here = bound!(w, same(w, K, k, literal(w, convert(K, j)))); out = each((P, p, q) -> bound!(w, "select($p, $q, $here)"), w, kind(x, 1), out, field(w, x, j)); end
        return out
    end
    f === tuple && return Parts(T, Any[value(w, x) for x in a])
    if f === Core.ifelse
        c = value(w, a[1]); return each((P, p, q) -> number(T) ? "select($q, $p, $c)" : bound!(w, "select($q, $p, $c)"), w, T, value(w, a[2]), value(w, a[3]))
    end
    if f === (===)
        A, B = type_of(w, a[1]), type_of(w, a[2]); A === B || return "false"
        tests = String[]; each((P, p, q) -> (push!(tests, same(w, P, p, q)); p), w, A, value(w, a[1]), value(w, a[2]))
        return isempty(tests) ? "true" : "(" * join(tests, " && ") * ")"
    end
    f === Core.sizeof && constant(a[1]) isa DataType && return literal(w, sizeof(constant(a[1])))
    refuse(f isa Core.Builtin ? "it calls $(nameof(f)) on $(join((type_of(w, x) for x in a), " and "))" :
        "it calls $f($(join(("::$(type_of(w, x))" for x in a), ", "))), which could not be compiled into it")
end

# --- blocks and loops
declare(w, T) = each(P -> (v = fresh!(w, "c"); say(w, "var $v: $(ty(P));"); v), w, T)
assign!(w, T, var, val) = (each((P, p, q) -> (p == q || say(w, "$p = $q;"); p), w, T, var, val); nothing)
snapshot(w, T, var) = each((P, p) -> bound!(w, p), w, T, var)
# the values that flow along an edge into the variables of an if or a loop
function flow!(w, key, vars, vals)
    for (i, (v, x)) in enumerate(zip(vars, vals))
        v === nothing || x isa I.Undef || assign!(w, v[1], v[2], value(w, x))
    end
end
variables(w, id, types) = Any[(id, i) in w.live ? (widen(T), declare(w, widen(T))) : nothing for (i, T) in enumerate(types)]
results!(w, id, vars, T) = w.vals[id] = Parts(T, Any[v === nothing ? Parts(Nothing, []) : v[2] for v in vars])
inner(f, w) = (w.depth += 1; f(); w.depth -= 1)
function arguments!(w, args, vars)
    for (a, v) in zip(args, vars); v === nothing || (w.vals[(:arg, a.id)] = snapshot(w, v[1], v[2])); end
end

# --- barriers
# WGSL lets a barrier stand only where the browser can prove that all of a group come by. Julia's kernels promise it, which the browser cannot
# see: so at each condition that decides whether a barrier is met, one of the group answers for all (workgroupUniformLoad).
"The ifs and loops of which all of a group must take the same way: those around a barrier, and those that leave a loop around one."
function find_together!(out, b)
    has(b) = (found = false; I.walk((i, c) -> (Meta.isexpr(i[:stmt], (:call, :invoke)) && I.resolve_call(c, i)[1] === group_barrier && (found = true); nothing), b); found)
    leaves(b) = b.terminator isa Union{I.BreakOp,I.ContinueOp} || any(i -> i[:stmt] isa I.IfOp && (leaves(i[:stmt].then_region) || leaves(i[:stmt].else_region)), I.instructions(b))
    function visit(b, held)
        for i in I.instructions(b)
            s = i[:stmt]
            if s isa I.IfOp
                (has(s.then_region) || has(s.else_region) || held && (leaves(s.then_region) || leaves(s.else_region))) && push!(out, i.ssa_idx)
                visit(s.then_region, held); visit(s.else_region, held)
            elseif s isa I.ControlFlowOp
                inner_ = any(has, I.blocks(s)); inner_ && push!(out, i.ssa_idx); foreach(c -> visit(c, inner_), I.blocks(s))
            end
        end
    end
    visit(b, false); return out
end
function condition(w, id, c)
    id in w.together || return c
    say(w, "if (local_index == 0u) { group_answer = $c; }"); return bound!(w, "workgroupUniformLoad(&group_answer)")
end

function block!(w, b, yields)
    for i in I.instructions(b)
        s = i[:stmt]; id = w.at = i.ssa_idx; w.types[id] = T = widen(i[:type])
        if s isa I.IfOp
            vars = variables(w, id, T <: Tuple ? T.parameters : ())
            say(w, "if (", condition(w, id, value(w, s.condition)), ") {"); inner(() -> block!(w, s.then_region, vars), w)
            say(w, "} else {"); inner(() -> block!(w, s.else_region, vars), w); say(w, "}")
            results!(w, id, vars, T)
        elseif s isa I.LoopOp || s isa I.ForOp
            vars = variables(w, id, [a.type for a in s.body.args]); flow!(w, id, vars, s.init_values)
            if s isa I.ForOp
                k = fresh!(w, "k"); K = widen(s.iv_arg.type); at = value(w, s.upper); by = value(w, s.step)
                test = less(w, K, k, at; signed = K <: Signed); next = intrinsic(w, :add_int, Any[zero(K), zero(K)], Any[k, by]); all_ = id in w.together
                all_ && say(w, "var $k: $(ty(K)) = $(value(w, s.lower));")
                say(w, all_ ? "loop {" : "for (var $k: $(ty(K)) = $(value(w, s.lower)); $test; $k = $next) {")
                inner(w) do; all_ && say(w, "if (!$(condition(w, id, test))) { break; }"); w.vals[(:arg, s.iv_arg.id)] = bound!(w, k); arguments!(w, s.body.args, vars); push!(w.loops, vars); block!(w, s.body, vars); pop!(w.loops); all_ && say(w, "continuing { $k = $next; }"); end
            else
                say(w, "loop {"); inner(w) do; arguments!(w, s.body.args, vars); push!(w.loops, vars); block!(w, s.body, vars); pop!(w.loops); end
            end
            say(w, "}"); results!(w, id, vars, T)
        elseif s isa I.WhileOp
            vars = variables(w, (:before, id), [a.type for a in s.before.args]); outs = variables(w, id, [a.type for a in s.after.args])
            flow!(w, id, vars, s.init_values); say(w, "loop {")
            inner(w) do
                arguments!(w, s.before.args, vars); push!(w.loops, vars); block!(w, s.before, nothing); c = s.before.terminator
                flow!(w, id, outs, c.args); say(w, "if (!", condition(w, id, value(w, c.condition)), ") { break; }")
                arguments!(w, s.after.args, outs); block!(w, s.after, vars); pop!(w.loops)
            end
            say(w, "}"); results!(w, id, outs, T)
        elseif s isa I.ControlFlowOp; refuse("it has a try block")
        elseif Meta.isexpr(s, (:call, :invoke)) && T === Union{}
            g, given = I.resolve_call(b, i)
            g === Core.throw_methoderror && refuse("it calls ", constant(given[1]), "(", join(("::$(type_of(w, x))" for x in given[2:end]), ", "), "), for which there is no method")
            g === cannot && refuse(typeof(constant(given[1])).parameters[1])
            failed!(w); w.barrier || return
        elseif !(id in w.live); continue
        else
            e = if Meta.isexpr(s, (:call, :invoke)); f, a = I.resolve_call(b, i); call(w, f, collect(Any, a), T)
            elseif Meta.isexpr(s, :new); Parts(T, Any[value(w, x) for x in s.args[2:end]])
            elseif Meta.isexpr(s, :boundscheck); isempty(s.args) || s.args[1] ? "true" : "false"      # (false in an @inbounds block)
            elseif s isa Core.PiNode; value(w, s.val)
            elseif Meta.isexpr(s, :throw_undef_if_not); (fail_if!(w, "!($(value(w, s.args[2])))"); nothing)
            elseif Meta.isexpr(s, :foreigncall); refuse("it calls the C function ", s.args[1])
            elseif s isa Expr; refuse("it has the expression ", s.head)
            else value(w, s) end
            e === nothing && continue
            w.vals[id] = e isa String && !occursin(r"^\w+$", e) ? bound!(w, e) : e
        end
    end
    t = b.terminator
    if t isa I.YieldOp; flow!(w, nothing, yields, t.values)
    elseif t isa I.ContinueOp; flow!(w, nothing, last(w.loops), t.values); say(w, "continue;")
    elseif t isa I.BreakOp; flow!(w, nothing, last(w.loops), t.values); say(w, "break;")
    elseif t isa Core.ReturnNode && isdefined(t, :val); say(w, "return;")
    end
    return
end

# --- what is used: everything that writes, and what it needs (so nothing an error's message alone would need, or Julia kept for a debugger)
known(@nospecialize(x)) = !(x isa Union{Core.SSAValue,I.BlockArgument,Core.Argument})
function find_live!(live, sci)
    defs = Dict{Any,Any}(); roots = Any[]
    edge!(key, vals) = for (i, x) in enumerate(vals); push!(get!(defs, (key, i), Any[]), x); end
    function visit(b, yields, loop)
        for i in I.instructions(b)
            s = i[:stmt]; id = i.ssa_idx
            if s isa I.IfOp
                push!(roots, s.condition); visit(s.then_region, id, loop); visit(s.else_region, id, loop)
            elseif s isa I.LoopOp || s isa I.ForOp
                edge!(id, s.init_values); for (k, a) in enumerate(s.body.args); defs[(:arg, a.id)] = Any[(id, k)]; end
                s isa I.ForOp && append!(roots, (s.lower, s.upper, s.step)); visit(s.body, id, id)
            elseif s isa I.WhileOp
                key = (:before, id); edge!(key, s.init_values); for (k, a) in enumerate(s.before.args); defs[(:arg, a.id)] = Any[(key, k)]; end
                visit(s.before, nothing, key); c = s.before.terminator; push!(roots, c.condition); edge!(id, c.args)
                for (k, a) in enumerate(s.after.args); defs[(:arg, a.id)] = Any[(id, k)]; end
                visit(s.after, key, key)
            elseif s isa I.ControlFlowOp; nothing
            else
                T = widen(i[:type])
                if Meta.isexpr(s, (:call, :invoke))
                    f, a = I.resolve_call(b, i); own = a[1:end]; a = collect(Any, a)
                    defs[id] = f === getfield && a[1] isa Core.SSAValue && known(a[2]) ? Any[(:part, a[1].id, constant(a[2]))] : a
                    fails = f === getfield ? !known(a[2]) : f isa Core.IntrinsicFunction && occursin(r"^checked_[su](div|rem)", string(INTRINSICS[f])) && !(known(a[2]) && !(constant(a[2]) in (0, -1)))
                    fails && push!(roots, Core.SSAValue(id))         # (the error is seen, whether its answer is used or not)
                    f isa Core.IntrinsicFunction || f isa Core.Builtin || any(p -> p === f, READS) || T === Union{} || T <: Exception || push!(roots, Core.SSAValue(id))
                elseif Meta.isexpr(s, :new); defs[id] = s.args[2:end]
                elseif s isa Core.PiNode; defs[id] = Any[s.val]
                elseif Meta.isexpr(s, :throw_undef_if_not); defs[id] = Any[s.args[2]]; push!(roots, Core.SSAValue(id))
                elseif Meta.isexpr(s, :foreigncall); defs[id] = Any[]; push!(roots, Core.SSAValue(id))
                elseif s isa Expr; defs[id] = Any[]
                else defs[id] = Any[s] end
            end
        end
        t = b.terminator
        t isa I.YieldOp && yields !== nothing && edge!(yields, t.values)
        (t isa I.ContinueOp || t isa I.BreakOp) && edge!(loop, t.values)
    end
    visit(sci.entry, nothing, nothing)
    while !isempty(roots)
        x = pop!(roots)
        key = x isa Core.SSAValue ? x.id : x isa I.BlockArgument ? (:arg, x.id) : x isa Tuple ? x : continue
        if x isa Tuple && x[1] === :part                      # a field of a value: of an if's or a loop's results, that one alone
            key = haskey(defs, x[2]) ? x[2] : (x[2], x[3])
        end
        key in live && continue
        push!(live, key)
        haskey(defs, key) ? append!(roots, defs[key]) : key isa Int && for k in 1:10_000; haskey(defs, (key, k)) ? push!(roots, (key, k)) : break; end
    end
    return live
end

"Where in the source a statement comes from: the calls that lead to it, the kernel's own line first."
function source_place(sci, id::Int)::String
    calls = I.source_location(sci, id); isempty(calls) && return ""
    name(m) = m isa Method ? string(m.name) : m isa Core.MethodInstance ? string(m.def.name) : string(m)
    calls = [c for c in calls if c.line > 0 && !startswith(name(c.method), "macro expansion")]; isempty(calls) && return ""
    shown = length(calls) > 6 ? [calls[1:3]; calls[end-2:end]] : calls
    return join(("\n  $(k == 1 ? "in" : "called from there:") $(replace(name(c.method), r"^gpu_" => "")), $(basename(string(c.file))):$(c.line)" for (k, c) in enumerate(shown)))
end
"The compute shader of the structured code of `f(args...)`, whose argument `rest` holds all from there on if it is not 0, `T` the type of the tuple `(f, args...)` whose bytes it is given."
function wgsl(sci, rest::Int, given::Type{<:Tuple})
    T = Tuple{(P <: Type ? Nothing : P for P in given.parameters)...}      # (a type among the arguments takes no bytes)
    isbitstype(T) || refuse("an argument is not plain data: ", join((P for P in T.parameters if !isbitstype(P)), ", "))
    used = Set{Any}(); I.walk((i, b) -> (s = i[:stmt]; Meta.isexpr(s, (:call, :invoke)) && push!(used, I.resolve_call(b, i)[1]); nothing), sci)
    w = Writer(IOBuffer(), 1, 0, Dict{Any,Value}(), Dict{Any,Any}(), Symbol[], 0, 0, heap_atomic in used || heap_cas in used, group_barrier in used, false, [], find_live!(Set{Any}(), sci), find_together!(Set{Any}(), sci.entry), 0)
    for (i, P) in enumerate(T.parameters); w.types[(:par, i)] = given.parameters[i]; w.vals[(:par, i)] = read_arg(w, InArgs(P, Int(fieldoffset(T, i)))); end
    if rest > 0
        R = Tuple{T.parameters[rest:end]...}; w.types[(:par, rest)] = R
        w.vals[(:par, rest)] = Parts(R, Any[read_arg(w, InArgs(T.parameters[i], Int(fieldoffset(T, i)))) for i in rest:fieldcount(T)])
    end
    try; block!(w, sci.entry, nothing)
    catch e; rethrow(e isa NotForTheGPU && isempty(e.place) ? NotForTheGPU(e.why, source_place(sci, w.at)) : e); end
    body = String(take!(w.out)); io = IOBuffer()
    for n in w.helpers; println(io, getproperty(WGSL_PRELUDE, n).code); end
    println(io, "override size_x: u32 = 1u; override size_y: u32 = 1u; override size_z: u32 = 1u;")
    println(io, "@group(0) @binding(0) var<storage, read> args: array<u32>;")
    println(io, "@group(0) @binding(1) var<storage, read_write> heap: array<$(w.atomic ? "atomic<u32>" : "u32")>;")
    w.group > 0 && println(io, "var<workgroup> group_memory: array<u32, $(w.group)>;")
    isempty(w.together) || println(io, "var<workgroup> group_answer: bool;")
    w.barrier && println(io, "var<private> failed: bool = false;")
    w.own > 0 && println(io, "var<private> own_memory: array<u32, $(w.own)>;")
    # (WGSL's exchange may fail for no reason)
    heap_cas in used && println(io, "fn heap_cas(at: u32, old: u32, new_: u32) -> u32 { loop { let r = atomicCompareExchangeWeak(&heap[at], old, new_); if (r.exchanged || r.old_value != old) { return r.old_value; } } }")
    println(io, "@compute @workgroup_size(size_x, size_y, size_z)\nfn main(@builtin(workgroup_id) here: vec3<u32>, @builtin(local_invocation_id) local_id: vec3<u32>, @builtin(local_invocation_index) local_index: u32) {")
    # A launch may take several dispatches (`KI.launch`): after the arguments come the groups before this one, and the groups of all
    at = cld(sizeof(T), 4); println(io, "let group_id = here + vec3<u32>(args[$at], args[$(at + 1)], args[$(at + 2)]); let groups_id = vec3<u32>(args[$(at + 3)], args[$(at + 4)], args[$(at + 5)]);")
    print(io, body, "}\n")
    return String(take!(io))
end
