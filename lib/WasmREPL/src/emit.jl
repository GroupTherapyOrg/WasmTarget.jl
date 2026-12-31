# WebAssembly for the code Julia's compiler makes in the page. One pass over the statements, as V8's baseline compiler Liftoff makes code:
# a number is in a local of its function, any other value stays in the interpreter's frame, and a statement this file has no code for is
# left to the interpreter, alone, at its place. Gotos become blocks and loops by the tree of dominators (Ramsey, "Beyond Relooper", 2022).

const I32, I64, F32, F64 = 0x7f, 0x7e, 0x7d, 0x7c
"The local that holds a number, by its type's place in `PRIMS`; 0 where the frame holds it."
const HELD = UInt8[I32, I32, I32, I32, I32, I32, I32, I64, I64, 0, 0, 0, F32, F64, I32]
signed(k::Int)::Bool = k == 2 || k == 4 || k == 6 || k == 8
"What the frame does for a function: the name of each import, its parameters and its result."
const HELPERS = Tuple{Symbol,Vector{UInt8},Vector{UInt8}}[(:fast_step, [I32], []), (:fast_i32, [I32], [I32]), (:fast_i64, [I32], [I64]), (:fast_f32, [I32], [F32]), (:fast_f64, [I32], [F64]),
    (:fast_put_i32, [I32, I32, I32], []), (:fast_put_i64, [I32, I32, I64], []), (:fast_put_f32, [I32, F32], []), (:fast_put_f64, [I32, F64], []), (:fast_test, [I32], [I32]),
    (:fast_phi, [I32, I32], []), (:fast_merge, [I32], []), (:fast_return, [I32], []), (:fast_return_i32, [I32, I32], []), (:fast_return_i64, [I32, I64], []), (:fast_return_f32, [F32], []),
    (:fast_return_f64, [F64], []), (:fast_field_i32, [I32, I32], [I32]), (:fast_field_i64, [I32, I32], [I64]), (:fast_field_f64, [I32, I32], [F64]), (:fast_size, [I32, I32], [I64]),
    (:fast_offset, [I32], [I32]),
    (:fast_part_i32, [I32, I32], []), (:fast_part_i64, [I32, I64], []), (:fast_part_f64, [F64], []), (:fast_pack, [I32, I32], []),
    (:fast_overflows, [I64, I64], [I32]), (:fast_load, [I32, I32, I64], []), (:fast_store, [I32, I64, I32], []), (:fast_part, [I32, I32, I32], []),
    (:fast_deep_i32, [I32], [I32]), (:fast_deep_i64, [I32], [I64]), (:fast_deep_f64, [I32], [F64])]
const H_STEP, H_I32, H_I64, H_F32, H_F64, H_PUT_I32, H_PUT_I64, H_PUT_F32, H_PUT_F64, H_TEST, H_PHI, H_MERGE, H_RETURN, H_RETURN_I32, H_RETURN_I64, H_RETURN_F32, H_RETURN_F64,
    H_FIELD_I32, H_FIELD_I64, H_FIELD_F64, H_SIZE, H_OFFSET,
    H_PART_I32, H_PART_I64, H_PART_F64, H_PACK, H_OVERFLOWS, H_LOAD, H_STORE, H_PART, H_DEEP_I32, H_DEEP_I64, H_DEEP_F64 = 0:32
# The arrays that hold a memory's numbers are of types every module has alike, so code made here reads and writes them itself: two more imports give
# them, and the types of the arrays and of those imports come after the helpers' and the function's own.
const N_IMPORTS = length(HELPERS) + 2
const T_WORDS, T_BYTES, T_CALLS = length(HELPERS) + 2, length(HELPERS) + 3, length(HELPERS) + 5
const MOST_DIRECT = 2000                                     # calls inside each other on the browser's stack, before the interpreter goes on with them

mutable struct Emitter
    const ops::Vector{Op}
    const kinds::Vector{Int}       # of each statement's value, its type's place in PRIMS where a local holds it
    const slots::Vector{Int}       # of each argument
    const places::Vector{Int}      # the locals of the statements
    const slot_places::Vector{Int}
    const how::Vector{Int}         # 0: the interpreter's, 1: code of its own, 2: either, as the numbers are, 3: none, for its users read past it, 4: a helper's, which leaves the value in the frame
    const asked::Vector{Bool}      # whether the frame must hold a statement's number too
    const out::Vector{UInt8}
    const first::Vector{Int}       # the blocks
    const last::Vector{Int}
    const next::Vector{Vector{Int}}
    const block_of::Vector{Int}
    const order::Vector{Int}       # a block's place in reverse postorder, 0 for one never reached
    const above::Vector{Int}       # its immediate dominator
    const entered::Vector{Int}     # how many blocks before it lead to it
    const loops::Vector{Bool}
    const types::Vector{Any}       # what inference says of each statement,
    const args::Vector{Any}        # and of each argument
    const past::Vector{Tuple{Int,Int}}      # for a read or write of an array: what the frame holds the array or its memory by, and the statement whose second operand is the place
    const me::Union{Nothing,PSpec} # what the code is of
    const calls::Vector{Vector{UInt8}}      # the types of the functions called directly: the kinds of the arguments and of the result
    framed::Bool                   # whether the code reads the frame
    const parts::Vector{Vector{Int}}        # the kinds of the numbers a statement's value is made of, where each is in a local of its own,
    const part_places::Vector{Int}          # the first of those locals,
    const slot_parts::Vector{Vector{Int}}   # and those of each argument
    const slot_part_places::Vector{Int}
    const views::Vector{Int}       # the arrays whose numbers the code reads and writes itself, each by what the frame holds it by,
    const view_bytes::Vector{Bool} # whether they are bytes,
    const view_reads::Vector{Bool} # and are read or written at all,
    const view_sizes::Vector{Int}  # how many of its sizes are read,
    const view_places::Vector{Int} # and the first of its locals: whether the others hold, the numbers, the offset less one, the sizes
    calling::Bool                  # whether it calls another function, or itself, with no frame between them
    const around::Vector{Int}      # what the code is inside of, the innermost last: a block that ends before `b` (b), the loop of `b` (-b), an `if` (0)
    const whole::Any               # of a function that keeps objects too, what build/whole.jl writes it by; or nothing
end

# ---- bytes --------------------------------------------------------------------------------------------------------------------------

byte!(e::Emitter, b::UInt8)::Nothing = (push!(e.out, b); nothing)
function unsigned!(out::Vector{UInt8}, n::Int)::Nothing
    while n >= 128; push!(out, (n & 127) % UInt8 | 0x80); n >>= 7; end
    push!(out, n % UInt8)
    return nothing
end
function signed!(out::Vector{UInt8}, n::Int64)::Nothing
    while !(-64 <= n < 64); push!(out, (n & 127) % UInt8 | 0x80); n >>= 7; end
    push!(out, (n & 127) % UInt8)
    return nothing
end
index!(e::Emitter, code::UInt8, n::Int)::Nothing = (push!(e.out, code); unsigned!(e.out, n))
i32!(e::Emitter, n::Int)::Nothing = (push!(e.out, 0x41); signed!(e.out, n))
i64!(e::Emitter, n::Int64)::Nothing = (push!(e.out, 0x42); signed!(e.out, n))
help!(e::Emitter, h::Int)::Nothing = index!(e, 0x10, h)
of_two(k::Int, narrow::UInt8, wide::UInt8)::UInt8 = HELD[k] == I64 || HELD[k] == F64 ? wide : narrow

# ---- numbers -------------------------------------------------------------------------------------------------------------------------

"The place in `PRIMS` of a type that inference gave a value, where a local can hold it."
function local_kind(@nospecialize(t))::Int
    local k = t isa PData ? code_of(t) : t isa PObj && t.type.name.name === :Const ? prim_code(t.f[1]) : 0
    return k > 0 && HELD[k] != 0 ? k : 0
end
function kind_of(e::Emitter, o::Op)::Int
    o.code == O_SSA && return e.kinds[o.a]
    o.code == O_SLOT && return e.slots[o.a]
    o.code == O_CONST || return 0
    o.a == 1 && return 1                                     # (whether bounds are checked: they are)
    local k = prim_code(o.x)
    return k > 0 && HELD[k] != 0 ? k : 0
end
function number!(e::Emitter, o::Op)::Nothing
    o.code == O_SSA && return index!(e, 0x20, e.places[o.a])
    o.code == O_SLOT && return index!(e, 0x20, e.slot_places[o.a])
    return constant!(e, o.a == 1 ? 1 : prim_code(o.x), o.a == 1 ? UInt128(1) : prim_bits(o.x))
end
function constant!(e::Emitter, k::Int, u::UInt128)::Nothing
    local w = HELD[k]
    if w == I64
        i64!(e, (u % UInt64) % Int64)
    elseif w == I32
        i32!(e, signed(k) ? sign(u, WIDTHS[k]) % Int : Int((u % UInt32) % Int32))
    else
        byte!(e, w == F64 ? 0x44 : 0x43)
        for i in 0:(w == F64 ? 7 : 3); byte!(e, (u >> (8i)) % UInt8); end
    end
    return nothing
