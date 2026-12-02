# A String's or a byte Vector's bytes written into an IOBuffer by overlay, as src/patch/string.jl's String
# operations: Base writes a String or a SubString of one (base/strings/io.jl:246 write,
# unsafe_write(io, pointer(s), sizeof(s))), or a byte Vector, as Ryu's show of a float writes its digits
# (base/io.jl:841 write of a StridedArray, unsafe_write(s, pointer(A), elsize(A) * length(A))), through
# a raw pointer to its bytes, and WasmGC has no raw memory, so the method is
# replaced in WasmTarget's overlay method table (METHOD_TABLE, src/julia/interpreter.jl) for the buffer
# whose data array the bytes are copied into (base/iobuffer.jl:822 unsafe_write of a GenericIOBuffer),
# the String's data shared as a byte Memory (src/julia/wasm_array.jl wasm_string_memory), or the
# Vector itself, in place of its pointer, as dart's string patches copy their WasmArray. The overlay is consistent: natively it
# computes Base's answer. Any other IO stays Base's, a located rejection where it is reached.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

# Base's body of unsafe_write(to::GenericIOBuffer, p, nb) (base/iobuffer.jl:822), its source the
# String's bytes from its offset or the byte Vector's from its first: its _unsafe_write's copy
# (iobuffer.jl:849, unsafe_copyto! from the pointer into the buffer's data) is copyto! from the bytes
# shared as a Memory, or from the Vector, an array.copy
@quarantine pin"julia/base/strings/io.jl:246 write" "julia/base/strings/io.jl:246 write of a String or SubString{String}, and julia/base/io.jl:841 write of a byte Vector, write their bytes from pointer(s) (julia/base/iobuffer.jl:822 unsafe_write into a GenericIOBuffer, unsafe_copyto! from the pointer); WasmGC copies the String's data array, or the Vector's, into the buffer's (array.copy)" Base.write @consistent_overlay METHOD_TABLE function Base.write(to::Base.GenericIOBuffer, s::Union{String,SubString{String},Vector{UInt8}})::Int
    local src, from = s isa String ? (wasm_string_memory(s), 0) : s isa SubString{String} ? (wasm_string_memory(s.string), s.offset) : (s, 0)
    local nb = UInt(sizeof(s))
    Base.ensureroom(to, nb)
    local size = to.size
    local append = to.append
    local ptr = append ? size + 1 : to.ptr
    local data = to.data
    local start_offset = ptr - 1
    local to_write = max(0, min(nb, (min(Int(length(data))::Int - start_offset, to.maxsize - (start_offset - Base.get_offset(to)))) % UInt) % Int)
    copyto!(data, ptr, src, from + 1, to_write)
    to.size = max(size, start_offset + to_write)
    if !append
        to.ptr = ptr + to_write
    end
    return to_write
end

# Base's body of write(io, s::Symbol) (base/io.jl:884), unsafe_write of strlen's bytes from the name's
# jl_symbol_name pointer, a symbol's name holding no NUL: the bytes of its name, a String
# (src/julia/wasm_array.jl wasm_symbol_name), written as the String's own write above writes them
@quarantine pin"julia/base/io.jl:884 write" "julia/base/io.jl:884 write of a Symbol writes strlen's bytes from its jl_symbol_name pointer (unsafe_write); WasmGC writes its name's String, dart's Symbol.getName" Base.write @consistent_overlay METHOD_TABLE Base.write(to::Base.GenericIOBuffer, s::Symbol)::Int =
    write(to, wasm_symbol_name(s))

# Base's write of a String or a SubString{String} (base/strings/io.jl:246, unsafe_write(io, pointer(s),
# sizeof(s))) into an IOContext over a buffer, whose unsafe_write is the AbstractPipe's (base/io.jl:454),
# forwarding the pointer to the buffer's unsafe_write (base/iobuffer.jl:822): the string itself written to
# the buffer by the overlay above, which ports that unsafe_write, in place of its pointer; as dart's
# _StdSink.write forwards the object to its sink. It is overlaid for an IOContext over a GenericIOBuffer
# alone: over any other writer, write(writer, s) would dispatch to the writer's own write of a String where
# Base reaches its unsafe_write, and an overlay of AbstractPipe, which a program subtypes, would cover the
# subtype's own methods, the overlay table answering before Base's; those stay Base's, a located rejection
@quarantine pin"julia/base/strings/io.jl:246 write" "julia/base/strings/io.jl:246 write of a String or SubString{String} into an IOContext over a GenericIOBuffer is unsafe_write of pointer(s), which an AbstractPipe forwards to its pipe_writer's unsafe_write (julia/base/io.jl:454, julia/base/iobuffer.jl:822); WasmGC has no pointer, so the string itself is written to the buffer by its overlay, as dart's _StdSink.write forwards its object to its sink (sdk/lib/io/stdio.dart:429 _StdSink._write)" Base.write @consistent_overlay METHOD_TABLE Base.write(io::Base.IOContext{<:Base.GenericIOBuffer}, s::Union{String,SubString{String}})::Int =
    write(Base.pipe_writer(io)::Base.GenericIOBuffer, s)::Int

@quarantine pin"julia/base/io.jl:884 write" "julia/base/io.jl:884 write of a Symbol into an IOContext over a GenericIOBuffer calls unsafe_convert(Ptr{UInt8}, s) and strlen on jl_symbol_name; WasmGC writes its name's String to the underlying GenericIOBuffer" Base.write @consistent_overlay METHOD_TABLE Base.write(io::Base.IOContext{<:Base.GenericIOBuffer}, s::Symbol)::Int =
    write(Base.pipe_writer(io)::Base.GenericIOBuffer, wasm_symbol_name(s))::Int
