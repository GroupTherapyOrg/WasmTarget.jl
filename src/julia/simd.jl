# Wasm SIMD128 primitives (WasmV128 / f32x4 / f64x2 / v128):
# Every primitive has an exact native Julia body (C3: native Julia and Wasm SIMD128 produce
# bit-for-bit identical results) and lowers directly to one Wasm SIMD128 instruction through
# LOWERED_PRIMITIVES (:simd arm, src/intrinsics.jl). Vector{WasmV128} lowers to WasmGC
# `(array (mut v128))`, giving single-instruction 128-bit SIMD loads and stores (`array.get` /
# `array.set`) with zero linear-memory marshalling.

@quarantine pin"sdk/lib/_wasm/wasm_types.dart:296 WasmV128" "helper reinterpreting four Float32 lanes into WasmV128 storage words natively" Base.reinterpret @inline function _f32x4_pack(a::Float32, b::Float32, c::Float32, d::Float32)::WasmV128
    return WasmV128(reinterpret(UInt32, a), reinterpret(UInt32, b), reinterpret(UInt32, c), reinterpret(UInt32, d))
end

@quarantine pin"sdk/lib/_wasm/wasm_types.dart:296 WasmV128" "helper reinterpreting two Float64 lanes into WasmV128 storage words natively" Base.reinterpret @inline function _f64x2_pack(a::Float64, b::Float64)::WasmV128
    local ba = reinterpret(UInt64, a)
    local bb = reinterpret(UInt64, b)
    return WasmV128(UInt32(ba & 0xffffffff), UInt32(ba >> 32), UInt32(bb & 0xffffffff), UInt32(bb >> 32))
end

@quarantine pin"sdk/lib/_wasm/wasm_types.dart:296 WasmV128" "helper extracting Float32 lane i (0..3) from WasmV128 storage words natively" Base.reinterpret @inline function _f32x4_lane(v::WasmV128, lane::Int)::Float32
    lane == 0 && return reinterpret(Float32, v.l0)
    lane == 1 && return reinterpret(Float32, v.l1)
    lane == 2 && return reinterpret(Float32, v.l2)
    lane == 3 && return reinterpret(Float32, v.l3)
    throw(BoundsError(v, lane))
end

@quarantine pin"sdk/lib/_wasm/wasm_types.dart:296 WasmV128" "helper extracting Float64 lane i (0..1) from WasmV128 storage words natively" Base.reinterpret @inline function _f64x2_lane(v::WasmV128, lane::Int)::Float64
    lane == 0 && return reinterpret(Float64, UInt64(v.l0) | (UInt64(v.l1) << 32))
    lane == 1 && return reinterpret(Float64, UInt64(v.l2) | (UInt64(v.l3) << 32))
    throw(BoundsError(v, lane))
end

@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:3969 InstructionsBuilder.f32x4_eq" "helper converting a lane Bool predicate to a 32-bit all-ones/all-zeros SIMD mask natively" Base.ifelse @inline _simd_mask32(cond::Bool)::UInt32 = ifelse(cond, 0xffffffff, 0x00000000)

# ---- f32x4 construction & lanes -----------------------------------------------------------------

"""
    wasm_f32x4(a::Float32, b::Float32, c::Float32, d::Float32) -> WasmV128

Construct a 4-lane `f32x4` SIMD vector from four `Float32` scalars.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4567 InstructionsBuilder.f32x4_replace_lane" "constructs an f32x4 v128 register from four Float32 lanes via f32x4.splat and three f32x4.replace_lane instructions" WasmTarget.WasmV128 @noinline function wasm_f32x4(a::Float32, b::Float32, c::Float32, d::Float32)::WasmV128
    return _f32x4_pack(a, b, c, d)
end

"""
    wasm_f32x4_splat(x::Float32) -> WasmV128