end
"Bring a result back to the form its type is held in: a signed number narrower than its local by its sign, any other by zeros."
function form!(e::Emitter, k::Int)::Nothing
    if k == 1; i32!(e, 1); byte!(e, 0x71)
    elseif k == 2; byte!(e, 0xc0)
    elseif k == 3; i32!(e, 255); byte!(e, 0x71)
    elseif k == 4; byte!(e, 0xc1)
    elseif k == 5; i32!(e, 65535); byte!(e, 0x71)
    end
    return nothing
end
by_sign!(e::Emitter, o::Op, k::Int)::Nothing = (number!(e, o); k == 3 ? byte!(e, 0xc0) : k == 5 ? byte!(e, 0xc1) : nothing)
by_zeros!(e::Emitter, o::Op, k::Int)::Nothing = (number!(e, o); k == 2 ? form!(e, 3) : k == 4 ? form!(e, 5) : nothing)
is_integer(k::Int)::Bool = k > 0 && (HELD[k] == I32 || HELD[k] == I64)
is_float(k::Int)::Bool = k == 13 || k == 14

"The code of an intrinsic on numbers held in locals, its result left on the stack: 0 where there is none, 2 where some numbers are the interpreter's."
function intrinsic!(e::Emitter, i::Int, c::Int, a::Vector{Op}, k::Int)::Int
    k == 0 && return 0
    local n = length(a) - 1
    if c == 0 || 51 <= c <= 59
        n == 2 || return 0
        return converted!(e, c, a[3], kind_of(e, a[3]), k)
    end
    local x = a[2]; local p = kind_of(e, x)
    p == 0 && return 0
    local y = n > 1 ? a[3] : x; local q = n > 1 ? kind_of(e, y) : p
    q == 0 && return 0
    if is_float(p)
        local z = n > 2 ? a[4] : x
        return p == q && kind_of(e, z) == p ? float!(e, c, x, y, z, p) : 0
    end
    44 <= c <= 46 && return is_integer(q) ? shift!(e, c, x, y, p, q) : 0
    is_integer(q) && WIDTHS[p] == WIDTHS[q] && HELD[p] == HELD[q] || return 0
    if c == 2 || c == 3 || c == 4 || 40 <= c <= 42
        number!(e, x); number!(e, y)
        byte!(e, c == 2 ? of_two(p, 0x6a, 0x7c) : c == 3 ? of_two(p, 0x6b, 0x7d) : c == 4 ? of_two(p, 0x6c, 0x7e) : c == 40 ? of_two(p, 0x71, 0x83) : c == 41 ? of_two(p, 0x72, 0x84) : of_two(p, 0x73, 0x85))
        form!(e, p)
    elseif c == 1
        constant!(e, p, UInt128(0)); number!(e, x); byte!(e, of_two(p, 0x6b, 0x7d)); form!(e, p)
    elseif c == 43
        number!(e, x)
        HELD[p] == I64 ? i64!(e, -1) : i32!(e, p == 1 ? 1 : -1)
        byte!(e, of_two(p, 0x73, 0x85)); form!(e, p)
    elseif c == 25 || c == 26
        p == q || return 0
        number!(e, x); number!(e, y); byte!(e, c == 25 ? of_two(p, 0x46, 0x51) : of_two(p, 0x47, 0x52))
    elseif c == 27 || c == 29
        p == 1 && return 0
        by_sign!(e, x, p); by_sign!(e, y, q); byte!(e, c == 27 ? of_two(p, 0x48, 0x53) : of_two(p, 0x4c, 0x57))
    elseif c == 28 || c == 30
        by_zeros!(e, x, p); by_zeros!(e, y, q); byte!(e, c == 28 ? of_two(p, 0x49, 0x54) : of_two(p, 0x4d, 0x58))
    elseif c == 48 && p != 1
        by_zeros!(e, x, p); byte!(e, of_two(p, 0x69, 0x7b))
    elseif c == 49 && p != 1
        by_zeros!(e, x, p); byte!(e, of_two(p, 0x67, 0x79))
        HELD[p] == I32 && WIDTHS[p] < 32 && (i32!(e, 32 - WIDTHS[p]); byte!(e, 0x6b))
    elseif c == 50 && p != 1
        by_zeros!(e, x, p)
        HELD[p] == I32 && WIDTHS[p] < 32 && (i32!(e, 1 << WIDTHS[p]); byte!(e, 0x72))
        byte!(e, of_two(p, 0x68, 0x7a))
    elseif c == 72 && signed(p)
        local s = WIDTHS[HELD[p] == I64 ? 8 : 6] - 1
        number!(e, x)
        for r in 1:2
            number!(e, y); HELD[p] == I64 ? i64!(e, s) : i32!(e, s); byte!(e, of_two(p, 0x75, 0x87))
            byte!(e, r == 1 ? of_two(p, 0x73, 0x85) : of_two(p, 0x6b, 0x7d))
        end
        form!(e, p)
    elseif 5 <= c <= 8 || 66 <= c <= 69
        return divided!(e, i, 5 <= c <= 8 ? c : c - 61, x, y, p, q)
    else
        return 0
    end
    return 1
end
"Division: by zero, and of the least number by -1, is the interpreter's, which throws."
function divided!(e::Emitter, i::Int, c::Int, x::Op, y::Op, p::Int, q::Int)::Int
    p == 1 && return 0
    local by_signs = c == 5 || c == 7
    local safe = y.code == O_CONST && prim_bits(y.x) != 0 && !(by_signs && low(prim_bits(y.x), WIDTHS[q]) == low(~UInt128(0), WIDTHS[q]))
    if !safe
        # (the divisor as a number without a sign, and one more: -1 becomes 0, 0 becomes 1)
        number!(e, y); byte!(e, of_two(q, 0x45, 0x50))
        if by_signs
            number!(e, y); constant!(e, q, low(~UInt128(0), WIDTHS[q])); byte!(e, of_two(q, 0x46, 0x51)); byte!(e, 0x72)
        end
        byte!(e, 0x04); byte!(e, HELD[p])
        i32!(e, i); help!(e, H_STEP); fetch!(e, i, p)
        byte!(e, 0x05)
    end
    by_signs ? (by_sign!(e, x, p); by_sign!(e, y, q)) : (by_zeros!(e, x, p); by_zeros!(e, y, q))
    byte!(e, c == 5 ? of_two(p, 0x6d, 0x7f) : c == 6 ? of_two(p, 0x6e, 0x80) : c == 7 ? of_two(p, 0x6f, 0x81) : of_two(p, 0x70, 0x82))
    form!(e, p)
    safe || byte!(e, 0x0b)
    return safe ? 1 : 2
end
"Shifts, by any number: all bits are gone, or all are the sign, past the number's width."
function shift!(e::Emitter, c::Int, x::Op, y::Op, p::Int, q::Int)::Int
    p == 1 && return 0
    local w = WIDTHS[p]; local wide = HELD[p] == I64
    local code = c == 44 ? of_two(p, 0x74, 0x86) : c == 45 ? of_two(p, 0x76, 0x88) : of_two(p, 0x75, 0x87)
    if y.code == O_CONST
        local n = y.a == 1 ? UInt128(1) : low(prim_bits(y.x), WIDTHS[q])
        n >= w && c != 46 && (constant!(e, p, UInt128(0)); return 1)
        c == 46 ? by_sign!(e, x, p) : by_zeros!(e, x, p)
        local by = Int(min(n, UInt128(w - 1)))
        wide ? i64!(e, by) : i32!(e, by)
        byte!(e, code); form!(e, p)
        return 1
    end
    c == 46 ? by_sign!(e, x, p) : by_zeros!(e, x, p)
    by_zeros!(e, y, q)
    if c == 46                                               # by the width less one at most
        HELD[q] == I64 ? i64!(e, w - 1) : i32!(e, w - 1)
        below!(e, y, q, w); byte!(e, 0x1b)
    end
    wide && HELD[q] == I32 ? byte!(e, 0xad) : !wide && HELD[q] == I64 && byte!(e, 0xa7)
    byte!(e, code); form!(e, p)
    c == 46 || (constant!(e, p, UInt128(0)); below!(e, y, q, w); byte!(e, 0x1b))
    return 1
