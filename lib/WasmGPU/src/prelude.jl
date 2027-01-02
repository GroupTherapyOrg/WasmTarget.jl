# Helper functions in each language, included in a text when it uses them. 64-bit integers are
# `vec2<u32>(low, high)`. WGSL masks shift amounts to the operand's width, so shifts by 32 or more
# of a 32-bit word are spelled out.

struct Helper
    deps::Vector{Symbol}
    code::String
end

const WGSL_PRELUDE = (
# (a GPU may divide by multiplying with 1/y, which is 0 to it past 2^126: WGSL promises no division there)
jl_div = Helper([], "fn jl_div(x: f32, y: f32) -> f32 { if (abs(y) > 0x1p126f) { return (x * 0.25f) / (y * 0.25f); } return x / y; }"),
jl_nonfinite = Helper([], "fn jl_nonfinite(bits: u32) -> f32 { return bitcast<f32>(bits); }"),
# the class of `x` as the bit of `llvm.is.fpclass`: signaling NaN, quiet NaN, then -inf, -normal,
# -subnormal, -0, +0, +subnormal, +normal, +inf
jl_fpclass = Helper([], """
fn jl_fpclass(x: f32) -> u32 {
  let b = bitcast<u32>(x);
  let e = b & 0x7f800000u;
  let m = b & 0x007fffffu;
  let negative = (b >> 31u) == 1u;
  if (e == 0x7f800000u) {
    if (m == 0u) { return select(512u, 4u, negative); }
    return select(1u, 2u, (m & 0x00400000u) != 0u);
  }
  if (e == 0u) {
    if (m == 0u) { return select(64u, 32u, negative); }
    return select(128u, 16u, negative);
  }
  return select(256u, 8u, negative);
}"""),
jl_isnan = Helper([], "fn jl_isnan(x: f32) -> bool { return (bitcast<u32>(x) & 0x7fffffffu) > 0x7f800000u; }"),
# llvm.round: halfway cases away from zero
jl_round = Helper([], """
fn jl_round(x: f32) -> f32 {
  let t = trunc(x);
  return select(t, t + sign(x), abs(x - t) >= 0.5f);
}"""),
jl_fshl = Helper([], """
fn jl_fshl(a: u32, b: u32, s: u32) -> u32 {
  let n = s & 31u;
  if (n == 0u) { return a; }
  return (a << n) | (b >> (32u - n));
}"""),
jl_fshr = Helper([], """
fn jl_fshr(a: u32, b: u32, s: u32) -> u32 {
  let n = s & 31u;
  if (n == 0u) { return b; }
  return (b >> n) | (a << (32u - n));
}"""),
# int -> float, rounded to nearest even (WGSL leaves the rounding of inexact conversions open)
jl_u32_to_f32 = Helper([], """
fn jl_u32_to_f32(x: u32) -> f32 {
  if (x < 0x1000000u) { return f32(x); }
  let lz = countLeadingZeros(x);
  let n = x << lz;
  var m = n >> 8u;
  let rest = n & 0xffu;
  if (rest > 0x80u || (rest == 0x80u && (m & 1u) == 1u)) { m = m + 1u; }
  return ldexp(f32(m), i32(8u - lz));
}"""),
jl_i32_to_f32 = Helper([:jl_u32_to_f32], """
fn jl_i32_to_f32(x: u32) -> f32 {
  let m = jl_u32_to_f32(select(x, 0u - x, bitcast<i32>(x) < 0i));
  return select(m, -m, bitcast<i32>(x) < 0i);
}"""),
jl_u64_to_f32 = Helper([:jl_u32_to_f32], """
fn jl_u64_to_f32(a: vec2<u32>) -> f32 {
  if (a.y == 0u) { return jl_u32_to_f32(a.x); }
  let lz = countLeadingZeros(a.y);
  let hi = (a.y << lz) | select(a.x >> (32u - lz), 0u, lz == 0u);
  let lo = a.x << lz;
  var m = hi >> 8u;
  let rest = hi & 0xffu;
  if (rest > 0x80u || (rest == 0x80u && (lo != 0u || (m & 1u) == 1u))) { m = m + 1u; }
  return ldexp(f32(m), i32(40u - lz));
}"""),
jl_i64_to_f32 = Helper([:jl_u64_to_f32, :jl_i64_neg], """
fn jl_i64_to_f32(a: vec2<u32>) -> f32 {
  let negative = bitcast<i32>(a.y) < 0i;
  let m = jl_u64_to_f32(select(a, jl_i64_neg(a), negative));
  return select(m, -m, negative);
}"""),
# float -> int, truncated; exact, as the float has 24 significant bits
jl_f32_to_u64 = Helper([], """
fn jl_f32_to_u64(x: f32) -> vec2<u32> {
  let hi = u32(x * 2.3283064365386963e-10f);
  return vec2<u32>(u32(x - f32(hi) * 4294967296.0f), hi);
}"""),
jl_f32_to_i64 = Helper([:jl_f32_to_u64, :jl_i64_neg], """
fn jl_f32_to_i64(x: f32) -> vec2<u32> {
  let u = jl_f32_to_u64(abs(x));
  return select(u, jl_i64_neg(u), x < 0.0f);
}"""),
jl_i64_add = Helper([], """
fn jl_i64_add(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let lo = a.x + b.x;
  return vec2<u32>(lo, a.y + b.y + select(0u, 1u, lo < a.x));
}"""),
jl_i64_sub = Helper([], """
fn jl_i64_sub(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  return vec2<u32>(a.x - b.x, a.y - b.y - select(0u, 1u, a.x < b.x));
}"""),
jl_i64_neg = Helper([:jl_i64_sub], "fn jl_i64_neg(a: vec2<u32>) -> vec2<u32> { return jl_i64_sub(vec2<u32>(0u, 0u), a); }"),
jl_mul_wide = Helper([], """
fn jl_mul_wide(a: u32, b: u32) -> vec2<u32> {
  let a0 = a & 0xffffu; let a1 = a >> 16u; let b0 = b & 0xffffu; let b1 = b >> 16u;
  let p00 = a0 * b0; let p01 = a0 * b1; let p10 = a1 * b0;
  let mid = (p00 >> 16u) + (p01 & 0xffffu) + (p10 & 0xffffu);
  return vec2<u32>((p00 & 0xffffu) | (mid << 16u), a1 * b1 + (p01 >> 16u) + (p10 >> 16u) + (mid >> 16u));
}"""),
# signed 32 x 32 -> 64 bits
jl_smul_wide = Helper([:jl_mul_wide], """
fn jl_smul_wide(a: u32, b: u32) -> vec2<u32> {
  let p = jl_mul_wide(a, b);
  return vec2<u32>(p.x, p.y - select(0u, b, bitcast<i32>(a) < 0i) - select(0u, a, bitcast<i32>(b) < 0i));
}"""),
# the high 64 bits of the 128-bit product, unsigned and signed
jl_u64_mulhi = Helper([:jl_mul_wide, :jl_i64_add], """
fn jl_u64_mulhi(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let ll = jl_mul_wide(a.x, b.x); let lh = jl_mul_wide(a.x, b.y);
  let hl = jl_mul_wide(a.y, b.x); let hh = jl_mul_wide(a.y, b.y);
  let m0 = ll.y + lh.x;
  let m1 = m0 + hl.x;
  let carry = select(0u, 1u, m0 < ll.y) + select(0u, 1u, m1 < m0);
  return jl_i64_add(jl_i64_add(hh, vec2<u32>(lh.y, 0u)), jl_i64_add(vec2<u32>(hl.y, 0u), vec2<u32>(carry, 0u)));
}"""),
jl_i64_mulhi = Helper([:jl_u64_mulhi, :jl_i64_sub], """
fn jl_i64_mulhi(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let h = jl_u64_mulhi(a, b);
  let ta = select(vec2<u32>(0u, 0u), b, bitcast<i32>(a.y) < 0i);
  let tb = select(vec2<u32>(0u, 0u), a, bitcast<i32>(b.y) < 0i);
  return jl_i64_sub(jl_i64_sub(h, ta), tb);
}"""),
jl_i64_fshl = Helper([:jl_i64_shl, :jl_i64_lshr], """
fn jl_i64_fshl(a: vec2<u32>, b: vec2<u32>, s: u32) -> vec2<u32> {
  let n = s & 63u;
  if (n == 0u) { return a; }
  return jl_i64_shl(a, n) | jl_i64_lshr(b, 64u - n);
}"""),
jl_i64_fshr = Helper([:jl_i64_shl, :jl_i64_lshr], """
fn jl_i64_fshr(a: vec2<u32>, b: vec2<u32>, s: u32) -> vec2<u32> {
  let n = s & 63u;
  if (n == 0u) { return b; }
  return jl_i64_lshr(b, n) | jl_i64_shl(a, 64u - n);
}"""),
jl_i64_mul = Helper([:jl_mul_wide], """
fn jl_i64_mul(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let p = jl_mul_wide(a.x, b.x);
  return vec2<u32>(p.x, p.y + a.x * b.y + a.y * b.x);
}"""),
jl_i64_shl = Helper([], """
fn jl_i64_shl(a: vec2<u32>, s: u32) -> vec2<u32> {
  let n = s & 63u;
  if (n == 0u) { return a; }
  if (n >= 32u) { return vec2<u32>(0u, a.x << (n - 32u)); }
  return vec2<u32>(a.x << n, (a.y << n) | (a.x >> (32u - n)));
}"""),
jl_i64_lshr = Helper([], """
fn jl_i64_lshr(a: vec2<u32>, s: u32) -> vec2<u32> {
  let n = s & 63u;
  if (n == 0u) { return a; }
  if (n >= 32u) { return vec2<u32>(a.y >> (n - 32u), 0u); }
  return vec2<u32>((a.x >> n) | (a.y << (32u - n)), a.y >> n);
}"""),
jl_i64_ashr = Helper([], """
fn jl_i64_ashr(a: vec2<u32>, s: u32) -> vec2<u32> {
  let n = s & 63u;
  if (n == 0u) { return a; }
  let h = bitcast<i32>(a.y);
  if (n >= 32u) { return vec2<u32>(bitcast<u32>(h >> (n - 32u)), bitcast<u32>(h >> 31u)); }
  return vec2<u32>((a.x >> n) | (a.y << (32u - n)), bitcast<u32>(h >> n));
}"""),
jl_i64_ult = Helper([], "fn jl_i64_ult(a: vec2<u32>, b: vec2<u32>) -> bool { return a.y < b.y || (a.y == b.y && a.x < b.x); }"),
jl_i64_slt = Helper([], """
fn jl_i64_slt(a: vec2<u32>, b: vec2<u32>) -> bool {
  let x = bitcast<i32>(a.y); let y = bitcast<i32>(b.y);
  return x < y || (x == y && a.x < b.x);
}"""),
jl_i64_abs = Helper([:jl_i64_neg], "fn jl_i64_abs(a: vec2<u32>) -> vec2<u32> { return select(a, jl_i64_neg(a), bitcast<i32>(a.y) < 0i); }"),
# quotient and remainder by shift and subtract, or one 32-bit division when both fit
jl_i64_udivrem = Helper([:jl_i64_ult, :jl_i64_sub], """
struct jl_divrem { q: vec2<u32>, r: vec2<u32> }
fn jl_i64_udivrem(a: vec2<u32>, b: vec2<u32>) -> jl_divrem {
  if (a.y == 0u && b.y == 0u) { return jl_divrem(vec2<u32>(a.x / b.x, 0u), vec2<u32>(a.x % b.x, 0u)); }
  var q = vec2<u32>(0u, 0u);
  var r = vec2<u32>(0u, 0u);
  for (var i = 63u; ; i = i - 1u) {
    r = vec2<u32>(r.x << 1u, (r.y << 1u) | (r.x >> 31u));
    r.x = r.x | (select(a.x >> i, a.y >> (i - 32u), i >= 32u) & 1u);
    if (!jl_i64_ult(r, b)) {
      r = jl_i64_sub(r, b);
      if (i >= 32u) { q.y = q.y | (1u << (i - 32u)); } else { q.x = q.x | (1u << i); }
    }
    if (i == 0u) { break; }
  }
  return jl_divrem(q, r);
}"""),
jl_i64_udiv = Helper([:jl_i64_udivrem], "fn jl_i64_udiv(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> { return jl_i64_udivrem(a, b).q; }"),
jl_i64_urem = Helper([:jl_i64_udivrem], "fn jl_i64_urem(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> { return jl_i64_udivrem(a, b).r; }"),
jl_i64_sdiv = Helper([:jl_i64_udivrem, :jl_i64_abs, :jl_i64_neg], """
fn jl_i64_sdiv(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let q = jl_i64_udivrem(jl_i64_abs(a), jl_i64_abs(b)).q;
  return select(q, jl_i64_neg(q), (bitcast<i32>(a.y) < 0i) != (bitcast<i32>(b.y) < 0i));
}"""),
jl_i64_srem = Helper([:jl_i64_udivrem, :jl_i64_abs, :jl_i64_neg], """
fn jl_i64_srem(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let r = jl_i64_udivrem(jl_i64_abs(a), jl_i64_abs(b)).r;
  return select(r, jl_i64_neg(r), bitcast<i32>(a.y) < 0i);
}"""),
jl_i64_ctlz = Helper([], "fn jl_i64_ctlz(a: vec2<u32>) -> vec2<u32> { return vec2<u32>(select(countLeadingZeros(a.y), 32u + countLeadingZeros(a.x), a.y == 0u), 0u); }"),
jl_i64_cttz = Helper([], "fn jl_i64_cttz(a: vec2<u32>) -> vec2<u32> { return vec2<u32>(select(countTrailingZeros(a.x), 32u + countTrailingZeros(a.y), a.x == 0u), 0u); }"),
jl_i64_ctpop = Helper([], "fn jl_i64_ctpop(a: vec2<u32>) -> vec2<u32> { return vec2<u32>(countOneBits(a.x) + countOneBits(a.y), 0u); }"),
)

