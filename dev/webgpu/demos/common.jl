# what the demos share: a place for their arrays, and colours
const GPU_ = WebGPUBackend()
const V3 = NTuple{3,Float32}
@inline byte(x::Float32) = unsafe_trunc(UInt32, 255f0 * clamp(x, 0f0, 1f0))
@inline rgb(r::Float32, g::Float32, b::Float32) = byte(r) | byte(g) << 8 | byte(b) << 16 | 0xff000000
@inline shake(u::UInt32) = (u = u * 0x2c1b3c6d; u = xor(u, u >> 12); u = u * 0x297a2d39; u = xor(u, u >> 15); u * 0x1b56c4e9)
@inline unit(u::UInt32) = Float32(u >> 8) * 5.9604645f-8      # 0 to 1