end
below!(e::Emitter, y::Op, q::Int, w::Int)::Nothing = (by_zeros!(e, y, q); HELD[q] == I64 ? i64!(e, w) : i32!(e, w); byte!(e, of_two(q, 0x49, 0x54)))
function float!(e::Emitter, c::Int, x::Op, y::Op, z::Op, p::Int)::Int
    c == 18 ? (c = 9) : 19 <= c <= 24 ? (c -= 9) : 35 <= c <= 38 ? (c -= 4) : c == 78 && (c = 77)      # (the fast ones, as exact ones)
    if c == 17
        number!(e, x); number!(e, y); byte!(e, of_two(p, 0x94, 0xa2)); number!(e, z); byte!(e, of_two(p, 0x92, 0xa0))
        return 1
    end
    local code = c == 10 ? of_two(p, 0x92, 0xa0) : c == 11 ? of_two(p, 0x93, 0xa1) : c == 12 ? of_two(p, 0x94, 0xa2) : c == 13 ? of_two(p, 0x95, 0xa3) : c == 14 ? of_two(p, 0x96, 0xa4) :
        c == 15 ? of_two(p, 0x97, 0xa5) : c == 71 ? of_two(p, 0x98, 0xa6) : c == 31 ? of_two(p, 0x5b, 0x61) : c == 32 ? of_two(p, 0x5c, 0x62) : c == 33 ? of_two(p, 0x5d, 0x63) :
        c == 34 ? of_two(p, 0x5f, 0x65) : 0x00
    if code != 0
        number!(e, x); number!(e, y); byte!(e, code)
        return 1
    end
    code = c == 9 ? of_two(p, 0x8c, 0x9a) : c == 70 ? of_two(p, 0x8b, 0x99) : c == 73 ? of_two(p, 0x8d, 0x9b) : c == 74 ? of_two(p, 0x8e, 0x9c) : c == 75 ? of_two(p, 0x8f, 0x9d) :
        c == 76 ? of_two(p, 0x90, 0x9e) : c == 77 ? of_two(p, 0x91, 0x9f) : 0x00
    code == 0 && return 0
    number!(e, x); byte!(e, code)
    return 1
end
"A number of one type from that of another (`T` is the result's own)."
function converted!(e::Emitter, c::Int, x::Op, p::Int, k::Int)::Int
    p == 0 && return 0
    local from, to = HELD[p], HELD[k]
    if c == 0
        WIDTHS[p] == WIDTHS[k] || return 0
        number!(e, x)
        from == to || byte!(e, to == F64 ? 0xbf : to == F32 ? 0xbe : to == I64 ? 0xbd : 0xbc)
        is_integer(k) && form!(e, k)
    elseif 51 <= c <= 53
        is_integer(p) && is_integer(k) || return 0
        c == 51 && p == 1 && return 0
        c == 51 ? by_sign!(e, x, p) : by_zeros!(e, x, p)
        from == I32 && to == I64 ? byte!(e, c == 51 ? 0xac : 0xad) : from == I64 && to == I32 && byte!(e, 0xa7)
        form!(e, k)
    elseif c == 54 || c == 55
        is_float(p) && is_integer(k) && k != 1 || return 0
        number!(e, x)
        byte!(e, 0xfc); byte!(e, (to == I64 ? 0x04 : 0x00) + (from == F64 ? 0x02 : 0x00) + (c == 54 ? 0x01 : 0x00))
        form!(e, k)
    elseif c == 56 || c == 57
        is_integer(p) && is_float(k) || return 0
        c == 57 && p == 1 && return 0
        c == 57 ? by_sign!(e, x, p) : by_zeros!(e, x, p)
        byte!(e, (to == F64 ? 0xb7 : 0xb2) + (from == I64 ? 0x02 : 0x00) + (c == 56 ? 0x01 : 0x00))
    else
        is_float(p) && is_float(k) && p != k || return 0
        number!(e, x); byte!(e, k == 13 ? 0xb6 : 0xbb)
    end
    return 1
end

# ---- statements -----------------------------------------------------------------------------------------------------------------------

"The number the frame holds for a statement, or for an argument where `i` is below 0."
fetch!(e::Emitter, i::Int, k::Int)::Nothing = (i32!(e, i); help!(e, HELD[k] == I32 ? H_I32 : HELD[k] == I64 ? H_I64 : HELD[k] == F32 ? H_F32 : H_F64))
function keep!(e::Emitter, i::Int)::Nothing
    local k = e.kinds[i]; local w = HELD[k]
    i32!(e, i)
    w == I32 || w == I64 ? i32!(e, k) : nothing
    index!(e, 0x20, e.places[i])
    return help!(e, w == I32 ? H_PUT_I32 : w == I64 ? H_PUT_I64 : w == F32 ? H_PUT_F32 : H_PUT_F64)
end
"The code that leaves a statement's number on the stack, and how it does (`Emitter.how`)."
function own_code!(e::Emitter, i::Int)::Int
    local o = e.ops[i]; local k = e.kinds[i]
    !isempty(e.parts[i]) && makes_parts(e, i, e.parts[i]) && return 1
    k == 0 && return held_code!(e, i)
    if o.code == O_SSA || o.code == O_SLOT || o.code == O_CONST
        kind_of(e, o) == k || return 0
        number!(e, o)
        return 1
    end
    o.code == O_INVOKE && return called!(e, i, e.framed ? UInt8[] : own_kinds(e))
    o.code == O_CALL || return 0
    local f = callee(o.args[1])
    f isa PIntrinsic && return intrinsic!(e, i, f.code, o.args, k)
    f isa PBuiltin || return 0
    if f.name === :(===) && length(o.args) == 3
        local p = kind_of(e, o.args[2])
        p > 0 && p == kind_of(e, o.args[3]) || return 0
        for j in 2:3; number!(e, o.args[j]); is_float(p) && byte!(e, of_two(p, 0xbc, 0xbd)); end
        byte!(e, of_two(p, 0x46, 0x51))
        return 1
    elseif f.name === :ifelse && length(o.args) == 4
        kind_of(e, o.args[2]) == 1 && kind_of(e, o.args[3]) == k && kind_of(e, o.args[4]) == k || return 0
        number!(e, o.args[3]); number!(e, o.args[4]); number!(e, o.args[2]); byte!(e, 0x1b)
        return 1
    end
    return f.name in (:getfield, :memoryrefget, :memoryrefset!) ? reached!(e, i, f.name) : 0
end
"The kinds of the numbers the function takes and gives, where all are numbers."
function own_kinds(e::Emitter)::Vector{UInt8}
    local none = UInt8[]
    (e.me === nothing || e.slots[1] != 0) && return none
    local ks = UInt8[]
    for i in 2:length(e.slots); isempty(e.slot_parts[i]) ? push!(ks, e.slots[i] % UInt8) : for k in e.slot_parts[i]; push!(ks, k % UInt8); end; end
    local r = 0
    for o in e.ops
        o.code == O_RETURN || continue
        local k = kind_of(e, o.args[1])
        k == 0 || r != 0 && r != k ? (return none) : (r = k)
    end
    push!(ks, r % UInt8)
    return 0x00 in ks || 0x0d in ks ? none : ks
end
"The interpreter reads these from the frame."
function ask!(e::Emitter, o::Op)::Nothing
    o.code == O_SSA && e.kinds[o.a] > 0 && (e.asked[o.a] = true)
    for a in o.args; ask!(e, a); end
    return nothing
end
function statement!(e::Emitter, i::Int)::Nothing
    local k = e.kinds[i]
    e.how[i] == 3 && return nothing
    local ps = e.parts[i]
    if !isempty(ps) && e.how[i] == 1
        make_parts!(e, i)
        for j in reverse(eachindex(ps)); index!(e, 0x21, e.part_places[i] + j - 1); end
        return nothing
    end
    if e.how[i] == 0
        pack!(e, e.ops[i])
        i32!(e, i); help!(e, H_STEP)
        k > 0 && (fetch!(e, i, k); index!(e, 0x21, e.places[i]))
        load_parts!(e, i)
        return changed!(e, harmless(e.ops[i]) ? i : 0)
    end
    own_code!(e, i)
    e.how[i] == 4 && (load_parts!(e, i); return changed!(e, i))
    index!(e, 0x21, e.places[i])
    e.asked[i] && keep!(e, i)
    return nothing
end

# ---- values made of numbers -----------------------------------------------------------------------------------------------------------------

# A complex number, a pair, a range: an immutable value that is nothing but a few numbers is kept as those numbers, each in a local (LLVM's scalar
# replacement of aggregates, which Julia leaves to it for what a loop carries on). The interpreter gets the value itself where it reads one.

"The type of a statement's value, by what inference knows of it."
wide(@nospecialize(t)) = t isa PObj && t.type.name.name === :PartialStruct ? t.f[1] : t
"The kinds of the numbers that all values of a type are made of; none where there is more to them, or where a local holds the value itself."
function split_kinds(@nospecialize(t_))::Vector{Int}
    local none = Int[]; local t = wide(t_)
    t isa PData && code_of(t) == 0 && is_bits(t) && bit_width(t) == 0 || return none
    local ts = field_types(t)
    1 <= length(ts) <= 8 || return none
    local ks = Int[]
    for f in ts
        local k = local_kind(f)
        k > 0 && k != 13 || return none
        push!(ks, k)
    end
    return ks
end
parts_of(e::Emitter, o::Op)::Vector{Int} = o.code == O_SSA ? e.parts[o.a] : o.code == O_SLOT ? e.slot_parts[o.a] : o.code == O_CONST && o.a <= 0 && (o.x isa PObj || o.x isa PTuple) ? split_kinds(type_of(o.x)) : Int[]
"Whether the statement makes such a value of numbers."
function makes_parts(e::Emitter, i::Int, ks::Vector{Int})::Bool
    local o = e.ops[i]
    checked(e, o) == 0 || return true
    local first = o.code == O_NEW ? 2 : builtin_of(o) === :tuple ? 2 : 0
    first > 0 && length(o.args) == length(ks) + 1 || return false
    o.code == O_NEW && callee(o.args[1]) !== wide(e.types[i]) && return false
    for (j, k) in enumerate(ks); kind_of(e, o.args[j+1]) == k || return false; end
    return true
