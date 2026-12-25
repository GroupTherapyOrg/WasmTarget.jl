# The wasm type of each function a module exports, a line for each: its name, its parameters and, after `>`, its result; a letter
# for each type: i an Int32, l an Int64, f a Float32, d a Float64. julia dev/clib/signatures.jl <module> <file to write>
const LETTERS = Dict(0x7f => 'i', 0x7e => 'l', 0x7d => 'f', 0x7c => 'd')
function main(from::String, to::String)
    io = IOBuffer(read(from))
    skip(io, 8)
    uleb() = (n = 0; k = 0; while true; b = read(io, UInt8); n |= Int(b & 0x7f) << k; k += 7; b < 0x80 && return n; end)
    name() = String(read(io, uleb()))
    types = String[]; of = Int[]; lines = String[]
    while !eof(io)
        id = read(io, UInt8); size = uleb(); next = position(io) + size
        if id == 1
            for _ in 1:uleb()
                read(io, UInt8) == 0x60 || error("a type that is no function's")
                push!(types, String([LETTERS[read(io, UInt8)] for _ in 1:uleb()]) * ">" * String([LETTERS[read(io, UInt8)] for _ in 1:uleb()]))
            end
        elseif id == 2
            for _ in 1:uleb()
                name(); name(); read(io, UInt8) == 0x00 || error("an import that is no function")
                push!(of, uleb())
            end
        elseif id == 3
            append!(of, [uleb() for _ in 1:uleb()])
        elseif id == 7
            for _ in 1:uleb()
                n = name(); kind = read(io, UInt8); k = uleb()
                kind == 0x00 && !startswith(n, "wt_") && push!(lines, "$n $(types[of[k + 1] + 1])")
            end
        end
        seek(io, next)
    end
    write(to, join(sort!(lines), "\n"), "\n")
end
main(ARGS...)