Broadcast `x` to all four lanes of an `f32x4` SIMD vector (`f32x4.splat`).
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:3947 InstructionsBuilder.f32x4_splat" "broadcasts a Float32 scalar across all four lanes of v128; lowered directly to f32x4.splat" WasmTarget.WasmV128 @noinline function wasm_f32x4_splat(x::Float32)::WasmV128
    local bits = reinterpret(UInt32, x)
    return WasmV128(bits, bits, bits, bits)
end

"""
    wasm_f32x4_extract(v::WasmV128, lane::Int) -> Float32

Extract lane `lane` (compile-time constant `0`, `1`, `2`, or `3`) from an `f32x4` vector (`f32x4.extract_lane`).
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4501 InstructionsBuilder.f32x4_extract_lane" "extracts Float32 lane 0..3 from v128; lowered directly to f32x4.extract_lane" WasmTarget.WasmV128 @noinline function wasm_f32x4_extract(v::WasmV128, lane::Int)::Float32
    return _f32x4_lane(v, lane)
end

"""
    wasm_f32x4_replace(v::WasmV128, lane::Int, x::Float32) -> WasmV128

Replace lane `lane` (compile-time constant `0`, `1`, `2`, or `3`) of `v` with `x` (`f32x4.replace_lane`).
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4567 InstructionsBuilder.f32x4_replace_lane" "replaces Float32 lane 0..3 of v128; lowered directly to f32x4.replace_lane" WasmTarget.WasmV128 @noinline function wasm_f32x4_replace(v::WasmV128, lane::Int, x::Float32)::WasmV128
    local bx = reinterpret(UInt32, x)
    lane == 0 && return WasmV128(bx, v.l1, v.l2, v.l3)
    lane == 1 && return WasmV128(v.l0, bx, v.l2, v.l3)
    lane == 2 && return WasmV128(v.l0, v.l1, bx, v.l3)
    lane == 3 && return WasmV128(v.l0, v.l1, v.l2, bx)
    throw(BoundsError(v, lane))
end

# ---- f32x4 arithmetic & unary -------------------------------------------------------------------

"""
    wasm_f32x4_add(a, b)

Lane-wise f32x4 addition, the instruction `f32x4.add`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4068 InstructionsBuilder.f32x4_add" "lane-wise f32x4 addition; lowered directly to f32x4.add" Base.:+ @noinline function wasm_f32x4_add(a::WasmV128, b::WasmV128)::WasmV128
    return _f32x4_pack(_f32x4_lane(a, 0) + _f32x4_lane(b, 0), _f32x4_lane(a, 1) + _f32x4_lane(b, 1),
                       _f32x4_lane(a, 2) + _f32x4_lane(b, 2), _f32x4_lane(a, 3) + _f32x4_lane(b, 3))
end

"""
    wasm_f32x4_sub(a, b)

Lane-wise f32x4 subtraction, the instruction `f32x4.sub`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4079 InstructionsBuilder.f32x4_sub" "lane-wise f32x4 subtraction; lowered directly to f32x4.sub" Base.:- @noinline function wasm_f32x4_sub(a::WasmV128, b::WasmV128)::WasmV128
    return _f32x4_pack(_f32x4_lane(a, 0) - _f32x4_lane(b, 0), _f32x4_lane(a, 1) - _f32x4_lane(b, 1),
                       _f32x4_lane(a, 2) - _f32x4_lane(b, 2), _f32x4_lane(a, 3) - _f32x4_lane(b, 3))
end

"""
    wasm_f32x4_mul(a, b)

Lane-wise f32x4 multiplication, the instruction `f32x4.mul`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4090 InstructionsBuilder.f32x4_mul" "lane-wise f32x4 multiplication; lowered directly to f32x4.mul" Base.:* @noinline function wasm_f32x4_mul(a::WasmV128, b::WasmV128)::WasmV128
    return _f32x4_pack(_f32x4_lane(a, 0) * _f32x4_lane(b, 0), _f32x4_lane(a, 1) * _f32x4_lane(b, 1),
                       _f32x4_lane(a, 2) * _f32x4_lane(b, 2), _f32x4_lane(a, 3) * _f32x4_lane(b, 3))
end

"""
    wasm_f32x4_div(a, b)