end
"An arithmetic that tells whether its result left the type's range (`checked_sadd_int` and its like), by its number; 0 for any other."
function checked(e::Emitter, o::Op)::Int
    o.code == O_CALL && length(o.args) == 3 || return 0
    local f = callee(o.args[1])
    f isa PIntrinsic && 60 <= f.code <= 64 || return 0
    local k = kind_of(e, o.args[2])
    return k == kind_of(e, o.args[3]) && 6 <= k <= 9 && (f.code != 64 || k == 8) ? f.code : 0
end
"The numbers such a statement makes, all on the stack."
function make_parts!(e::Emitter, i::Int)::Nothing
    local o = e.ops[i]; local c = checked(e, o)
    if c == 0
        for j in 2:length(o.args); number!(e, o.args[j]); end
        return nothing
    end
    local x, y = o.args[2], o.args[3]; local k = kind_of(e, x)
    local code = c == 60 || c == 61 ? of_two(k, 0x6a, 0x7c) : c == 64 ? of_two(k, 0x6c, 0x7e) : of_two(k, 0x6b, 0x7d)
    local result() = (number!(e, x); number!(e, y); byte!(e, code))
    result()
    if c == 60 || c == 62                                    # the sign is wrong (Hacker's Delight, 2-13)
        number!(e, x); c == 60 ? result() : number!(e, y); byte!(e, of_two(k, 0x73, 0x85))
        c == 60 ? number!(e, y) : number!(e, x); result(); byte!(e, of_two(k, 0x73, 0x85))
        byte!(e, of_two(k, 0x71, 0x83)); constant!(e, k, UInt128(0)); byte!(e, of_two(k, 0x48, 0x53))
    elseif c == 61
        result(); number!(e, x); byte!(e, of_two(k, 0x49, 0x54))
    elseif c == 63
        number!(e, x); number!(e, y); byte!(e, of_two(k, 0x49, 0x54))
    else                                                     # two numbers of 32 bits have a product of 64
        for z in (x, y); number!(e, z); i64!(e, 2^31); byte!(e, 0x7c); end
        byte!(e, 0x84); i64!(e, 32); byte!(e, 0x88); byte!(e, 0x50)
        byte!(e, 0x04); byte!(e, I32); i32!(e, 0); byte!(e, 0x05); number!(e, x); number!(e, y); help!(e, H_OVERFLOWS); byte!(e, 0x0b)
    end
    return nothing
end
"The number `j` of such a value, on the stack."
function part!(e::Emitter, o::Op, j::Int, k::Int)::Nothing
    o.code == O_SSA && return index!(e, 0x20, e.part_places[o.a] + j - 1)
    o.code == O_SLOT && return index!(e, 0x20, e.slot_part_places[o.a] + j - 1)
    return constant!(e, k, prim_bits(o.x isa PTuple ? o.x.v[j] : (o.x::PObj).f[j]))
end
"Which values are kept in parts: those of the arguments and statements of which a part is read, and those that loops and branches carry of them."
function find_parts!(e::Emitter)::Nothing
    local n = length(e.ops)
    for i in 1:n; ends_block(e.ops[i].code) || append!(e.parts[i], split_kinds(e.types[i])); end
    for i in 2:length(e.args); append!(e.slot_parts[i], split_kinds(e.args[i])); end
    local again = true
    while again
        again = false
        for i in 1:n
            local o = e.ops[i]
            o.code == O_PHI && !isempty(e.parts[i]) || continue
            for v in o.args
                v.code == O_REFUSED || parts_of(e, v) == e.parts[i] || (empty!(e.parts[i]); again = true; break)
            end
        end
    end
    local read = fill(false, n); local slot_read = fill(!e.framed, length(e.args))
    local mark(o::Op) = (o.code == O_SSA ? (read[o.a] = true) : o.code == O_SLOT && (slot_read[o.a] = true); nothing)
    for i in 1:n
        local o = e.ops[i]
        if o.code == O_PHI
            isempty(e.parts[i]) || foreach(mark, o.args)
        elseif builtin_of(o) === :getfield
            mark(o.args[2])
        elseif o.code == O_INVOKE
            foreach(mark, o.args)
        end
    end
    for i in 1:n; read[i] || empty!(e.parts[i]); end
    for i in eachindex(slot_read); slot_read[i] || empty!(e.slot_parts[i]); end
    return nothing
end
"Give the frame the values the interpreter reads there that are only in parts."
function pack!(e::Emitter, o::Op)::Nothing
    if o.code == O_SSA && !isempty(e.parts[o.a]) && (e.ops[o.a].code == O_PHI || e.how[o.a] == 1)
        e.framed = true
        for (j, k) in enumerate(e.parts[o.a])
            HELD[k] == F64 || i32!(e, k)
            part!(e, o, j, k); help!(e, HELD[k] == I32 ? H_PART_I32 : HELD[k] == I64 ? H_PART_I64 : H_PART_F64)
        end
        local T = wide(e.types[o.a])::PData
        local t = findfirst(x -> x === T, PACKED)
        t === nothing && (push!(PACKED, T); t = length(PACKED))
        i32!(e, o.a); i32!(e, t); help!(e, H_PACK)
    end
    for a in o.args; pack!(e, a); end
    return nothing
end
"The types whose values are put together again."
const PACKED = Any[]
load_parts!(e::Emitter, i::Int)::Nothing = (for (j, p) in enumerate(e.parts[i]); field!(e, i, j, p); index!(e, 0x21, e.part_places[i] + j - 1); end; nothing)
field!(e::Emitter, i::Int, j::Int, k::Int)::Nothing = (i32!(e, i); i32!(e, j); help!(e, HELD[k] == I32 ? H_FIELD_I32 : HELD[k] == I64 ? H_FIELD_I64 : H_FIELD_F64))

# ---- arrays, fields and calls ------------------------------------------------------------------------------------------------------------

type_at(e::Emitter, o::Op) = o.code == O_SSA ? e.types[o.a] : o.code == O_SLOT ? e.args[o.a] : nothing
"What the frame holds a value by: its statement's number, or an argument's below 0; 0 for what is no such value."
held_by(e::Emitter, o::Op)::Int = o.code == O_SSA && e.kinds[o.a] == 0 ? o.a : o.code == O_SLOT && e.slots[o.a] == 0 ? -o.a : 0
builtin_of(o::Op)::Symbol = o.code == O_CALL ? (local f = callee(o.args[1]); f isa PBuiltin ? f.name : :none) : :none
is_named(o::Op, n::Symbol)::Bool = o.code == O_CONST && o.a <= 0 && o.x === n
unchecked(o::Op)::Bool = o.code == O_CONST && o.a <= 0 && o.x === false
"A read of an array's memory or size, by the array; 0 for any other statement."
array_field(e::Emitter, i::Int, n::Symbol)::Int = (local o = e.ops[i]; local T = length(o.args) > 1 ? type_at(e, o.args[2]) : nothing;
    builtin_of(o) === :getfield && T isa PData && T.name === T_.Array && is_named(o.args[3], n) ? held_by(e, o.args[2]) : 0)
"Whether a statement leaves every array's memory and size as they are."
function harmless(o::Op)::Bool
    (o.code == O_CONST || o.code == O_SSA || o.code == O_SLOT || o.code == O_PHI || o.code == O_GLOBAL) && return true
    o.code == O_CALL || return false
    local f = callee(o.args[1])
    return f isa PIntrinsic || f isa PBuiltin && f.name in (:getfield, :memoryrefnew, :memoryrefget, :memoryrefset!, :(===), :isa, :tuple, :ifelse)
end
"Whether what statement `j` read of an array still holds at `i`: both are of one block, and nothing between them changes an array."
function still(e::Emitter, j::Int, i::Int)::Bool
    e.block_of[j] == e.block_of[i] || return false
    for k in j+1:i-1; harmless(e.ops[k]) || return false; end
    return true
end
function count_uses!(uses::Vector{Int}, o::Op)::Nothing
    o.code == O_SSA && (uses[o.a] += 1)
    for a in o.args; count_uses!(uses, a); end
    return nothing
