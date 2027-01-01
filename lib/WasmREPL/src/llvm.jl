# `llvmcall`: packages write short pieces of LLVM's own language for what a processor does to many numbers at once (CSV finds the commas among 64
# bytes so). A page has no LLVM. It reads such text itself: one block of arithmetic on integers, floats and vectors of them, loads and stores
# (LLVM's language reference has each instruction's meaning). What is beyond that (branches, other assembly, calls) is an error that names it.

"A type of LLVM's: an integer, a float or a pointer of so many bits, or a vector of `n` of them (0 where it is no vector)."
struct LType; kind::Int; bits::Int; n::Int; end
const L_VOID, L_INT, L_FLOAT, L_PTR = 0:3
lanes(t::LType)::Int = max(t.n, 1)
"A value: the bits of each lane, or where a pointer points."
struct LValue; type::LType; lanes::Vector{UInt64}; ptr::Union{Nothing,PPtr}; end
"An operand: a value before it, by its number, or a constant."
struct LOperand; at::Int; value::Union{Nothing,LValue}; end
struct LStep; op::Symbol; how::Symbol; type::LType; args::Vector{LOperand}; end
"A function's text as read: how many arguments it takes, the type of its answer, and its instructions, each of which makes the next value."
struct LCode; nargs::Int; steps::Vector{LStep}; end
const LLVM_READ = Dict{String,LCode}()
no_llvm(what::String) = err(:ErrorException, string("a page cannot run LLVM code with ", what))

# reading
mutable struct LReader; const words::Vector{String}; at::Int; const names::Dict{String,Int}; end
"The words of a line, up to a comment."
function llvm_words(line::String)::Vector{String}
    local out, b = String[], codeunits(line)
    local i, n = 1, length(b)
    local plain(u::UInt8) = UInt8('a') <= u <= UInt8('z') || UInt8('A') <= u <= UInt8('Z') || UInt8('0') <= u <= UInt8('9') ||
        u == UInt8('_') || u == UInt8('.') || u == UInt8('-') || u == UInt8('+') || u == UInt8('%') || u == UInt8('@') || u == UInt8('#') || u == UInt8('\$')
    while i <= n
        local u = b[i]
        u == UInt8(';') && break
        if u == UInt8(' ') || u == UInt8('\t') || u == UInt8('\r')
            i += 1
        elseif plain(u)
            local from = i
            while i <= n && plain(b[i]); i += 1; end
            push!(out, String(b[from:i-1]))
        else
            push!(out, String(b[i:i])); i += 1
        end
    end
    return out
end
next_word(r::LReader)::String = r.at <= length(r.words) ? r.words[r.at] : ""
take_word!(r::LReader)::String = (local w = next_word(r); r.at += 1; w)
take_word!(r::LReader, w::String)::Bool = next_word(r) == w && (r.at += 1; true)
expect!(r::LReader, w::String)::Nothing = take_word!(r, w) ? nothing : no_llvm(string("`", join(r.words, ' '), "`"))
function whole_number(w::String)::Int
    local x = tryparse(Int, w)
    return x === nothing ? no_llvm(string("`", w, "` for a number")) : x
end
function llvm_type!(r::LReader)::LType
    local w = take_word!(r)
    local t = if w == "<"
        local n = whole_number(take_word!(r)); expect!(r, "x")
        local e = llvm_type!(r); expect!(r, ">")
        LType(e.kind, e.bits, n)
    elseif w == "void"; LType(L_VOID, 0, 0)
    elseif w == "half"; LType(L_FLOAT, 16, 0)
    elseif w == "float"; LType(L_FLOAT, 32, 0)
    elseif w == "double"; LType(L_FLOAT, 64, 0)
    elseif w == "ptr"; LType(L_PTR, 64, 0)
    elseif startswith(w, 'i') && tryparse(Int, w[2:end]) !== nothing; LType(L_INT, whole_number(w[2:end]), 0)
    else no_llvm(string("the type `", w, "`"))
    end
    t.bits > 64 && no_llvm(string("numbers of ", t.bits, " bits"))
    while take_word!(r, "*"); t = LType(L_PTR, 64, 0); end
    return t
