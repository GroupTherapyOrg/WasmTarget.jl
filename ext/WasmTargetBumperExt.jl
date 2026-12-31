module WasmTargetBumperExt

using Base.Experimental: @overlay
using Bumper: Bumper
using WasmTarget: EXT_METHOD_TABLE

# Bumper carves typed arrays out of raw slabs of bytes. A WasmGC array can be neither sliced nor read as another element type, so
# each allocation is an Array of its own, which the garbage collector frees
@overlay EXT_METHOD_TABLE Bumper.alloc!(buf, ::Type{T}, s::Vararg{Integer,N}) where {T,N} = Array{T,N}(undef, s...)
# The default buffer then holds only what `@alloc_ptr` asks for, not a slab of 1 MiB for each task
@overlay EXT_METHOD_TABLE Bumper.default_buffer() = Bumper.SlabBuffer{16}(; finalize = false)

end # module WasmTargetBumperExt