# GLSL: the helpers without 64-bit integers
const GLSL_PRELUDE = (
jl_nonfinite = Helper([], "float jl_nonfinite(uint bits) { return uintBitsToFloat(bits); }"),
jl_fpclass = Helper([], """
uint jl_fpclass(float x) {
  uint b = floatBitsToUint(x);
  uint e = b & 0x7f800000u;
  uint m = b & 0x007fffffu;
  bool negative = (b >> 31u) == 1u;
  if (e == 0x7f800000u) {
    if (m == 0u) { return negative ? 4u : 512u; }
    return (m & 0x00400000u) != 0u ? 2u : 1u;
  }
  if (e == 0u) {
    if (m == 0u) { return negative ? 32u : 64u; }
    return negative ? 16u : 128u;
  }
  return negative ? 8u : 256u;
}"""),
jl_isnan = Helper([], "bool jl_isnan(float x) { return (floatBitsToUint(x) & 0x7fffffffu) > 0x7f800000u; }"),
jl_round = Helper([], """
float jl_round(float x) {
  float t = trunc(x);
  return abs(x - t) >= 0.5f ? t + sign(x) : t;
}"""),
jl_fshl = Helper([], """
uint jl_fshl(uint a, uint b, uint s) {
  uint n = s & 31u;
  if (n == 0u) { return a; }
  return (a << n) | (b >> (32u - n));
}"""),
jl_fshr = Helper([], """
uint jl_fshr(uint a, uint b, uint s) {
  uint n = s & 31u;
  if (n == 0u) { return b; }
  return (b >> n) | (a << (32u - n));
}"""),
jl_u32_to_f32 = Helper([], "float jl_u32_to_f32(uint x) { return float(x); }"),
jl_i32_to_f32 = Helper([], "float jl_i32_to_f32(uint x) { return float(int(x)); }"),
)