end
of_lanes(t::LType, u::UInt64)::LValue = LValue(t, fill(u, lanes(t)), nothing)
function float_lane(x::Float64, bits::Int)::UInt64
    return bits == 64 ? reinterpret(UInt64, x) : bits == 32 ? UInt64(reinterpret(UInt32, Float32(x))) : UInt64(reinterpret(UInt16, Float16(x)))
end
lane_float(u::UInt64, bits::Int)::Float64 = bits == 64 ? reinterpret(Float64, u) : bits == 32 ? Float64(reinterpret(Float32, u % UInt32)) : Float64(reinterpret(Float16, u % UInt16))
function llvm_operand!(r::LReader, t::LType)::LOperand
    local w = take_word!(r)
    startswith(w, '%') && return haskey(r.names, w) ? LOperand(r.names[w], nothing) : no_llvm(string("`", w, "`, which nothing made"))
    if w == "<"
        local u = UInt64[]
        while true
            local e = llvm_type!(r)
            push!(u, (llvm_operand!(r, e).value::LValue).lanes[1])
            take_word!(r, ",") || break
        end
        expect!(r, ">")
        return LOperand(0, LValue(t, u, nothing))
    end
    (w == "zeroinitializer" || w == "undef" || w == "poison" || w == "null" || w == "false") && return LOperand(0, of_lanes(t, UInt64(0)))
    w == "true" && return LOperand(0, of_lanes(t, UInt64(1)))
    if t.kind == L_FLOAT
        local u = startswith(w, "0x") ? tryparse(UInt64, w[3:end]; base = 16) : nothing       # (a float's constant is written as a double's bits)
        local x = u === nothing ? tryparse(Float64, w) : reinterpret(Float64, u)
        return x === nothing ? no_llvm(string("the constant `", w, "`")) : LOperand(0, of_lanes(t, float_lane(x, t.bits)))
    end
    local x = tryparse(Int128, w)
    return x === nothing ? no_llvm(string("the constant `", w, "`")) : LOperand(0, of_lanes(t, small_low(x % UInt64, t.bits)))
end
typed_operand!(r::LReader)::LOperand = (local t = llvm_type!(r); llvm_operand!(r, t))
const LLVM_FLAGS = ("nsw", "nuw", "exact", "disjoint", "nneg", "samesign", "inbounds", "nusw", "volatile", "fast", "nnan", "ninf", "nsz", "arcp", "contract", "afn", "reassoc", "tail")
skip_flags!(r::LReader)::Nothing = (while next_word(r) in LLVM_FLAGS; r.at += 1; end; nothing)
const LLVM_TWO = (:add, :sub, :mul, :udiv, :sdiv, :urem, :srem, :shl, :lshr, :ashr, :and, :or, :xor, :fadd, :fsub, :fmul, :fdiv, :frem)
const LLVM_CASTS = (:trunc, :zext, :sext, :fptrunc, :fpext, :fptoui, :fptosi, :uitofp, :sitofp, :bitcast, :ptrtoint, :inttoptr)
"The instructions of a function's text, which is a whole module's with the function's name, or only its body."
function read_llvm(text::String, nargs::Int)::LCode
    local names, steps, count_ = Dict{String,Int}(), LStep[], nargs
    local body = false
    local whole = occursin("define ", text)
    if !whole
        for i in 1:nargs; names[string('%', i - 1)] = i; end
        body = true
    end
    for line in split(text, '\n')
        local r = LReader(llvm_words(String(line)), 1, names)
        isempty(r.words) && continue
        if !body
            next_word(r) == "define" || continue
            while r.at <= length(r.words) && !startswith(next_word(r), '@'); r.at += 1; end
            r.at += 1; expect!(r, "(")
            local k = 0
            while !take_word!(r, ")")
                llvm_type!(r)
                while !(next_word(r) in (",", ")", "")) && !startswith(next_word(r), '%'); r.at += 1; end      # (what it says of an argument)
                k += 1
                names[startswith(next_word(r), '%') ? take_word!(r) : string('%', k - 1)] = k
                take_word!(r, ",")
                r.at > length(r.words) && no_llvm("arguments on several lines")
            end
            k == nargs || no_llvm(string(k, " arguments for ", nargs))
            body = true
            continue
        end
        next_word(r) == "}" && break
        next_word(r) == "{" && continue
        endswith(line, ':') && (isempty(steps) ? continue : no_llvm("several blocks"))
        local name = ""
        if startswith(next_word(r), '%'); name = take_word!(r); expect!(r, "="); end
        local step = llvm_step!(r)
        push!(steps, step)
        count_ += 1
        name == "" || (names[name] = count_)
        step.op === :ret && break
    end
    (isempty(steps) || last(steps).op !== :ret) && no_llvm("no `ret`")
    return LCode(nargs, steps)
