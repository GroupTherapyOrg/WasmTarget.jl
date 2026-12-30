module WasmTargetForwardDiffExt

using Base.Experimental: @overlay
using ForwardDiff
using ForwardDiff: Chunk
using WasmTarget: EXT_METHOD_TABLE

# How many derivatives one pass carries is part of a dual number's type, and ForwardDiff picks it from the input's length as the program
# runs: Julia compiles the code of each as it is met. A module holds the code of each it may meet, so it picks among fewer: the largest
# of these the input and the threshold allow. The derivatives are the same; an input of a length between two takes another pass.
@overlay EXT_METHOD_TABLE @inline function ForwardDiff.Chunk(input_length::Integer, threshold::Integer = ForwardDiff.DEFAULT_CHUNK_THRESHOLD)
    n = min(Int(input_length), Int(threshold))
    n >= 12 && return Chunk{12}()
    n >= 8 && return Chunk{8}()
    n >= 4 && return Chunk{4}()
    n == 3 && return Chunk{3}()
    n == 2 && return Chunk{2}()
    n == 1 && return Chunk{1}()
    return Chunk{0}()
end

end # module WasmTargetForwardDiffExt
