# The last step of writing an image: the same records in fewer bytes. `julia build/pack.jl <image as written> <image>`, or `pack(bytes)`.
#
# The writer numbers records and symbols as it meets them and says every field of every operation. Here the most used get the shortest numbers, like
# stands by like (gzip looks back 32 KB), an operation begins with the number of its shape (which fields it has), and a statement is named by how far
# it is from where it is used. src/image.jl reads what this writes.
isdefined(@__MODULE__, :IMAGE_FORMAT) || include("../src/kernel.jl")
module Packer
import ..Main
import ..Main: R_STRING, R_PRIM, R_BITS, R_PTR, R_VAR, R_DATA, R_UNION, R_ALL, R_VARARG, R_TYPEOF, R_TUPLE, R_SVEC, R_OBJ, R_MEM, R_REF, R_MODULE, R_BINDING,
    R_METHOD, R_NAME, R_INTRINSIC, R_BUILTIN, R_INSTANCE, R_BYTES, R_NUMBERS, R_SPEC
import ..Main: O_SSA, O_GOTO, O_IFNOT, O_ENTER, O_PHI
# what a record holds: a value, which says its own kind, or a part of another
const VALUE, LIST, CODE, BODY, ANSWER, REST, BINDING, ONE = 1:8
mutable struct Old; const b::Vector{UInt8}; at::Int; end
fixed(b::Vector{UInt8}, at::Int)::Int = Int(b[at+1]) | Int(b[at+2]) << 8 | Int(b[at+3]) << 16 | Int(b[at+4]) << 24
function number!(r::Old)::UInt64
    local x, shift = UInt64(0), 0
    while true
        local u = r.b[r.at += 1]
        x |= UInt64(u & 0x7f) << shift
        u < 0x80 && return x
        shift += 7
    end
end
# first everything is counted, then written: `t` is `Counts` or `Bytes`
struct Counts; records::Vector{Int}; symbols::Vector{Int}; roles::Vector{Int8}; order::Vector{Int}; shapes::Dict{UInt16,Int}; end
struct Bytes; out::Vector{UInt8}; records::Vector{Int}; symbols::Vector{Int}; shapes::Dict{UInt16,Int}; end
num!(::Counts, x) = nothing
function num!(t::Bytes, x)
    local u = x % UInt64
    while u >= 0x80; push!(t.out, (u % UInt8) | 0x80); u >>= 7; end
    push!(t.out, u % UInt8); nothing
end
raw!(::Counts, r::Old, n::Int) = (r.at += n; nothing)
raw!(t::Bytes, r::Old, n::Int) = (append!(t.out, view(r.b, r.at+1:r.at+n)); r.at += n; nothing)
function rec!(t::Counts, i::Int, role::Int)
    i == 0 && return nothing
    t.records[i] += 1
    t.roles[i] == 0 ? (t.roles[i] = role; push!(t.order, i)) : t.roles[i] == role || error("record ", i, " is two things")
    nothing
end
rec!(t::Bytes, i::Int, ::Int) = num!(t, i == 0 ? 0 : t.records[i])
sym!(t::Counts, i::Int) = (t.symbols[i] += 1; nothing)
sym!(t::Bytes, i::Int) = num!(t, t.symbols[i])
shape!(t::Counts, s::UInt16) = (t.shapes[s] = get(t.shapes, s, 0) + 1; nothing)
shape!(t::Bytes, s::UInt16) = num!(t, t.shapes[s])

val!(t, x::UInt64) = (local i = (x >> 2) % Int; x & 3 == 0 ? t isa Counts ? rec!(t, i, VALUE) : num!(t, t.records[i] << 2) : x & 3 == 1 ? t isa Counts ? sym!(t, i) : num!(t, t.symbols[i] << 2 | 1) : num!(t, x))
val!(t, r::Old) = val!(t, number!(r))
same!(t, r::Old) = (local x = number!(r); num!(t, x); x % Int)
vals!(t, r::Old) = (for _ in 1:same!(t, r); val!(t, r); end)
word!(t, r::Old) = raw!(t, r, 8)
unzig(x::UInt64)::Int = (x >> 1) % Int ⊻ -((x & 1) % Int)
zig(x::Int) = (x << 1) ⊻ (x >> 63)
function op!(t, r::Old, here::Int, in_phi::Bool)
    local code = number!(r) % Int; local a, b = unzig(number!(r)), unzig(number!(r)); local x = number!(r); local n = number!(r) % Int
    shape!(t, (code | (a != 0) << 6 | (b != 0) << 7 | (x != 3) << 8 | min(n, 7) << 9) % UInt16)
    a == 0 || num!(t, zig(code == O_SSA ? here - a : code == O_GOTO || code == O_IFNOT || code == O_ENTER ? a - here : a))
    b == 0 || num!(t, zig(in_phi ? here - b : b))
    x == 3 || val!(t, x)
    n < 7 || num!(t, n - 7)
    for _ in 1:n; op!(t, r, here, code == O_PHI); end