Lane-wise f32x4 division, the instruction `f32x4.div`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4101 InstructionsBuilder.f32x4_div" "lane-wise f32x4 division; lowered directly to f32x4.div" Base.:/ @noinline function wasm_f32x4_div(a::WasmV128, b::WasmV128)::WasmV128
    return _f32x4_pack(_f32x4_lane(a, 0) / _f32x4_lane(b, 0), _f32x4_lane(a, 1) / _f32x4_lane(b, 1),
                       _f32x4_lane(a, 2) / _f32x4_lane(b, 2), _f32x4_lane(a, 3) / _f32x4_lane(b, 3))
end

"""
    wasm_f32x4_min(a, b)

Lane-wise f32x4 IEEE minimum, the instruction `f32x4.min`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4112 InstructionsBuilder.f32x4_min" "lane-wise f32x4 IEEE minimum; lowered directly to f32x4.min" WasmTarget.WasmV128 @noinline function wasm_f32x4_min(a::WasmV128, b::WasmV128)::WasmV128
    return _f32x4_pack(min(_f32x4_lane(a, 0), _f32x4_lane(b, 0)), min(_f32x4_lane(a, 1), _f32x4_lane(b, 1)),
                       min(_f32x4_lane(a, 2), _f32x4_lane(b, 2)), min(_f32x4_lane(a, 3), _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_max(a, b)

Lane-wise f32x4 IEEE maximum, the instruction `f32x4.max`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4123 InstructionsBuilder.f32x4_max" "lane-wise f32x4 IEEE maximum; lowered directly to f32x4.max" WasmTarget.WasmV128 @noinline function wasm_f32x4_max(a::WasmV128, b::WasmV128)::WasmV128
    return _f32x4_pack(max(_f32x4_lane(a, 0), _f32x4_lane(b, 0)), max(_f32x4_lane(a, 1), _f32x4_lane(b, 1)),
                       max(_f32x4_lane(a, 2), _f32x4_lane(b, 2)), max(_f32x4_lane(a, 3), _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_abs(a)

Lane-wise f32x4 absolute value, the instruction `f32x4.abs`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4035 InstructionsBuilder.f32x4_abs" "lane-wise f32x4 absolute value; lowered directly to f32x4.abs" WasmTarget.WasmV128 @noinline function wasm_f32x4_abs(a::WasmV128)::WasmV128
    return _f32x4_pack(abs(_f32x4_lane(a, 0)), abs(_f32x4_lane(a, 1)), abs(_f32x4_lane(a, 2)), abs(_f32x4_lane(a, 3)))
end

"""
    wasm_f32x4_neg(a)

Lane-wise f32x4 negation, the instruction `f32x4.neg`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4046 InstructionsBuilder.f32x4_neg" "lane-wise f32x4 negation; lowered directly to f32x4.neg" Base.:- @noinline function wasm_f32x4_neg(a::WasmV128)::WasmV128
    return _f32x4_pack(-_f32x4_lane(a, 0), -_f32x4_lane(a, 1), -_f32x4_lane(a, 2), -_f32x4_lane(a, 3))
end

"""
    wasm_f32x4_sqrt(a)

Lane-wise f32x4 square root, the instruction `f32x4.sqrt`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4057 InstructionsBuilder.f32x4_sqrt" "lane-wise f32x4 square root; lowered directly to f32x4.sqrt" WasmTarget.WasmV128 @noinline function wasm_f32x4_sqrt(a::WasmV128)::WasmV128
    return _f32x4_pack(Base.sqrt_llvm(_f32x4_lane(a, 0)), Base.sqrt_llvm(_f32x4_lane(a, 1)), Base.sqrt_llvm(_f32x4_lane(a, 2)), Base.sqrt_llvm(_f32x4_lane(a, 3)))
end

"""
    wasm_f32x4_ceil(a)

