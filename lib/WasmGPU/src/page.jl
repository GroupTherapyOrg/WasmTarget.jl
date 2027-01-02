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

# The shaders made, each with the code Julia's compiler keeps for its kernel. Julia ends that code when a method or a constant it uses is another, as
# it does for a program's own, and then the shader is written again. (GPUCompiler.jl keeps its kernels in the same way.)
mutable struct Shader; pipeline::Int32; kept::Union{Nothing,Core.CodeInstance}; end
const SHADERS = Dict{Any,Shader}()                           # by kernel, arguments and size of a group
const PIPELINES = Dict{Tuple{String,Dims{3}},Int32}()
function run_kernel(::Page, @nospecialize(G), @nospecialize(TT), args::Vector{UInt32}, items::Dims{3}, groups::Dims{3})
    world = Base.get_world_counter(); s = get!(() -> Shader(0, nothing), SHADERS, (G, TT, items)); kept = s.kept
    if kept === nothing || kept.max_world < world
        code = shader(G, TT, world); s.pipeline = get!(() -> pipeline(code, items), PIPELINES, (code, items)); s.kept = kept_code(G, TT, world)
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

# A picture that goes on when its line is done: the page calls `next_frame` while the picture can be seen and Julia has nothing else to do. It has it as a
# C library has a function it is given, so a frame has no source text to read.
const LIVE = Ref{Any}(nothing)
set_live(f::Ptr{Cvoid}) = ccall((:gpu_live, "webgpu"), Cvoid, (Ptr{Cvoid},), f)
"What the page calls for a frame. An error ends the animation, and is said under the picture."
function next_frame(x::Float32, y::Float32, t::Float32)
    LIVE[] === nothing && return nothing
    try; (f, image) = LIVE[]; Base.invokelatest(f, x, y, t); show_image(image)
    catch e; animate(); s = "ERROR: " * sprint(showerror, e); ccall((:gpu_said, "webgpu"), Cvoid, (Ptr{UInt8}, Int32), s, sizeof(s)); end
    return nothing
end
"""
    animate(image) do x, y, t
        # change `image`
    end

Draw a matrix of colors (`rgb(r, g, b)`) that is on the GPU under the prompt, again and again. `x` and `y` are where the mouse is over it, from 0 to 1,
and `t` is the time in seconds. The prompt stays free: a function that is defined anew is the next frame's. Another `animate` takes its place, and
`animate()` ends it.
"""
function animate(f, image::WebGPUMatrix{UInt32})
    LIVE[] = (f, image); f(0.5f0, 0.5f0, 0f0); show_image(image); set_live(@cfunction(next_frame, Cvoid, (Float32, Float32, Float32))); return nothing
end
animate() = (LIVE[] = nothing; set_live(C_NULL))