end
function code!(t, r::Old)
    for _ in 1:same!(t, r); sym!(t, number!(r) % Int); end
    for i in 1:same!(t, r); op!(t, r, i, false); end
end
function record!(t, r::Old, role::Int, stop::Int)
    if role == LIST; vals!(t, r)
    elseif role == CODE; code!(t, r)
    elseif role == BODY; code!(t, r); same!(t, r); vals!(t, r)
    elseif role == ANSWER
        vals!(t, r)
        same!(t, r) == 0 || (code!(t, r); vals!(t, r); vals!(t, r); vals!(t, r))
    elseif role == REST; vals!(t, r); val!(t, r); vals!(t, r); vals!(t, r); same!(t, r); same!(t, r); vals!(t, r); vals!(t, r); same!(t, r)
    elseif role == BINDING
        local flags = same!(t, r); same!(t, r)
        flags & 7 == 3 ? (val!(t, r); sym!(t, number!(r) % Int)) : (val!(t, r); val!(t, r))
    elseif role == ONE; val!(t, r)
    else
        local k = same!(t, r)
        if k == R_STRING || k == R_PRIM; raw!(t, r, stop - r.at)
        elseif k == R_BITS; val!(t, r); raw!(t, r, stop - r.at)
        elseif k == R_PTR || k == R_REF; val!(t, r); val!(t, r); same!(t, r)
        elseif k == R_VAR; sym!(t, number!(r) % Int); val!(t, r); val!(t, r)
        elseif k == R_DATA; val!(t, r); vals!(t, r); same!(t, r) == 0 || sym!(t, number!(r) % Int)
        elseif k == R_UNION || k == R_ALL || k == R_VARARG; val!(t, r); val!(t, r)
        elseif k == R_TYPEOF; same!(t, r); val!(t, r)
        elseif k == R_TUPLE || k == R_SVEC; vals!(t, r)
        elseif k == R_OBJ
            val!(t, r); local n = same!(t, r); own!(t, r); for _ in 1:n; val!(t, r); end
        elseif k == R_MEM
            val!(t, r); local n = same!(t, r); own!(t, r)
            while n > 0; n -= same!(t, r); val!(t, r); end
        elseif k == R_BYTES || k == R_NUMBERS; val!(t, r); same!(t, r); own!(t, r); raw!(t, r, stop - r.at)
        elseif k == R_BINDING; val!(t, r); sym!(t, number!(r) % Int)
        elseif k == R_INTRINSIC; same!(t, r); sym!(t, number!(r) % Int)
        elseif k == R_BUILTIN || k == R_INSTANCE; val!(t, r)
        elseif k == R_METHOD
            sym!(t, number!(r) % Int); val!(t, r); val!(t, r); same!(t, r); same!(t, r); same!(t, r); sym!(t, number!(r) % Int); same!(t, r)
            rec!(t, number!(r) % Int, CODE); val!(t, r); val!(t, r)
            for _ in 1:same!(t, r); word!(t, r); rec!(t, number!(r) % Int, CODE); end
            rec!(t, number!(r) % Int, LIST)
        elseif k == R_SPEC; val!(t, r); val!(t, r); vals!(t, r); rec!(t, number!(r) % Int, BODY); rec!(t, number!(r) % Int, LIST); rec!(t, number!(r) % Int, ANSWER)
        elseif k == R_NAME
            sym!(t, number!(r) % Int); word!(t, r); val!(t, r); same!(t, r); rec!(t, number!(r) % Int, LIST); rec!(t, number!(r) % Int, LIST); val!(t, r)
            rec!(t, number!(r) % Int, REST); val!(t, r)
        elseif k == R_MODULE
            sym!(t, number!(r) % Int); word!(t, r); same!(t, r); same!(t, r); word!(t, r); word!(t, r); sym!(t, number!(r) % Int); val!(t, r); vals!(t, r)
            for _ in 1:same!(t, r); sym!(t, number!(r) % Int); rec!(t, number!(r) % Int, BINDING); end
        else; error("a record of kind ", k) end
    end
    r.at == stop || error("a record of ", role, " ends at ", r.at, ", not ", stop)
