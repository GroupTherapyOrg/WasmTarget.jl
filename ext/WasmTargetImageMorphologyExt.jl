module WasmTargetImageMorphologyExt

using WasmTarget, ImageMorphology
const Shapes = ImageMorphology.StructuringElements

# The shape around a pixel, by its radius. ImageMorphology's own (strel_diamond.jl, strel_box.jl) assign `r` again after a closure took it, so Julia
# keeps it in a box whose type nobody knows, and the size computed from it is any type's product. These are those methods with one name for each value.
WasmTarget.@wasm_overlay function Shapes.strel_diamond(img::AbstractArray{T,N}, dims = ImageMorphology.coords_spatial(img); r::Union{Nothing,Int} = nothing) where {T,N}
    over = Shapes._to_dims(Val(N), dims)
    radius = r === nothing ? 1 : r
    sz = ntuple(i -> !isempty(over) && in(i, over) ? 2radius + 1 : 1, Val(N))
    return Shapes.strel_diamond(sz, over; r = radius)
end
WasmTarget.@wasm_overlay function Shapes.strel_box(A::AbstractArray{T,N}, dims = ImageMorphology.coords_spatial(A); r::Union{Nothing,Dims{N},Int} = nothing) where {T,N}
    over = Shapes._to_dims(Val(N), dims)
    radii = r === nothing ? ntuple(_ -> 1, Val(N)) : r isa Int ? ntuple(_ -> r, Val(N)) : r
    return Shapes.strel_box(ntuple(i -> !isempty(over) && in(i, over) ? 2radii[i] + 1 : 1, Val(N)), over)
end

# (component_boxes, connected.jl, gives its name `boxes` a second value, which its own comprehension reads)
WasmTarget.@wasm_overlay function ImageMorphology.component_boxes(A::AbstractArray{T,N}) where {T<:Integer,N}
    mn, mx = extrema(A)
    mn == 0 || mn == 1 || throw(ArgumentError("The input labeled array should contain background label `0` as the minimum value"))
    R = CartesianIndices(A)
    # (an unsigned label has no -1)
    count, offset = mn == 1 ? (mx, 0) : (1 + mx, -1)
    lows = ImageMorphology.OffsetArrays.OffsetArray(fill(last(R), count), offset)
    highs = ImageMorphology.OffsetArrays.OffsetArray(fill(first(R), count), offset)
    for i in R
        label = A[i]
        lows[label] = min(i, lows[label])
        highs[label] = max(i, highs[label])
    end
    return [lows[k]:highs[k] for k in axes(lows, 1)]
end

end # module WasmTargetImageMorphologyExt