end
"Find the reads and writes that need no `MemoryRef` made, and the statements nothing else reads."
function read_past!(e::Emitter)::Nothing
    local n = length(e.ops)
    local uses = zeros(Int, n)
    for o in e.ops; count_uses!(uses, o); end
    local spared = zeros(Int, n)
    for i in 1:n
        local o = e.ops[i]; local f = builtin_of(o)
        if f === :getfield
            local t = o.args[2]
            t.code == O_SSA && o.args[3].code == O_CONST && o.args[3].x isa Int || continue
            local by = array_field(e, t.a, :size)
            by != 0 && e.kinds[i] == 8 && still(e, t.a, i) || continue
            e.past[i] = (by, 0); spared[t.a] += 1
        elseif f === :memoryrefget || f === :memoryrefset!
            local at = f === :memoryrefget ? 3 : 4
            local r = o.args[2]
            length(o.args) == at + 1 && r.code == O_SSA && is_named(o.args[at], :not_atomic) && unchecked(o.args[at+1]) || continue
            local k = f === :memoryrefget ? e.kinds[i] : kind_of(e, o.args[3])
            local T = e.types[r.a]
            T isa PData && T.name === T_.MemoryRef || continue
            if k == 0 || k != e.kinds[i]                     # a value the frame holds: read into it, or out of it with nothing left behind
                e.kinds[i] == 0 && k == 0 && (f === :memoryrefget || uses[i] == 0 && (e.whole !== nothing || held_by(e, o.args[3]) != 0)) || continue
            else
                T.params[2] === PRIM_OF(k) || continue
            end
            local m = e.ops[r.a]
            builtin_of(m) === :memoryrefnew && length(m.args) == 4 && unchecked(m.args[4]) && kind_of(e, m.args[3]) == 8 || continue
            local base = m.args[2]
            local by = base.code == O_SSA && still(e, base.a, i) ? array_field(e, base.a, :ref) : 0
            if by == 0
                by = held_by(e, base)
                by == 0 && continue
            end
            e.past[i] = (by, r.a); spared[r.a] += 1
        end
    end
    for i in 1:n; e.kinds[i] == 0 && uses[i] == 0 && e.ops[i].code == O_CONST && (e.how[i] = 3); end
    for i in n:-1:1
        e.kinds[i] == 0 && spared[i] > 0 && spared[i] == uses[i] || continue
        e.how[i] = 3
        builtin_of(e.ops[i]) === :memoryrefnew || continue
        local base = e.ops[i].args[2]                        # its users read past the array's memory too, where each could
        base.code == O_SSA || continue
        local all_past = true
        for j in 1:n; e.past[j][2] == i && e.past[j][1] == base.a && (all_past = false); end
        all_past && (spared[base.a] += 1)
    end
    return nothing
end
PRIM_OF(k::Int) = T_.prims[k]
"The code of a read or write of a value the frame holds: an array's element, or a field of a record. 0 where there is none."
function held_code!(e::Emitter, i::Int)::Int
    local o = e.ops[i]; local f = builtin_of(o)
    if f === :getfield
        local T = wide(type_at(e, o.args[2])); local by = held_by(e, o.args[2]); local name = o.args[3].x
        by != 0 && isempty(parts_of(e, o.args[2])) && T isa PData && o.args[3].code == O_CONST && o.args[3].a == 0 && concrete(T) || return 0
        (T.name === T_.MemoryRef || T.name === T_.Memory || T.name === T_.Ptr || T.name === NAMES.NamedTuple || T === T_.String || T === T_.Symbol || T === T_.Module || T === T_.svec ||
            T === KINDS.DataType || T === KINDS.Union || T === KINDS.UnionAll || T.name.primitive > 0) && return 0
        local at = name isa Int ? name : name isa Symbol && T.name !== NAMES.Tuple ? field_at(T, name) : 0
        1 <= at <= length(field_types(T)) || return 0
        e.framed = true
        i32!(e, i); i32!(e, by); i32!(e, at); help!(e, H_PART)
        return 4
    end
    local by, m = e.past[i]
    by != 0 && m != 0 || return 0
    e.framed = true
    if f === :memoryrefget
        i32!(e, i); i32!(e, by); number!(e, e.ops[m].args[3]); help!(e, H_LOAD)
        return 4
    end
    pack!(e, o.args[3])
    i32!(e, by); number!(e, e.ops[m].args[3]); i32!(e, held_by(e, o.args[3])); help!(e, H_STORE)
    return 4
end
"The code of a read or write of an array, or of a number in a record, its result left on the stack; 0 where there is none."
function reached!(e::Emitter, i::Int, f::Symbol)::Int
    local o = e.ops[i]; local k = e.kinds[i]; local w = HELD[k]
    f === :getfield && w == F32 && return 0
    if f === :getfield
        e.past[i][1] != 0 && (e.framed = true; index!(e, 0x20, viewed!(e, e.past[i][1]) + 2 + o.args[3].x::Int); return 1)
        local T = wide(type_at(e, o.args[2])); local by = held_by(e, o.args[2])
        by != 0 && T isa PData && o.args[3].code == O_CONST && concrete(T) || return 0
        local name = o.args[3].x
        local at = name isa Int ? name : name isa Symbol && T.name !== NAMES.Tuple && T.name !== T_.MemoryRef && T.name !== T_.Memory && T.name !== T_.Ptr ? field_at(T, name) : 0
        1 <= at <= length(field_types(T)) && field_types(T)[at] === PRIM_OF(k) || return 0
        isempty(parts_of(e, o.args[2])) || (part!(e, o.args[2], at, k); return 1)
        name isa Symbol && T.name === NAMES.NamedTuple && return 0
        e.framed = true
        i32!(e, by); i32!(e, at); help!(e, w == I32 ? H_FIELD_I32 : w == I64 ? H_FIELD_I64 : H_FIELD_F64)
        return 1
    end
    local by, m = e.past[i]
    by == 0 && return 0
    e.framed = true
    local at = viewed!(e, by)
    index!(e, 0x20, at + 1)
    number!(e, e.ops[m].args[3]); byte!(e, 0xa7); index!(e, 0x20, at + 2); byte!(e, 0x6a)
    if f === :memoryrefget
        byte!(e, 0xfb)
        if k <= 3
            index!(e, k == 2 ? 0x0c : 0x0d, T_BYTES)
        else
            index!(e, 0x0b, T_WORDS)
            w == F64 ? byte!(e, 0xbf) : w == I64 || byte!(e, 0xa7)
            k == 4 ? byte!(e, 0xc1) : w == F32 && byte!(e, 0xbe)
        end
    else
        number!(e, o.args[3])
        if k > 3
            w == F32 && byte!(e, 0xbc)
            k == 4 && (i32!(e, 65535); byte!(e, 0x71))
            w == F64 ? byte!(e, 0xbd) : w == I64 || byte!(e, 0xad)
        end
        byte!(e, 0xfb); index!(e, 0x0e, k <= 3 ? T_BYTES : T_WORDS)
        number!(e, o.args[3])
    end
    return 1
end
"""See to it that the locals of an array hold what it is now, and tell the first of them. They are read again only after a statement that could
have changed an array (`changed!`): a loop that calls nothing reads them once."""
function viewed!(e::Emitter, by::Int)::Int
    local j = findfirst(==(by), e.views)::Int; local at = e.view_places[j]
    index!(e, 0x20, at); byte!(e, 0x45); byte!(e, 0x04); byte!(e, 0x40)
    if e.view_reads[j]
        i32!(e, by); index!(e, 0x10, length(HELPERS) + (e.view_bytes[j] ? 1 : 0)); index!(e, 0x21, at + 1)
        i32!(e, by); help!(e, H_OFFSET); index!(e, 0x21, at + 2)
    end
    for n in 1:e.view_sizes[j]; i32!(e, by); i32!(e, n); help!(e, H_SIZE); index!(e, 0x21, at + 2 + n); end
    i32!(e, 1); index!(e, 0x21, at); byte!(e, 0x0b)
    return at
end
"What the locals of arrays hold is no more: of the one the frame holds by `by`, or of all."
changed!(e::Emitter, by::Int)::Nothing = (for (j, b) in enumerate(e.views); by == 0 || b == by || continue; i32!(e, 0); index!(e, 0x21, e.view_places[j]); end; nothing)
"Find the arrays whose numbers or sizes are read and written where they are."
function find_views!(e::Emitter)::Nothing
    for (i, (by, m)) in enumerate(e.past)
        by != 0 && e.kinds[i] > 0 || continue
        local j = findfirst(==(by), e.views)
        j === nothing && (push!(e.views, by); push!(e.view_bytes, false); push!(e.view_reads, false); push!(e.view_sizes, 0); push!(e.view_places, 0); j = length(e.views))
        if m == 0; e.view_sizes[j] = max(e.view_sizes[j], e.ops[i].args[3].x::Int)
        else; e.view_reads[j] = true; e.view_bytes[j] = e.kinds[i] <= 3; end
    end
    return nothing
end
"""A call of a function on numbers from its like, with no frame between them: `PCode.direct` tells the kinds of the callee's arguments and result,
and its place in the table is the one after that of the function that runs on a frame."""
function called!(e::Emitter, i::Int, mine::Vector{UInt8})::Int
    local o = e.ops[i]; local s = o.x::PSpec
    local own = s === e.me
    local want = own ? mine : s.code isa PCode ? (s.code::PCode).direct : UInt8[]
    isempty(want) && return 0
    local ks = UInt8[]
    for j in 2:length(o.args)
        local ps = parts_of(e, o.args[j])
        isempty(ps) ? push!(ks, kind_of(e, o.args[j]) % UInt8) : for k in ps; push!(ks, k % UInt8); end
    end
    push!(ks, e.kinds[i] % UInt8)
    ks == want && !(0x00 in ks) || return 0
    for j in 2:length(o.args)
        local ps = parts_of(e, o.args[j])
        isempty(ps) ? number!(e, o.args[j]) : for (h, k) in enumerate(ps); part!(e, o.args[j], h, k); end
    end
    e.calling = true
    own && return (index!(e, 0x10, N_IMPORTS); 1)
    local t = findfirst(==(want), e.calls)
    t === nothing && (push!(e.calls, want); t = length(e.calls))
    i32!(e, (s.code::PCode).fast + 1); index!(e, 0x11, T_CALLS + t); byte!(e, 0x00)
    return 1