end
own!(t, r::Old) = r.b[r.at+1] == 0x00 ? raw!(t, r, 1) : raw!(t, r, 9)
"What the image starts from: `open_image!` reads it in this order."
function roots!(t, r::Old)
    local before, after = 2 + Main.root_count(Main.Names) + Main.root_count(Main.Kinds), Main.root_count(Main.Wellknown) + Main.root_count(Main.Root) + 3
    for _ in 1:before; val!(t, r); end
    vals!(t, r)
    for _ in 1:after; val!(t, r); end
    vals!(t, r)
    for _ in 1:same!(t, r); sym!(t, number!(r) % Int); val!(t, r); end
    vals!(t, r)
    for _ in 1:same!(t, r); word!(t, r); rec!(t, number!(r) % Int, ONE); end
    for _ in 1:same!(t, r); word!(t, r); rec!(t, number!(r) % Int, LIST); end
end
function pack(b::Vector{UInt8})::Vector{UInt8}
    local r = Old(b, 4)
    b[1:4] == b"JLPG" && number!(r) == Main.IMAGE_FORMAT - 1 || error("not what the writer writes")
    local ids = b[r.at+1:r.at+16]; r.at += 16
    local symbols, records, ns, no, roots = (fixed(b, r.at + 4k) for k in 0:4)
    local place(i) = i > no ? records : fixed(b, records + 4(i - 1))
    local c = Counts(zeros(Int, no), zeros(Int, ns), zeros(Int8, no), Int[], Dict{UInt16,Int}())
    rec!(c, 1, VALUE); rec!(c, 2, VALUE)                     # (these two are read before any other)
    roots!(c, Old(b, roots))
    local at = 1
    while at <= length(c.order); local i = c.order[at]; at += 1; record!(c, Old(b, place(i)), Int(c.roles[i]), place(i + 1)); end
    # the numbers: those of one and two bytes to the most used, then like by like
    local rest = c.order[3:end]
    local common = sort(rest; by = i -> -c.records[i])[1:min(4093, end)]
    local taken = falses(no); taken[common] .= true
    local order = vcat(1, 2, common, sort!(filter(i -> !taken[i], rest); by = i -> (c.roles[i], c.roles[i] == VALUE ? b[place(i)+1] : 0x00), alg = MergeSort))
    local numbers = zeros(Int, no); for (k, i) in enumerate(order); numbers[i] = k; end
    local listed = sort(filter(i -> c.symbols[i] > 0, 1:ns); by = i -> -c.symbols[i], alg = MergeSort)
    local called = zeros(Int, ns); for (k, i) in enumerate(listed); called[i] = k; end
    local shapes = first.(sort!(collect(c.shapes); by = p -> (-last(p), first(p))))
    local t = Bytes(UInt8[], numbers, called, Dict{UInt16,Int}(s => k - 1 for (k, s) in enumerate(shapes)))
    local sizes, sums = Int[], zeros(Int, 8)
    for i in order
        local from = length(t.out)
        record!(t, Old(b, place(i)), Int(c.roles[i]), place(i + 1))
        push!(sizes, length(t.out) - from); sums[c.roles[i]] += sizes[end]
    end
    # the file: the roots, the shapes, the symbols, how long each record is, the records
    local f = Bytes(UInt8[], numbers, called, t.shapes)
    append!(f.out, b"JLPG"); num!(f, Main.IMAGE_FORMAT); append!(f.out, ids)
    num!(f, length(shapes)); for s in shapes; num!(f, s); end
    num!(f, length(listed))
    for i in listed
        local q = Old(b, fixed(b, symbols + 4(i - 1))); local n = number!(q) % Int
        num!(f, n); raw!(f, q, n)
    end
    num!(f, length(sizes)); for n in sizes; num!(f, n); end
    local about = length(f.out)
    append!(f.out, t.out)
    roots!(f, Old(b, roots))
    println(length(b), " bytes packed into ", length(f.out), ": ", length(sizes), " of ", no, " records, ", length(listed), " of ", ns, " symbols, ", length(shapes), " shapes; before the records ", about, "; ",
        join([string(n, " ", sums[k] ÷ 1000, "k") for (k, n) in enumerate(("values", "lists", "lowered code", "bodies", "answers", "rests of types", "names of modules", "inferred"))], ", "))
    return f.out
end
end
if abspath(PROGRAM_FILE) == @__FILE__
    write(ARGS[2], Packer.pack(read(ARGS[1])))
end