end
function llvm_step!(r::LReader)::LStep
    local w = take_word!(r); local op = Symbol(w)
    skip_flags!(r)
    if op === :ret
        local t = llvm_type!(r)
        return LStep(:ret, :none, t, t.kind == L_VOID ? LOperand[] : LOperand[llvm_operand!(r, t)])
    elseif op in LLVM_TWO
        local t = llvm_type!(r)
        local a = llvm_operand!(r, t); expect!(r, ",")
        return LStep(:two, op, t, LOperand[a, llvm_operand!(r, t)])
    elseif op === :fneg
        local t = llvm_type!(r)
        return LStep(:fneg, :none, t, LOperand[llvm_operand!(r, t)])
    elseif op === :icmp || op === :fcmp
        local how = Symbol(take_word!(r)); local t = llvm_type!(r)
        local a = llvm_operand!(r, t); expect!(r, ",")
        return LStep(op, how, LType(L_INT, 1, t.n), LOperand[a, llvm_operand!(r, t)])
    elseif op in LLVM_CASTS
        local a = typed_operand!(r); expect!(r, "to")
        return LStep(:cast, op, llvm_type!(r), LOperand[a])
    elseif op === :select
        local c = typed_operand!(r); expect!(r, ","); local t = llvm_type!(r)
        local a = llvm_operand!(r, t); expect!(r, ",")
        return LStep(:select, :none, t, LOperand[c, a, typed_operand!(r)])
    elseif op === :insertelement
        local t = llvm_type!(r); local v = llvm_operand!(r, t); expect!(r, ",")
        local x = typed_operand!(r); expect!(r, ",")
        return LStep(op, :none, t, LOperand[v, x, typed_operand!(r)])
    elseif op === :extractelement
        local t = llvm_type!(r); local v = llvm_operand!(r, t); expect!(r, ",")
        return LStep(op, :none, LType(t.kind, t.bits, 0), LOperand[v, typed_operand!(r)])
    elseif op === :shufflevector
        local t = llvm_type!(r); local a = llvm_operand!(r, t); expect!(r, ",")
        local b = typed_operand!(r); expect!(r, ",")
        local m = llvm_type!(r)
        return LStep(op, :none, LType(t.kind, t.bits, m.n), LOperand[a, b, llvm_operand!(r, m)])
    elseif op === :load
        local t = llvm_type!(r); expect!(r, ",")
        return LStep(op, :none, t, LOperand[typed_operand!(r)])
    elseif op === :store
        local x = typed_operand!(r); expect!(r, ",")
        return LStep(op, :none, LType(L_VOID, 0, 0), LOperand[x, typed_operand!(r)])
    elseif op === :getelementptr
        local t = llvm_type!(r); expect!(r, ",")
        local p = typed_operand!(r); expect!(r, ",")
        local i = typed_operand!(r)
        next_word(r) == "," && no_llvm("an address inside a structure")
        return LStep(op, :none, t, LOperand[p, i])
    end
    # the one piece of assembly that stands for arithmetic: a product without carries, which parsers find quoted text by
    if op === :call
        local t = llvm_type!(r)
        if next_word(r) == "asm" && any(endswith("pmull"), r.words) && t == LType(L_INT, 64, 2)
            r.at = something(findlast(==("("), r.words), length(r.words)) + 1
            local a = typed_operand!(r); expect!(r, ",")
            return LStep(:carryless, :none, t, LOperand[a, typed_operand!(r)])
        end
    end
    return no_llvm(string("the instruction `", join(r.words, ' '), "`"))
