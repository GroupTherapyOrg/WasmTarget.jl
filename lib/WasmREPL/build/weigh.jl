# weigh.jl <in.wasm> <out.wasm>: says in each whole function (build/whole.jl) what it takes of the browser's stack, by the locals that Binaryen left
# it. Before Binaryen no one knows: a function of 13,000 statements keeps 280 locals.
const MARK = 0x35000000                                      # WEIGHT_MARK of build/whole.jl
const MOST_FUNCTIONS = 1 << 14
const ITSELF = 3                                             # of a call, and of the page's own functions between two of these
function unsigned_at(b::Vector{UInt8}, i::Int)::Tuple{Int,Int}
    local r, s = 0, 0
    while true
        local c = b[i]; i += 1
        r |= Int(c & 0x7f) << s; s += 7
        c < 0x80 && return r, i
    end
end
"A number of 32 bits in five bytes, which is how long the marks are."
five(x::Int)::Vector{UInt8} = UInt8[(x >> 7k & 0x7f) | (k < 4 ? 0x80 : 0x00) for k in 0:4]
function weigh!(b::Vector{UInt8})::Vector{Int}
    local i, out = 9, Int[]
    while i <= length(b)
        local id = b[i]; local n, from = unsigned_at(b, i + 1); i = from + n
        id == 0x0a || continue
        local bodies, at = unsigned_at(b, from)
        for _ in 1:bodies
            local size, body = unsigned_at(b, at); at = body + size
            local runs, k = unsigned_at(b, body); local locals = 0
            for _ in 1:runs
                local c; (c, k) = unsigned_at(b, k); locals += c
                b[k] in (0x63, 0x64) ? ((_, k) = unsigned_at(b, k + 1)) : (k += 1)
            end
            # its mark is there where it is called and where it is left: five bytes that look like one of them, in code that is none, are left alone
            local w, marks = ITSELF + locals >> 4, Tuple{Int,Int}[]
            while k + 5 < at
                if b[k] == 0x41 && b[k+4] >= 0x80 && b[k+5] < 0x80
                    local x = 0; for j in 0:4; x |= Int(b[k+1+j] & 0x7f) << 7j; end
                    x = x & 0x4_0000_0000 == 0 ? x : x - (1 << 35)
                    MARK < abs(x) < MARK + MOST_FUNCTIONS && push!(marks, (k, x))
                end
                k += 1
            end
            filter!(m -> count(n -> abs(n[2]) == abs(m[2]), marks) > 1, marks)
            for (at_, x) in marks; b[at_+1:at_+5] = five(x > 0 ? w : -w); end
            isempty(marks) || push!(out, w)
        end
    end
    return out
end
if abspath(PROGRAM_FILE) == @__FILE__
    local b = read(ARGS[1]); local ws = weigh!(b)
    isempty(ws) && error("no function of $(ARGS[1]) has a mark")
    isempty(weigh!(copy(b))) || error("a mark of $(ARGS[1]) is left")
    write(ARGS[2], b)
    sort!(ws); println(length(ws), " functions weigh ", ws[end÷2], " in the middle, ", ws[end*99÷100], " at 99 of 100, ", ws[end], " at most")
end
