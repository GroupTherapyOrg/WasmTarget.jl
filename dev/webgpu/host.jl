# a compiled program's GPU: the browser's, by the JavaScript module "webgpu" (webgpu.mjs)
struct Page <: Executor; end
executor() = Page()
function put_words(w::Vector{UInt32})
    n = length(w); ccall((:begin, "webgpu"), Cvoid, (Int32,), n % Int32); i = 1
    @inbounds while i + 3 <= n
        ccall((:put4, "webgpu"), Cvoid, (UInt32, UInt32, UInt32, UInt32), w[i], w[i+1], w[i+2], w[i+3]); i += 4
    end
    @inbounds while i <= n; ccall((:put, "webgpu"), Cvoid, (UInt32,), w[i]); i += 1; end
end
resize_heap(::Page, n::Int) = ccall((:resize, "webgpu"), Cvoid, (Int32,), n % Int32)
write_heap(::Page, at::Int, w::Vector{UInt32}) = (put_words(w); ccall((:write, "webgpu"), Cvoid, (Int32,), at % Int32))
function read_heap(::Page, at::Int, n::Int)
    ccall((:read, "webgpu"), Cvoid, (Int32, Int32), at % Int32, n % Int32)
    return UInt32[ccall((:get, "webgpu"), UInt32, (Int32,), (i - 1) % Int32) for i in 1:n]
end
# (the word kernels leave errors in comes with every read)
check_errors!(x::Page) = (ccall((:flag, "webgpu"), Int32, ()) == 0 && return; write_heap(x, 0, UInt32[0]); throw(KernelError()))
# the shader of a kernel and its key: constants of the code that launches it, made when that is compiled (as WebGPU.jl's `kernel_info`)
function kernel_code_generator(world::UInt, source, self, G, TT)
    @nospecialize
    F = G.parameters[1]; A = TT.parameters[1]; code = shader(F, A, world)
    m = CC.findsup(Tuple{F,A.parameters...}, CC.OverlayMethodTable(world, GPU))[1]
    ci = Core.GeneratedFunctionStub(identity, Core.svec(:kernel_code, :G, :TT), Core.svec())(world, source, QuoteNode((code, hash(code) % UInt32)))
    ci.edges = Core.svec(CC.specialize_method(m)); return ci
end
@eval function kernel_code(G, TT)
    $(Expr(:meta, :generated_only))
    $(Expr(:meta, :generated, kernel_code_generator))
end
function run_kernel(::Page, ::Type{G}, ::Type{TT}, args::Vector{UInt32}, items::Dims{3}, groups::Dims{3}) where {G,TT}
    code, k = kernel_code(G, TT)
    key = xor(k, (items[1] % UInt32) * 0x9e3779b1, (items[2] % UInt32) * 0x85ebca77, (items[3] % UInt32) * 0xc2b2ae3d) % Int32
    if ccall((:known, "webgpu"), Int32, (Int32,), key) == 0
        ccall((:pipeline, "webgpu"), Cvoid, (Int32, Any, Int32, Int32, Int32), key, WasmTarget.to_js_string(code), items[1] % Int32, items[2] % Int32, items[3] % Int32)
    end
    put_words(args); ccall((:run, "webgpu"), Cvoid, (Int32, Int32, Int32, Int32), key, groups[1] % Int32, groups[2] % Int32, groups[3] % Int32)
    return nothing
end

# a program in a page is not at a prompt (GPUArraysCore asks before it refuses or warns of scalar indexing)
WasmTarget.@wasm_overlay Base.isinteractive() = false