end

# running
bits_of(t::LType)::Int = t.bits * lanes(t)
"The value's bits as those of a type as wide, the first lane lowest."
function recast(v::LValue, t::LType)::LValue
    bits_of(v.type) == bits_of(t) || no_llvm("a `bitcast` to another size")
    local from, to = v.type.bits, t.bits
    from == to && return LValue(t, v.lanes, v.ptr)
    local out = zeros(UInt64, lanes(t))
    if from < to && to % from == 0
        local k = to ÷ from
        for i in eachindex(v.lanes); out[(i-1)÷k+1] |= v.lanes[i] << (from * ((i - 1) % k)); end
    else
        for i in 0:bits_of(t)-1
            out[i÷to+1] |= (v.lanes[i÷from+1] >> (i % from) & UInt64(1)) << (i % to)
        end
    end
    return LValue(t, out, nothing)
end
function two(how::Symbol, a::UInt64, b::UInt64, w::Int)::UInt64
    how === :add && return small_low(a + b, w)
    how === :sub && return small_low(a - b, w)
    how === :mul && return small_low(a * b, w)
    how === :and && return a & b
    how === :or && return a | b
    how === :xor && return xor(a, b)
    how === :shl && return small_low(a << b, w)
    how === :lshr && return a >> b
    how === :ashr && return small_low((small_sign(a, w) >> b) % UInt64, w)
    how === :udiv && return a ÷ b
    how === :urem && return a % b
    how === :sdiv && return small_low((small_sign(a, w) ÷ small_sign(b, w)) % UInt64, w)
    how === :srem && return small_low((small_sign(a, w) % small_sign(b, w)) % UInt64, w)
    local x, y = lane_float(a, w), lane_float(b, w)          # (a float's sum, product and quotient are the same worked out as a double's)
    return float_lane(how === :fadd ? x + y : how === :fsub ? x - y : how === :fmul ? x * y : how === :fdiv ? x / y : rem(x, y), w)
end
function compared(how::Symbol, a::UInt64, b::UInt64, w::Int)::Bool
    how === :eq && return a == b
    how === :ne && return a != b
    how === :ugt && return a > b
    how === :uge && return a >= b
    how === :ult && return a < b
    how === :ule && return a <= b
    local x, y = small_sign(a, w), small_sign(b, w)
    return how === :sgt ? x > y : how === :sge ? x >= y : how === :slt ? x < y : how === :sle ? x <= y : no_llvm(string("`icmp ", how, "`"))
end
function compared_floats(how::Symbol, x::Float64, y::Float64)::Bool
    local u = isnan(x) || isnan(y); local h = String(how)
    how === :ord && return !u
    how === :uno && return u
    (how === :true || how === :false) && return how === :true
    u && return h[1] == 'u'
    local k = h[2:end]
    return k == "eq" ? x == y : k == "ne" ? x != y : k == "gt" ? x > y : k == "ge" ? x >= y : k == "lt" ? x < y : k == "le" ? x <= y : no_llvm(string("`fcmp ", h, "`"))