Lane-wise f32x4 ceiling, the instruction `f32x4.ceil`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4234 InstructionsBuilder.f32x4_ceil" "lane-wise f32x4 ceiling; lowered directly to f32x4.ceil" WasmTarget.WasmV128 @noinline function wasm_f32x4_ceil(a::WasmV128)::WasmV128
    return _f32x4_pack(ceil(_f32x4_lane(a, 0)), ceil(_f32x4_lane(a, 1)), ceil(_f32x4_lane(a, 2)), ceil(_f32x4_lane(a, 3)))
end

"""
    wasm_f32x4_floor(a)

Lane-wise f32x4 floor, the instruction `f32x4.floor`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4246 InstructionsBuilder.f32x4_floor" "lane-wise f32x4 floor; lowered directly to f32x4.floor" WasmTarget.WasmV128 @noinline function wasm_f32x4_floor(a::WasmV128)::WasmV128
    return _f32x4_pack(floor(_f32x4_lane(a, 0)), floor(_f32x4_lane(a, 1)), floor(_f32x4_lane(a, 2)), floor(_f32x4_lane(a, 3)))
end

# ---- f32x4 comparisons (produce all-ones / all-zeros 32-bit lane masks) -------------------------

"""
    wasm_f32x4_eq(a, b)

Lane-wise f32x4 equality mask, the instruction `f32x4.eq`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:3969 InstructionsBuilder.f32x4_eq" "lane-wise f32x4 equality mask; lowered directly to f32x4.eq" Base.:(==) @noinline function wasm_f32x4_eq(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(_simd_mask32(_f32x4_lane(a, 0) == _f32x4_lane(b, 0)), _simd_mask32(_f32x4_lane(a, 1) == _f32x4_lane(b, 1)),
                    _simd_mask32(_f32x4_lane(a, 2) == _f32x4_lane(b, 2)), _simd_mask32(_f32x4_lane(a, 3) == _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_ne(a, b)

Lane-wise f32x4 inequality mask, the instruction `f32x4.ne`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:3980 InstructionsBuilder.f32x4_ne" "lane-wise f32x4 inequality mask; lowered directly to f32x4.ne" Base.:!= @noinline function wasm_f32x4_ne(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(_simd_mask32(_f32x4_lane(a, 0) != _f32x4_lane(b, 0)), _simd_mask32(_f32x4_lane(a, 1) != _f32x4_lane(b, 1)),
                    _simd_mask32(_f32x4_lane(a, 2) != _f32x4_lane(b, 2)), _simd_mask32(_f32x4_lane(a, 3) != _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_lt(a, b)

Lane-wise f32x4 less-than mask, the instruction `f32x4.lt`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:3991 InstructionsBuilder.f32x4_lt" "lane-wise f32x4 less-than mask; lowered directly to f32x4.lt" Base.:< @noinline function wasm_f32x4_lt(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(_simd_mask32(_f32x4_lane(a, 0) < _f32x4_lane(b, 0)), _simd_mask32(_f32x4_lane(a, 1) < _f32x4_lane(b, 1)),
                    _simd_mask32(_f32x4_lane(a, 2) < _f32x4_lane(b, 2)), _simd_mask32(_f32x4_lane(a, 3) < _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_gt(a, b)

Lane-wise f32x4 greater-than mask, the instruction `f32x4.gt`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4002 InstructionsBuilder.f32x4_gt" "lane-wise f32x4 greater-than mask; lowered directly to f32x4.gt" Base.:> @noinline function wasm_f32x4_gt(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(_simd_mask32(_f32x4_lane(a, 0) > _f32x4_lane(b, 0)), _simd_mask32(_f32x4_lane(a, 1) > _f32x4_lane(b, 1)),
                    _simd_mask32(_f32x4_lane(a, 2) > _f32x4_lane(b, 2)), _simd_mask32(_f32x4_lane(a, 3) > _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_le(a, b)

Lane-wise f32x4 less-or-equal mask, the instruction `f32x4.le`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4013 InstructionsBuilder.f32x4_le" "lane-wise f32x4 less-or-equal mask; lowered directly to f32x4.le" Base.:<= @noinline function wasm_f32x4_le(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(_simd_mask32(_f32x4_lane(a, 0) <= _f32x4_lane(b, 0)), _simd_mask32(_f32x4_lane(a, 1) <= _f32x4_lane(b, 1)),
                    _simd_mask32(_f32x4_lane(a, 2) <= _f32x4_lane(b, 2)), _simd_mask32(_f32x4_lane(a, 3) <= _f32x4_lane(b, 3)))
end

"""
    wasm_f32x4_ge(a, b)

Lane-wise f32x4 greater-or-equal mask, the instruction `f32x4.ge`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4024 InstructionsBuilder.f32x4_ge" "lane-wise f32x4 greater-or-equal mask; lowered directly to f32x4.ge" Base.:>= @noinline function wasm_f32x4_ge(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(_simd_mask32(_f32x4_lane(a, 0) >= _f32x4_lane(b, 0)), _simd_mask32(_f32x4_lane(a, 1) >= _f32x4_lane(b, 1)),
                    _simd_mask32(_f32x4_lane(a, 2) >= _f32x4_lane(b, 2)), _simd_mask32(_f32x4_lane(a, 3) >= _f32x4_lane(b, 3)))
end

# ---- f64x2 construction, lanes & arithmetic -----------------------------------------------------

"""
    wasm_f64x2(a, b)

Constructs an f64x2 v128 register from two Float64 lanes via f64x2.splat and f64x2.replace_lane.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4578 InstructionsBuilder.f64x2_replace_lane" "constructs an f64x2 v128 register from two Float64 lanes via f64x2.splat and f64x2.replace_lane" WasmTarget.WasmV128 @noinline function wasm_f64x2(a::Float64, b::Float64)::WasmV128
    return _f64x2_pack(a, b)
end

"""
    wasm_f64x2_splat(x)

Broadcasts a Float64 scalar across both lanes of v128, the instruction `f64x2.splat`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:3958 InstructionsBuilder.f64x2_splat" "broadcasts a Float64 scalar across both lanes of v128; lowered directly to f64x2.splat" WasmTarget.WasmV128 @noinline function wasm_f64x2_splat(x::Float64)::WasmV128
    return _f64x2_pack(x, x)
end

"""
    wasm_f64x2_extract(v, lane)

Extracts Float64 lane 0 or 1 from v128, the instruction `f64x2.extract_lane`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4512 InstructionsBuilder.f64x2_extract_lane" "extracts Float64 lane 0 or 1 from v128; lowered directly to f64x2.extract_lane" WasmTarget.WasmV128 @noinline function wasm_f64x2_extract(v::WasmV128, lane::Int)::Float64
    return _f64x2_lane(v, lane)
end

"""
    wasm_f64x2_replace(v, lane, x)

Replaces Float64 lane 0 or 1 of v128, the instruction `f64x2.replace_lane`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4578 InstructionsBuilder.f64x2_replace_lane" "replaces Float64 lane 0 or 1 of v128; lowered directly to f64x2.replace_lane" WasmTarget.WasmV128 @noinline function wasm_f64x2_replace(v::WasmV128, lane::Int, x::Float64)::WasmV128
    local bx = reinterpret(UInt64, x)
    local lo = UInt32(bx & 0xffffffff)
    local hi = UInt32(bx >> 32)
    lane == 0 && return WasmV128(lo, hi, v.l2, v.l3)
    lane == 1 && return WasmV128(v.l0, v.l1, lo, hi)
    throw(BoundsError(v, lane))
end

"""
    wasm_f64x2_add(a, b)

Lane-wise f64x2 addition, the instruction `f64x2.add`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4303 InstructionsBuilder.f64x2_add" "lane-wise f64x2 addition; lowered directly to f64x2.add" Base.:+ @noinline function wasm_f64x2_add(a::WasmV128, b::WasmV128)::WasmV128
    return _f64x2_pack(_f64x2_lane(a, 0) + _f64x2_lane(b, 0), _f64x2_lane(a, 1) + _f64x2_lane(b, 1))
end

"""
    wasm_f64x2_sub(a, b)

Lane-wise f64x2 subtraction, the instruction `f64x2.sub`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4314 InstructionsBuilder.f64x2_sub" "lane-wise f64x2 subtraction; lowered directly to f64x2.sub" Base.:- @noinline function wasm_f64x2_sub(a::WasmV128, b::WasmV128)::WasmV128
    return _f64x2_pack(_f64x2_lane(a, 0) - _f64x2_lane(b, 0), _f64x2_lane(a, 1) - _f64x2_lane(b, 1))
end

"""
    wasm_f64x2_mul(a, b)

Lane-wise f64x2 multiplication, the instruction `f64x2.mul`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4325 InstructionsBuilder.f64x2_mul" "lane-wise f64x2 multiplication; lowered directly to f64x2.mul" Base.:* @noinline function wasm_f64x2_mul(a::WasmV128, b::WasmV128)::WasmV128
    return _f64x2_pack(_f64x2_lane(a, 0) * _f64x2_lane(b, 0), _f64x2_lane(a, 1) * _f64x2_lane(b, 1))
end

"""
    wasm_f64x2_div(a, b)

Lane-wise f64x2 division, the instruction `f64x2.div`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4336 InstructionsBuilder.f64x2_div" "lane-wise f64x2 division; lowered directly to f64x2.div" Base.:/ @noinline function wasm_f64x2_div(a::WasmV128, b::WasmV128)::WasmV128
    return _f64x2_pack(_f64x2_lane(a, 0) / _f64x2_lane(b, 0), _f64x2_lane(a, 1) / _f64x2_lane(b, 1))
end

"""
    wasm_f64x2_min(a, b)

Lane-wise f64x2 IEEE minimum, the instruction `f64x2.min`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4347 InstructionsBuilder.f64x2_min" "lane-wise f64x2 IEEE minimum; lowered directly to f64x2.min" WasmTarget.WasmV128 @noinline function wasm_f64x2_min(a::WasmV128, b::WasmV128)::WasmV128
    return _f64x2_pack(min(_f64x2_lane(a, 0), _f64x2_lane(b, 0)), min(_f64x2_lane(a, 1), _f64x2_lane(b, 1)))
end

"""
    wasm_f64x2_max(a, b)

Lane-wise f64x2 IEEE maximum, the instruction `f64x2.max`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4358 InstructionsBuilder.f64x2_max" "lane-wise f64x2 IEEE maximum; lowered directly to f64x2.max" WasmTarget.WasmV128 @noinline function wasm_f64x2_max(a::WasmV128, b::WasmV128)::WasmV128
    return _f64x2_pack(max(_f64x2_lane(a, 0), _f64x2_lane(b, 0)), max(_f64x2_lane(a, 1), _f64x2_lane(b, 1)))
end

"""
    wasm_f64x2_abs(a)

Lane-wise f64x2 absolute value, the instruction `f64x2.abs`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4222 InstructionsBuilder.f64x2_abs" "lane-wise f64x2 absolute value; lowered directly to f64x2.abs" WasmTarget.WasmV128 @noinline function wasm_f64x2_abs(a::WasmV128)::WasmV128
    return _f64x2_pack(abs(_f64x2_lane(a, 0)), abs(_f64x2_lane(a, 1)))
end

"""
    wasm_f64x2_neg(a)

Lane-wise f64x2 negation, the instruction `f64x2.neg`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4281 InstructionsBuilder.f64x2_neg" "lane-wise f64x2 negation; lowered directly to f64x2.neg" Base.:- @noinline function wasm_f64x2_neg(a::WasmV128)::WasmV128
    return _f64x2_pack(-_f64x2_lane(a, 0), -_f64x2_lane(a, 1))
end

"""
    wasm_f64x2_sqrt(a)

Lane-wise f64x2 square root, the instruction `f64x2.sqrt`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4292 InstructionsBuilder.f64x2_sqrt" "lane-wise f64x2 square root; lowered directly to f64x2.sqrt" WasmTarget.WasmV128 @noinline function wasm_f64x2_sqrt(a::WasmV128)::WasmV128
    return _f64x2_pack(Base.sqrt_llvm(_f64x2_lane(a, 0)), Base.sqrt_llvm(_f64x2_lane(a, 1)))
end

# ---- v128 bitwise & bitselect -------------------------------------------------------------------

"""
    wasm_v128_and(a, b)

Bitwise AND of two v128 registers, the instruction `v128.and`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4820 InstructionsBuilder.v128_and" "bitwise AND of two v128 registers; lowered directly to v128.and" Base.:& @noinline function wasm_v128_and(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(a.l0 & b.l0, a.l1 & b.l1, a.l2 & b.l2, a.l3 & b.l3)
end

"""
    wasm_v128_or(a, b)

Bitwise OR of two v128 registers, the instruction `v128.or`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4842 InstructionsBuilder.v128_or" "bitwise OR of two v128 registers; lowered directly to v128.or" Base.:| @noinline function wasm_v128_or(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(a.l0 | b.l0, a.l1 | b.l1, a.l2 | b.l2, a.l3 | b.l3)
end

"""
    wasm_v128_xor(a, b)

Bitwise XOR of two v128 registers, the instruction `v128.xor`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4853 InstructionsBuilder.v128_xor" "bitwise XOR of two v128 registers; lowered directly to v128.xor" WasmTarget.WasmV128 @noinline function wasm_v128_xor(a::WasmV128, b::WasmV128)::WasmV128
    return WasmV128(xor(a.l0, b.l0), xor(a.l1, b.l1), xor(a.l2, b.l2), xor(a.l3, b.l3))
end

"""
    wasm_v128_not(a)

Bitwise NOT of a v128 register, the instruction `v128.not`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4809 InstructionsBuilder.v128_not" "bitwise NOT of a v128 register; lowered directly to v128.not" Base.:~ @noinline function wasm_v128_not(a::WasmV128)::WasmV128
    return WasmV128(~a.l0, ~a.l1, ~a.l2, ~a.l3)
end

"""
    wasm_v128_bitselect(v1, v2, mask)

Bitwise select (v1 & mask) | (v2 & ~mask) over v128 registers, the instruction `v128.bitselect`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4864 InstructionsBuilder.v128_bitselect" "bitwise select (v1 & mask) | (v2 & ~mask) over v128 registers; lowered directly to v128.bitselect" Base.:& @noinline function wasm_v128_bitselect(v1::WasmV128, v2::WasmV128, mask::WasmV128)::WasmV128
    return WasmV128((v1.l0 & mask.l0) | (v2.l0 & ~mask.l0),
                    (v1.l1 & mask.l1) | (v2.l1 & ~mask.l1),
                    (v1.l2 & mask.l2) | (v2.l2 & ~mask.l2),
                    (v1.l3 & mask.l3) | (v2.l3 & ~mask.l3))
end

# ---- Horizontal reduction helpers (composed purely from extract_lane) ---------------------------

"""
    wasm_f32x4_sum(a)

The sum of the four Float32 lanes.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4501 InstructionsBuilder.f32x4_extract_lane" "horizontal sum of the four Float32 lanes of a WasmV128 using f32x4.extract_lane" Base.:+ @inline function wasm_f32x4_sum(v::WasmV128)::Float32
    return (wasm_f32x4_extract(v, 0) + wasm_f32x4_extract(v, 1)) +
           (wasm_f32x4_extract(v, 2) + wasm_f32x4_extract(v, 3))
end

"""
    wasm_f64x2_sum(a)

The sum of the two Float64 lanes.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:4512 InstructionsBuilder.f64x2_extract_lane" "horizontal sum of the two Float64 lanes of a WasmV128 using f64x2.extract_lane" Base.:+ @inline function wasm_f64x2_sum(v::WasmV128)::Float64
    return wasm_f64x2_extract(v, 0) + wasm_f64x2_extract(v, 1)
end