end

# ---- control ----------------------------------------------------------------------------------------------------------------------------

ends_block(c::Int)::Bool = c == O_GOTO || c == O_IFNOT || c == O_RETURN || c == O_REFUSED
function find_blocks!(e::Emitter)::Nothing
    local n = length(e.ops)
    local starts = fill(false, n + 1); starts[1] = true
    for (i, o) in enumerate(e.ops)
        (o.code == O_GOTO || o.code == O_IFNOT) && (starts[o.a] = true)
        o.code == O_ENTER && o.a > 0 && (starts[o.a] = true)
        ends_block(o.code) && (starts[i+1] = true)
    end
    for i in 1:n
        starts[i] && (push!(e.first, i); push!(e.last, i))
        e.last[end] = i
        push!(e.block_of, length(e.first))
    end
    for b in eachindex(e.first)
        local i = e.last[b]; local o = e.ops[i]
        local to = Int[]
        o.code == O_GOTO || o.code == O_RETURN || o.code == O_REFUSED || i < n && push!(to, e.block_of[i+1])
        (o.code == O_GOTO || o.code == O_IFNOT) && push!(to, e.block_of[o.a])
        push!(e.next, to)
        push!(e.order, 0); push!(e.above, 0); push!(e.entered, 0); push!(e.loops, false)
    end
    return nothing
end
"Reverse postorder, the dominators (Cooper, Harvey and Kennedy, 2001), and which blocks begin a loop. Whether every loop is entered at one place."
function find_order!(e::Emitter)::Bool
    local n = length(e.first)
    local done, stack, at = Int[], Int[1], Int[1]
    local seen = fill(false, n); seen[1] = true
    while !isempty(stack)
        local b = last(stack)
        if last(at) <= length(e.next[b])
            local to = e.next[b][last(at)]
            at[end] += 1
            seen[to] || (seen[to] = true; push!(stack, to); push!(at, 1))
        else
            push!(done, b); pop!(stack); pop!(at)
        end
    end
    reverse!(done)
    for (k, b) in enumerate(done); e.order[b] = k; end
    e.above[1] = 1
    local changed = true
    while changed
        changed = false
        for b in done, to in e.next[b]
            to == 1 && continue
            local had = e.above[to]
            local new = had == 0 ? b : meeting(e, had, b)
            new == had || (e.above[to] = new; changed = true)
        end
    end
    for b in done, to in e.next[b]
        if e.order[to] > e.order[b]
            e.entered[to] += 1
        else
            meeting(e, to, b) == to || return false
            e.loops[to] = true
        end
    end
    return true
end
function meeting(e::Emitter, a::Int, b::Int)::Int
    while a != b
        while e.order[a] > e.order[b]; a = e.above[a]; end
        while e.order[b] > e.order[a]; b = e.above[b]; end
    end
    return a
end
"The code of a block and of every block it dominates."
function tree!(e::Emitter, b::Int)::Nothing
    local after = Int[]                                      # those entered from more than one place, each behind a block of code that ends at it
    for d in eachindex(e.first)
        d != b && e.order[d] > 0 && e.above[d] == b && e.entered[d] > 1 && push!(after, d)
    end
    sort!(after; by = d -> -e.order[d])
    if e.loops[b]
        byte!(e, 0x03); byte!(e, 0x40); push!(e.around, -b)
    end
    for d in after; byte!(e, 0x02); byte!(e, 0x40); push!(e.around, d); end
    block!(e, b)
    for d in Iterators.reverse(after); byte!(e, 0x0b); pop!(e.around); tree!(e, d); end
    if e.loops[b]
        byte!(e, 0x0b); pop!(e.around)
    end
    return nothing
end
function block!(e::Emitter, b::Int)::Nothing
    local i, stop = e.first[b], e.last[b]
    while i <= stop
        local o = e.ops[i]
        if o.code == O_GOTO
            branch!(e, b, e.next[b][1])
            return nothing
        elseif o.code == O_IFNOT
            kind_of(e, o.args[1]) == 1 ? number!(e, o.args[1]) : (i32!(e, i); help!(e, H_TEST))
            byte!(e, 0x04); byte!(e, 0x40); push!(e.around, 0)
            branch!(e, b, e.next[b][1])
            byte!(e, 0x05)
            branch!(e, b, e.next[b][2])
            byte!(e, 0x0b); pop!(e.around)
            return nothing
        elseif o.code == O_RETURN
            local k = kind_of(e, o.args[1])
            if !e.framed
                number!(e, o.args[1])
                e.calling && deeper!(e, -1)
            elseif k == 0
                pack!(e, o.args[1])
                i32!(e, i); help!(e, H_RETURN)
            else
                is_integer(k) && i32!(e, k)
                number!(e, o.args[1]); help!(e, HELD[k] == I32 ? H_RETURN_I32 : HELD[k] == I64 ? H_RETURN_I64 : HELD[k] == F32 ? H_RETURN_F32 : H_RETURN_F64)
            end
            byte!(e, 0x0f)
            return nothing
        elseif o.code == O_REFUSED
            pack!(e, o); i32!(e, i); help!(e, H_STEP); byte!(e, 0x00)
            return nothing
        elseif o.code != O_PHI
            statement!(e, i)
        end
        i += 1
    end
    isempty(e.next[b]) ? byte!(e, 0x00) : branch!(e, b, e.next[b][1])
    return nothing
end
"The operand a merge takes where the code comes from block `b`."
function taken(e::Emitter, o::Op, b::Int)::Int
    for (j, v) in enumerate(o.args); e.first[b] <= v.b <= e.last[b] && return j; end
    return 0
end
function branch!(e::Emitter, b::Int, to::Int)::Nothing
    local ps = Int[]                                         # all merges take their values at once
    for i in e.first[to]:e.last[to]
        local o = e.ops[i]
        o.code == O_PHI ? push!(ps, i) : o.code == O_CONST || o.code == O_GLOBAL || break
    end
    for i in ps
        local o = e.ops[i]; local j = taken(e, o, b); local k = e.kinds[i]
        if !isempty(e.parts[i])
            for (h, p) in enumerate(e.parts[i]); j == 0 || o.args[j].code == O_REFUSED ? constant!(e, p, UInt128(0)) : part!(e, o.args[j], h, p); end
            continue
        end
        k == 0 && j > 0 && pack!(e, o.args[j])
        k == 0 ? (i32!(e, i); i32!(e, j); help!(e, H_PHI)) : j == 0 || o.args[j].code == O_REFUSED ? constant!(e, k, UInt128(0)) : number!(e, o.args[j])
    end
    for i in Iterators.reverse(ps)
        if !isempty(e.parts[i])
            for h in reverse(eachindex(e.parts[i])); index!(e, 0x21, e.part_places[i] + h - 1); end
            continue
        end
        e.kinds[i] == 0 ? (i32!(e, i); help!(e, H_MERGE); changed!(e, i)) : index!(e, 0x21, e.places[i])
    end
    for i in ps; e.kinds[i] > 0 && e.asked[i] && keep!(e, i); end
    if e.order[to] <= e.order[b] || e.entered[to] > 1
        local want = e.order[to] <= e.order[b] ? -to : to
        for (depth, x) in enumerate(Iterators.reverse(e.around)); x == want && return index!(e, 0x0c, depth - 1); end
        err(:ErrorException, "a branch to nowhere")
    end
    return tree!(e, to)
end

# ---- a function ---------------------------------------------------------------------------------------------------------------------------

"""The bytes of a module with a function `f` that runs this code on the frame, or none where the code is the interpreter's; and the kinds of the
numbers where a function `g` that takes them and gives the result does all of it."""
emit(ops::Vector{Op}, types::Vector{Any}, args::Vector{Any})::Vector{UInt8} = emit(ops, types, args, nothing)[1]
function emit(ops::Vector{Op}, types::Vector{Any}, args::Vector{Any}, me::Union{Nothing,PSpec})::Tuple{Vector{UInt8},Vector{UInt8}}
    if me !== nothing                                        # first as a function on numbers alone, then on the frame
        local bytes, direct = emitted(ops, types, args, me, false)
        isempty(bytes) || return bytes, direct
    end
    return emitted(ops, types, args, me, true)
