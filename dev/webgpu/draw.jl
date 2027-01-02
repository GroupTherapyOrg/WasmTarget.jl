"Show an image, `0xAABBGGRR` in each element, on the page's canvas. It stays on the GPU."
draw(a::WebGPUArray{UInt32,2}) = (ccall((:draw, "webgpu"), Cvoid, (Int32, Int32, Int32), (byte_at(a, 1) ÷ 4) % Int32, size(a, 1) % Int32, size(a, 2) % Int32); nothing)