end
function cast(how::Symbol, u::UInt64, from::Int, to::Int)::UInt64
    how === :trunc && return small_low(u, to)
    how === :zext && return u
    how === :sext && return small_low(small_sign(u, from) % UInt64, to)
    (how === :fptrunc || how === :fpext) && return float_lane(lane_float(u, from), to)
    how === :uitofp && return to == 32 ? UInt64(reinterpret(UInt32, Float32(u))) : float_lane(Float64(u), to)
    how === :sitofp && return to == 32 ? UInt64(reinterpret(UInt32, Float32(small_sign(u, from)))) : float_lane(Float64(small_sign(u, from)), to)
    local x = trunc(lane_float(u, from))
    how === :fptoui && return 0.0 <= x < 1.8446744073709552e19 ? small_low(unsafe_trunc(UInt64, x), to) : UInt64(0)
    return -9.223372036854775808e18 <= x < 9.223372036854775808e18 ? small_low(unsafe_trunc(Int64, x) % UInt64, to) : UInt64(0)
end
function from_memory(p::PPtr, t::LType)::LValue
    t.kind == L_PTR && no_llvm("a load of a pointer")
    local all_ = LType(L_INT, 8, cld(bits_of(t), 8))
    local bytes = UInt64[UInt64(get_byte(p.base, p.at + i)) for i in 0:lanes(all_)-1]
    bits_of(t) == bits_of(all_) || return LValue(t, UInt64[bytes[1] & small_low(typemax(UInt64), bits_of(t))], nothing)
    return recast(LValue(all_, bytes, nothing), t)
end
function to_memory!(p::PPtr, v::LValue)::Nothing
    v.type.kind == L_PTR && no_llvm("a store of a pointer")
    local n = cld(bits_of(v.type), 8)
    local bytes = 8n == bits_of(v.type) ? recast(v, LType(L_INT, 8, n)).lanes : v.lanes
    for i in 1:n; set_byte!(p.base, p.at + i - 1, bytes[i] % UInt8); end
    return nothing
end
function run_step(s::LStep, a::Vector{LValue})::LValue
    local t, op = s.type, s.op
    local n = lanes(t)
    if op === :two
        return LValue(t, UInt64[two(s.how, a[1].lanes[i], a[2].lanes[i], t.bits) for i in 1:n], nothing)
    elseif op === :icmp
        a[1].ptr === nothing || no_llvm("pointers compared")
        return LValue(t, UInt64[compared(s.how, a[1].lanes[i], a[2].lanes[i], a[1].type.bits) for i in 1:n], nothing)
    elseif op === :fcmp
        local w = a[1].type.bits
        return LValue(t, UInt64[compared_floats(s.how, lane_float(a[1].lanes[i], w), lane_float(a[2].lanes[i], w)) for i in 1:n], nothing)
    elseif op === :fneg
        return LValue(t, UInt64[xor(u, UInt64(1) << (t.bits - 1)) for u in a[1].lanes], nothing)
    elseif op === :cast
        s.how === :bitcast && return recast(a[1], t)
        (s.how === :ptrtoint || s.how === :inttoptr) && no_llvm("an address as a number")
        return LValue(t, UInt64[cast(s.how, u, a[1].type.bits, t.bits) for u in a[1].lanes], nothing)
    elseif op === :select
        a[1].type.n == 0 && return a[1].lanes[1] == 1 ? a[2] : a[3]
        return LValue(t, UInt64[a[1].lanes[i] == 1 ? a[2].lanes[i] : a[3].lanes[i] for i in 1:n], nothing)
    elseif op === :insertelement
        local out = copy(a[1].lanes); out[Int(a[3].lanes[1])+1] = a[2].lanes[1]
        return LValue(t, out, nothing)
    elseif op === :extractelement
        return LValue(t, UInt64[a[1].lanes[Int(a[2].lanes[1])+1]], nothing)
    elseif op === :shufflevector
        local m = length(a[1].lanes)
        return LValue(t, UInt64[(local k = Int(a[3].lanes[i]); k < m ? a[1].lanes[k+1] : a[2].lanes[k-m+1]) for i in 1:n], nothing)
    elseif op === :carryless
        local low_, high, x, y = UInt64(0), UInt64(0), a[1].lanes[1], a[2].lanes[1]
        for i in 0:63
            (y >> i) & 1 == 1 || continue
            low_ = xor(low_, x << i); high = xor(high, x >> (64 - i))
        end
        return LValue(t, UInt64[low_, high], nothing)
    elseif op === :load
        return from_memory(a[1].ptr::PPtr, t)
    elseif op === :store
        to_memory!(a[2].ptr::PPtr, a[1])
        return LValue(t, UInt64[], nothing)
    end
    local p = a[1].ptr::PPtr                                  # getelementptr
    return LValue(LType(L_PTR, 64, 0), UInt64[0], PPtr(p.type, p.base, p.at + small_sign(a[2].lanes[1], a[2].type.bits) * cld(bits_of(t), 8)))