end
function emitted(ops::Vector{Op}, types::Vector{Any}, args::Vector{Any}, me::Union{Nothing,PSpec}, framed::Bool)::Tuple{Vector{UInt8},Vector{UInt8}}
    local none = (UInt8[], UInt8[])
    local n = length(ops)
    n == length(types) && 0 < n < 5000 || return none
    for o in ops
        o.code in (O_ENTER, O_LEAVE, O_POPEXC, O_PHIC, O_UPSILON, O_ASSIGN, O_NEWVAR, O_EXC, O_CFUNCTION, O_LATEST, O_DEFINED) && return none
    end
    ops[1].code == O_PHI && return none
    local e = Emitter(ops, Int[local_kind(t) for t in types], Int[local_kind(t) for t in args], zeros(Int, n), zeros(Int, length(args)), zeros(Int, n), fill(false, n), UInt8[],
        Int[], Int[], Vector{Int}[], Int[], Int[], Int[], Int[], Bool[], types, args, fill((0, 0), n), me, Vector{UInt8}[], framed,
        [Int[] for _ in 1:n], zeros(Int, n), [Int[] for _ in args], zeros(Int, length(args)), Int[], Bool[], Bool[], Int[], Int[], false, Int[], nothing)
    find_parts!(e)
    local direct = framed ? UInt8[] : own_kinds(e)
    framed || !isempty(direct) || return none
    find_blocks!(e)
    find_order!(e) || return none
    local held = UInt8[]
    for (i, k) in enumerate(e.slots)
        k > 0 && (e.slot_places[i] = length(held); push!(held, HELD[k]))
        e.slot_part_places[i] = length(held); for p in e.slot_parts[i]; push!(held, HELD[p]); end
    end
    for (i, k) in enumerate(e.kinds)
        ends_block(ops[i].code) && (e.kinds[i] = 0; continue)
        k > 0 && (e.places[i] = length(held); push!(held, HELD[k]))
        e.part_places[i] = length(held); for p in e.parts[i]; push!(held, HELD[p]); end
    end
    read_past!(e)
    find_views!(e)
    for j in eachindex(e.views)
        e.view_places[j] = length(held)
        push!(held, I32); push!(held, e.view_bytes[j] ? 0x01 : 0x02); push!(held, I32); for _ in 1:e.view_sizes[j]; push!(held, I64); end
    end
    local own = 0
    for (i, o) in enumerate(ops)
        ends_block(o.code) && continue
        e.how[i] == 3 && continue
        if o.code == O_PHI
            for v in o.args
                e.kinds[i] == 0 || v.code == O_REFUSED || kind_of(e, v) == e.kinds[i] || return none
            end
            continue
        end
        e.how[i] = own_code!(e, i)
        own += e.how[i] > 0
        empty!(e.out)
    end
    own == 0 && return none                                  # nothing gained
    if !framed
        e.framed && return none
        for (i, o) in enumerate(ops)
            (o.code == O_PHI ? e.kinds[i] > 0 || !isempty(e.parts[i]) : o.code == O_IFNOT ? kind_of(e, o.args[1]) == 1 : o.code == O_GOTO || o.code == O_RETURN || e.how[i] == 1 || e.how[i] == 3) || return none
        end
    end
    empty!(e.calls)
    for (i, o) in enumerate(ops)
        (o.code == O_PHI ? e.kinds[i] == 0 : o.code == O_IFNOT || o.code == O_RETURN ? kind_of(e, o.args[1]) == 0 : e.how[i] != 1 && e.how[i] < 3) && ask!(e, o)
    end
    framed && for (i, k) in enumerate(e.slots)
        k > 0 && (fetch!(e, -i, k); index!(e, 0x21, e.slot_places[i]))
        for (j, p) in enumerate(e.slot_parts[i]); field!(e, -i, j, p); index!(e, 0x21, e.slot_part_places[i] + j - 1); end
    end
    framed || !e.calling || too_deep!(e, me::PSpec, Int(direct[end]))
    tree!(e, 1)
    framed || byte!(e, 0x00)                                 # (its end is never reached: each path returns)
    return module_of(e, held, direct), direct
end
deeper!(e::Emitter, n::Int)::Nothing = (index!(e, 0x23, 0); i32!(e, n); byte!(e, 0x6a); index!(e, 0x24, 0))
"Count the calls inside each other; too many of them are left to the interpreter, whose frames are not on the browser's stack."
function too_deep!(e::Emitter, me::PSpec, r::Int)::Nothing
    deeper!(e, 1)
    index!(e, 0x23, 0); i32!(e, MOST_DIRECT); byte!(e, 0x4a); byte!(e, 0x04); byte!(e, 0x40)
    deeper!(e, -1)
    for i in 2:length(e.slots)
        local o = Op(O_SLOT, i, 0, nothing, NO_OPS); local ps = e.slot_parts[i]
        isempty(ps) ? given!(e, o, 0, e.slots[i]) : for (j, k) in enumerate(ps); given!(e, o, j, k); end
    end
    push!(DEEP, me)
    i32!(e, length(DEEP)); help!(e, HELD[r] == I32 ? H_DEEP_I32 : HELD[r] == I64 ? H_DEEP_I64 : H_DEEP_F64)
    byte!(e, 0x0f); byte!(e, 0x0b)
    return nothing
end
"Hand over a number, or the number `j` of a value of several."
function given!(e::Emitter, o::Op, j::Int, k::Int)::Nothing
    HELD[k] == F64 || i32!(e, k)
    j == 0 ? number!(e, o) : part!(e, o, j, k)
    return help!(e, HELD[k] == I32 ? H_PART_I32 : HELD[k] == I64 ? H_PART_I64 : H_PART_F64)
end
"What functions the interpreter goes on with."
const DEEP = PSpec[]
function section!(out::Vector{UInt8}, id::UInt8, body::Vector{UInt8})::Nothing
    push!(out, id); unsigned!(out, length(body)); append!(out, body)
    return nothing
end
function text!(out::Vector{UInt8}, s::String)::Nothing
    unsigned!(out, ncodeunits(s)); append!(out, codeunits(s))
    return nothing
end
function type!(b::Vector{UInt8}, kinds::Vector{UInt8})::Nothing
    push!(b, 0x60); unsigned!(b, length(kinds) - 1)
    for k in kinds[1:end-1]; push!(b, HELD[k]); end
    push!(b, 0x01); push!(b, HELD[kinds[end]])
    return nothing
end
function body!(out::Vector{UInt8}, held::Vector{UInt8}, code::Vector{UInt8})::Nothing
    local b = UInt8[]
    unsigned!(b, length(held)); for w in held; push!(b, 0x01); w <= 0x02 ? (push!(b, 0x63); unsigned!(b, w == 0x01 ? T_BYTES : T_WORDS)) : push!(b, w); end
    append!(b, code); push!(b, 0x0b)
    unsigned!(out, length(b)); append!(out, b)
    return nothing
end
function module_of(e::Emitter, held::Vector{UInt8}, direct::Vector{UInt8})::Vector{UInt8}
    local code = e.out; local n = length(HELPERS)
    # the function's own type is that of the numbers or none; it is the function after the helpers, and `f`, where it is another, the next
    local two = !isempty(direct)
    local out = UInt8[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]
    local b = UInt8[]
    unsigned!(b, n + 6 + length(e.calls))
    append!(b, UInt8[0x60, 0x00, 0x00])                      # type 0, the function's own
    for (_, ps, rs) in HELPERS; push!(b, 0x60); unsigned!(b, length(ps)); append!(b, ps); unsigned!(b, length(rs)); append!(b, rs); end
    two ? type!(b, direct) : append!(b, UInt8[0x60, 0x00, 0x00])
    append!(b, UInt8[0x5e, I64, 0x01, 0x5e, 0x78, 0x01])      # (the array of words, the array of bytes)
    for t in (T_WORDS, T_BYTES); append!(b, UInt8[0x60, 0x01, I32, 0x01, 0x64]); unsigned!(b, t); end
    for ks in e.calls; type!(b, ks); end
    section!(out, 0x01, b)
    b = UInt8[]
    unsigned!(b, n + 4)
    for (k, h) in enumerate(HELPERS); text!(b, "p"); text!(b, String(h[1])); push!(b, 0x00); unsigned!(b, k); end
    for (k, name) in enumerate(("fast_words", "fast_bytes")); text!(b, "p"); text!(b, name); push!(b, 0x00); unsigned!(b, T_BYTES + k); end
    text!(b, "t"); text!(b, "t"); append!(b, UInt8[0x01, 0x70, 0x00, 0x00])
    text!(b, "t"); text!(b, "d"); append!(b, UInt8[0x03, I32, 0x01])
    section!(out, 0x02, b)
    b = UInt8[two ? 0x02 : 0x01]; unsigned!(b, two ? n + 1 : 0); two && push!(b, 0x00)
    section!(out, 0x03, b)
    b = UInt8[two ? 0x02 : 0x01]; text!(b, "f"); push!(b, 0x00); unsigned!(b, two ? n + 3 : n + 2)
    two && (text!(b, "g"); push!(b, 0x00); unsigned!(b, n + 2))
    section!(out, 0x07, b)
    b = UInt8[two ? 0x02 : 0x01]
    body!(b, two ? held[length(direct):end] : held, code)    # (its arguments are its first locals)
    if two
        local r = Int(direct[end])
        empty!(e.out)
        is_integer(r) && i32!(e, r)
        for (i, k) in enumerate(e.slots)
            i > 1 && isempty(e.slot_parts[i]) && fetch!(e, -i, k)
            for (j, p) in enumerate(e.slot_parts[i]); field!(e, -i, j, p); end
        end
        index!(e, 0x10, N_IMPORTS)
        help!(e, HELD[r] == I32 ? H_RETURN_I32 : HELD[r] == I64 ? H_RETURN_I64 : HELD[r] == F32 ? H_RETURN_F32 : H_RETURN_F64)
        body!(b, UInt8[], e.out)
    end
    section!(out, 0x0a, b)
    return out
