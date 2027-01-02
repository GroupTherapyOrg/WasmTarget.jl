# The page's GPU, as a library its JavaScript has (web/gpu.mjs of WasmREPL): a call copies what it is given a pointer to, as with any C library.
struct Page <: Executor; end
executor() = Page()
resize_heap(::Page, n::Int) = ccall((:gpu_resize, "webgpu"), Cvoid, (Int32,), n)
write_heap(::Page, at::Int, w::Vector{UInt32}) = isempty(w) ? nothing : ccall((:gpu_write, "webgpu"), Cvoid, (Int32, Ptr{UInt32}, Int32), at, w, length(w))
function read_heap(::Page, at::Int, n::Int)
    w = Vector{UInt32}(undef, n)
    n == 0 || ccall((:gpu_read, "webgpu"), Int32, (Int32, Ptr{UInt32}, Int32), at, w, n) == 0 || failed()
    return w
end
failed() = error(unsafe_string(ccall((:gpu_message, "webgpu"), Ptr{UInt8}, ())))

# The shaders made, each with the world it was last right in. In a later one a method or a constant it uses may be another: it is written again, and a
# text the GPU has is not given to it twice.
mutable struct Shader; pipeline::Int32; world::UInt; end
const SHADERS = Dict{Any,Shader}()                           # by kernel, arguments and size of a group
const PIPELINES = Dict{Tuple{String,Dims{3}},Int32}()
function run_kernel(::Page, @nospecialize(G), @nospecialize(TT), args::Vector{UInt32}, items::Dims{3}, groups::Dims{3})
    world = Base.get_world_counter(); s = get!(() -> Shader(0, 0), SHADERS, (G, TT, items))
    if s.world != world
        code = shader(G, TT, world); s.pipeline = get!(() -> pipeline(code, items), PIPELINES, (code, items)); s.world = world
    end
    ccall((:gpu_run, "webgpu"), Int32, (Int32, Ptr{UInt32}, Int32, Int32, Int32, Int32), s.pipeline, args, length(args), groups[1], groups[2], groups[3]) == 0 || failed()
    return nothing
end
function pipeline(code::String, items::Dims{3})
    k = Int32(length(PIPELINES) + 1)
    ccall((:gpu_pipeline, "webgpu"), Int32, (Int32, Ptr{UInt8}, Int32, Int32, Int32, Int32), k, code, sizeof(code), items[1], items[2], items[3]) == 0 || failed()
    return k
end

"The color of three numbers from 0 to 1, for an image."
@inline rgb(r, g, b) = (c(x) = unsafe_trunc(UInt32, 255f0 * clamp(Float32(x), 0f0, 1f0)); c(r) | c(g) << 8 | c(b) << 16 | 0xff000000)
"""
    show_image(a)

Show a matrix of colors (`rgb(r, g, b)`) that is on the GPU under the prompt. Called again in one input, it draws on the same picture, so a loop is
an animation.
"""
show_image(a::WebGPUMatrix{UInt32}) = (ccall((:gpu_draw, "webgpu"), Int32, (Int32, Int32, Int32), byte_at(a, 1) ÷ 4, size(a, 1), size(a, 2)) == 0 || failed(); nothing)