end
"The LLVM type a Julia type is passed as."
function llvm_type_of(@nospecialize(T))::LType
    T isa PData || no_llvm("an argument of a type not known")
    T.name === T_.Ptr && return LType(L_PTR, 64, 0)
    local w = bit_width(T)
    w > 0 && return LType((T.name.name === :Float64 || T.name.name === :Float32 || T.name.name === :Float16) ? L_FLOAT : L_INT, T.name.name === :Bool ? 8 : w, 0)
    if T.name.name === :Tuple && !isempty(T.params)        # NTuple{N,VecElement{E}}
        local E = T.params[1]
        E isa PData && E.name.name === :VecElement && return (local e = llvm_type_of(E.params[1]); LType(e.kind, e.bits, length(T.params)))
    end
    return no_llvm(string("an argument of type ", T.name.name))
end
function to_llvm(@nospecialize(x), @nospecialize(T))::LValue
    local t = llvm_type_of(T)
    x isa PPtr && return LValue(t, UInt64[0], x)
    local w = t.bits ÷ 8
    x isa PTuple && return LValue(t, UInt64[small_bits_of(y isa PObj ? y.f[1] : y) for y in x.v], nothing)
    return LValue(t, UInt64[small_bits_of(x)], nothing)
end
small_bits_of(@nospecialize(x))::UInt64 = prim_bits(x) % UInt64
function of_llvm(v::LValue, @nospecialize(T))
    T === T_.Nothing && return nothing
    local t = llvm_type_of(T)
    t.kind == L_PTR && return PPtr(T::PData, (v.ptr::PPtr).base, (v.ptr::PPtr).at)
    v.type.bits == 1 && t.bits == 8 && v.type.n == t.n && (v = LValue(t, v.lanes, nothing))
    local same = recast(v, t)
    t.n == 0 && return of_bits(T::PData, UInt128(same.lanes[1]))
    local E = (T::PData).params[1]::PData
    return PTuple(Any[PObj(E, Any[of_bits(E.params[1]::PData, UInt128(u))]) for u in same.lanes])
end
"`llvmcall(text, R, Tuple{…}, arguments…)`; `text` may be a module's with the name of its function."
function llvmcall(a::Vector{Any})
    local code = a[2] isa PTuple ? a[2].v[1] : a[2]
    code isa String || no_llvm("its text made as it runs")
    local args = a[5:end]; local ts = (a[4]::PData).params
    local read = get!(() -> read_llvm(code, length(args)), LLVM_READ, code)::LCode
    local had = LValue[to_llvm(args[i], ts[i]) for i in eachindex(args)]
    for s in read.steps
        local xs = LValue[(local v = o.value; v === nothing ? had[o.at] : v) for o in s.args]
        s.op === :ret && return isempty(xs) ? nothing : of_llvm(xs[1], a[3])
        push!(had, run_step(s, xs))
    end
    return nothing
end