end

# ---- the frame's side ------------------------------------------------------------------------------------------------------------------------

const FRAME = Ref{Union{Nothing,Frame}}(nothing)             # of the function that runs
const RESULT = Ref{Any}(nothing)
const MERGING = Any[]
const FAST = Ref(false)                                      # whether a page's JavaScript is there to make functions of bytes
fast_step(i::Int32)::Nothing = (local fr = FRAME[]::Frame; fr.at = i; fr.ssa[i] = value(fr.code.ops[i], fr); FRAME[] = fr; nothing)
held_at(i::Int32) = (local fr = FRAME[]::Frame; i > 0 ? fr.ssa[i] : fr.slots[-i])
fast_i32(i::Int32)::Int32 = i32_of(held_at(i))
fast_i64(i::Int32)::Int64 = i64_of(held_at(i))
i32_of(@nospecialize(x))::Int32 = (x isa Bool ? Int32(x) : x isa Int32 ? x : (local k = prim_code(x); signed(k) ? sign(prim_bits(x), WIDTHS[k]) % Int32 : prim_bits(x) % Int32))
i64_of(@nospecialize(x))::Int64 = x isa Int64 ? x : (x::UInt64) % Int64
fast_f32(i::Int32)::Float32 = held_at(i)::Float32
fast_f64(i::Int32)::Float64 = held_at(i)::Float64
fast_put_i32(i::Int32, k::Int32, x::Int32)::Nothing = ((FRAME[]::Frame).ssa[i] = small(k, x); nothing)
fast_put_i64(i::Int32, k::Int32, x::Int64)::Nothing = ((FRAME[]::Frame).ssa[i] = k == 8 ? x : x % UInt64; nothing)
fast_put_f32(i::Int32, x::Float32)::Nothing = ((FRAME[]::Frame).ssa[i] = x; nothing)
fast_put_f64(i::Int32, x::Float64)::Nothing = ((FRAME[]::Frame).ssa[i] = x; nothing)
small(k::Int32, x::Int32) = k == 1 ? x != 0 : k == 6 ? x : of_code(Int(k), (x % UInt32) % UInt128)
record_at(i::Int32, n::Int32) = (local x = held_at(i); x isa PTuple ? x.v[n] : get_field(x, Int(n)))
fast_field_i32(i::Int32, n::Int32)::Int32 = i32_of(record_at(i, n))
fast_field_i64(i::Int32, n::Int32)::Int64 = i64_of(record_at(i, n))
fast_field_f64(i::Int32, n::Int32)::Float64 = record_at(i, n)::Float64
fast_size(i::Int32, n::Int32)::Int64 = (((held_at(i)::PObj).f[2]::PTuple).v[n])::Int64
memory_at(i::Int32)::PRef = (local x = held_at(i); x isa PRef ? x : x isa PMem ? ref_to(x) : (x::PObj).f[1]::PRef)
fast_offset(i::Int32)::Int32 = Int32(memory_at(i).at - 1)
words_at(i::Int32)::Memory{UInt64} = memory_at(i).mem.w.ref.mem      # (build/compile.jl gives the page the arrays inside them)
bytes_at(i::Int32)::Memory{UInt8} = memory_at(i).mem.b.ref.mem
fast_overflows(x::Int64, y::Int64)::Int32 = Int32(Base.mul_with_overflow(x, y)[2])
function fast_load(i::Int32, by::Int32, at::Int64)::Nothing
    local r = memory_at(by)
    local v = mem_get(r.mem, r.at + at - 1)
    local fr = FRAME[]::Frame
    fr.at = i
    v isa Undef && err(:UndefRefError)
    fr.ssa[i] = v
    return nothing
end
fast_store(by::Int32, at::Int64, i::Int32)::Nothing = (local r = memory_at(by); mem_set!(r.mem, r.at + at - 1, held_at(i)); nothing)
function fast_part(i::Int32, by::Int32, n::Int32)::Nothing
    local v = record_at(by, n)
    local fr = FRAME[]::Frame
    fr.at = i
    v isa Undef && err(:UndefRefError)
    fr.ssa[i] = v
    return nothing
end
const PARTS = Any[]
fast_part_i32(k::Int32, x::Int32)::Nothing = (push!(PARTS, small(k, x)); nothing)
fast_part_i64(k::Int32, x::Int64)::Nothing = (push!(PARTS, k == 8 ? x : x % UInt64); nothing)
fast_part_f64(x::Float64)::Nothing = (push!(PARTS, x); nothing)
"Go on with a function in the interpreter, its arguments the numbers handed over."
function deep(id::Int32)
    local s = DEEP[id]; local v = copy(PARTS); empty!(PARTS)
    local a = Any[deep_function(s)]; local at = 1
    for t in arguments(s.method::PMethod, s.types::PData)[2:end]
        local n = length(split_kinds(t))
        if n == 0; push!(a, v[at]); at += 1
        else; push!(a, put_together(t::PData, v[at:at+n-1])); at += n; end
    end
    local nested, frame = NESTED[], FRAME[]
    NESTED[] = MOST_NESTED[]
    local out = try
        run_spec(s, a)
    catch
        host_calm()
        rethrow()
    end
    NESTED[] = nested; FRAME[] = frame
    return out
end
"The function a method is of, or its type: numbers alone say which."
deep_function(s::PSpec) = (local f = (s.types::PData).params[1]; f isa PTypeOf ? f.T : instance_of(f::PData))
fast_deep_i32(id::Int32)::Int32 = i32_of(deep(id))
fast_deep_i64(id::Int32)::Int64 = i64_of(deep(id))
fast_deep_f64(id::Int32)::Float64 = deep(id)::Float64
put_together(T::PData, v::Vector{Any}) = T.name === NAMES.Tuple ? PTuple(v, T) : PObj(T, v)
function fast_pack(i::Int32, t::Int32)::Nothing
    local T = PACKED[t]::PData; local v = copy(PARTS)
    empty!(PARTS)
    (FRAME[]::Frame).ssa[i] = put_together(T, v)
    return nothing
end
function fast_test(i::Int32)::Int32
    local fr = FRAME[]::Frame
    fr.at = i
    local v = value(fr.code.ops[i].args[1], fr)
    v isa Bool || type_error(:if, T_.prims[1], v)
    return Int32(v)
end
function fast_phi(i::Int32, j::Int32)::Nothing
    local fr = FRAME[]::Frame
    local v = j == 0 ? NOTHING_OP : fr.code.ops[i].args[j]
    push!(MERGING, j == 0 || v.code == O_REFUSED || v.code == O_SSA && !isassigned(fr.ssa, v.a) ? UNDEF : value(v, fr))
    return nothing
end
fast_merge(i::Int32)::Nothing = (local v = pop!(MERGING); v isa Undef || ((FRAME[]::Frame).ssa[i] = v); nothing)
fast_return(i::Int32)::Nothing = (local fr = FRAME[]::Frame; fr.at = i; RESULT[] = value(fr.code.ops[i].args[1], fr); nothing)
fast_return_i32(k::Int32, x::Int32)::Nothing = (RESULT[] = small(k, x); nothing)
fast_return_i64(k::Int32, x::Int64)::Nothing = (RESULT[] = k == 8 ? x : x % UInt64; nothing)
fast_return_f32(x::Float32)::Nothing = (RESULT[] = x; nothing)
fast_return_f64(x::Float64)::Nothing = (RESULT[] = x; nothing)

@noinline host_byte(x::Int32)::Nothing = ccall((:byte, "julia_fast"), Cvoid, (Int32,), x)
@noinline host_calm()::Nothing = ccall((:calm, "julia_fast"), Cvoid, ())
@noinline host_make()::Int32 = ccall((:make, "julia_fast"), Int32, ())
@noinline host_run(k::Int32)::Nothing = ccall((:run, "julia_fast"), Cvoid, (Int32,), k)
"Make the function of this code, where it has one."
function make_fast!(code::PCode, types::Vector{Any}, args::Vector{Any}, me::Union{Nothing,PSpec} = nothing)::Nothing
    FAST[] || return nothing
    local bytes, direct = emit(code.ops, types, args, me)
    isempty(bytes) && return nothing
    for b in bytes; host_byte(Int32(b)); end
    code.fast = Int(host_make()); code.direct = direct
    return nothing
end
"Run a frame by its function."
function run_fast(fr::Frame)
    local before = FRAME[]
    FRAME[] = fr
    host_run(Int32(fr.code.fast))
    FRAME[] = before
    return RESULT[]
end
