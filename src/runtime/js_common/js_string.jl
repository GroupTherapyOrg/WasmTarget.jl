# parity(sdk/lib/_internal/wasm/js_common/js_string.dart): dart's JS string library at the pin, the part
# that makes a JS string from wasm code units, ported as Julia methods of the module Runtime
# (src/julia/parity.jl RUNTIME_FILES). dart's JSStringImpl wraps the host's string reference; Julia's
# String holds its own UTF-8 bytes (src/julia/classes.jl), so a JS string here is the host reference
# itself, a WasmExternRef, made from a String's code units when the program hands one to its host.

"""
The JS string of the UTF-16 code units `array[start:end)`: the JS string builtin
`wasm:js-string.fromCharCodeArray` (dart's `@pragma("wasm:import", "wasm:js-string.fromCharCodeArray")
external WasmExternRef jsStringFromCharCodeArray(WasmArray<WasmI16>? array, WasmI32 start, WasmI32
end)`), a foreign call to the host library `wasm:js-string`, which the code generator imports
(src/julia/runtime/rtutils.jl nir_foreign_import), the nullable array declared Any to it (Julia's
ccall has no C type for the isbits Union{Nothing,WasmArray{WasmI16}}), so it crosses as the wasm
array, nullable as dart's parameter is.
"""
@parity "sdk/lib/_internal/wasm/js_common/js_string.dart:858 jsStringFromCharCodeArray" @noinline js_string_from_char_code_array(array::Union{Nothing,WasmArray{WasmI16}}, start::Int32, end_::Int32)::WasmExternRef =
    ccall((:fromCharCodeArray, "wasm:js-string"), WasmExternRef, (Any, Int32, Int32), array, start, end_)

"""
Initial capacity of the reusable UTF-16 code-unit scratch buffer (`JSStringImpl._codeUnitsCacheSize`).
"""
@parity "sdk/lib/_internal/wasm/js_common/js_string.dart:148 JSStringImpl._codeUnitsCacheSize" const JSStringImpl__code_units_cache_size = 512

"""
Reusable UTF-16 code-unit scratch buffer (dart's `static final _codeUnitsCache = WasmArray<WasmI16>(_codeUnitsCacheSize)`):
a final binding holding a mutable `Ref{Union{Nothing,WasmArray{WasmI16}}}` initialized to `nothing`
(same pattern as `Object__hash_code_rnd` in `object_patch.jl`), allocated lazily on first call at
`JSStringImpl__code_units_cache_size` (512) and grown geometrically when a longer string crosses
the Wasm→JS boundary, avoiding per-call `WasmArray{WasmI16}` heap allocations.
"""
@parity "sdk/lib/_internal/wasm/js_common/js_string.dart:150 JSStringImpl._codeUnitsCache" const JSStringImpl__code_units_cache = Ref{Union{Nothing,WasmArray{WasmI16}}}(nothing)

"""
The JS string of the code units `source[start:end)` (dart's `JSStringImpl.fromCharCodeArray`), its
offsets wrapped to the i32 the builtin takes, as dart's `toWasmI32`. dart wraps the reference in a
JSStringImpl (`fromRefUnchecked`); Julia has no such class, so the reference is the JS string.
"""
@parity "sdk/lib/_internal/wasm/js_common/js_string.dart:171 JSStringImpl.fromCharCodeArray" JSStringImpl_from_char_code_array(source::WasmArray{WasmI16}, start::Int, end_::Int)::WasmExternRef =
    js_string_from_char_code_array(source, start % Int32, end_ % Int32)

"""
The JS string of the code units `source[start:end)` of a String (dart's `JSStringImpl.fromAsciiBytes`):
dart widens each byte of an ASCII string into a `WasmArray<WasmI16>` (reusing `_codeUnitsCache`) and
makes the string of it. Julia's String is UTF-8, so a fast ASCII loop widens leading bytes `< 0x80`
directly into the cached `WasmArray{WasmI16}` with one branch per byte, and any byte `>= 0x80`
continues with Julia's own UTF-8 to UTF-16 conversion, Base's `transcode(UInt16, ::AbstractVector{UInt8})`
(strings/cstring.jl:181) as written: a multi-byte character its one or two UTF-16 code units, a byte
of invalid UTF-8 the code unit of its own value, as Base's. A character never takes more code units
than bytes, so a buffer of at least `n = end_ - start` elements always holds the output.

Reshaped: `source` is the String itself, whose bytes are read through dart:_wasm's
`WasmArray<WasmI8>.readUnsigned` on its data (wasm_string_codeunit), a String's data array being no
value Julia code holds; `start` counts from 0 as dart's does. `_codeUnitsCache` is lazily allocated
and grown in `JSStringImpl__code_units_cache` so strings of any size reuse one scratch buffer.
"""
@parity "sdk/lib/_internal/wasm/js_common/js_string.dart:151 JSStringImpl.fromAsciiBytes" function JSStringImpl_from_ascii_bytes(source::String, start::Int, end_::Int)::WasmExternRef
    local n = end_ - start
    local cached = JSStringImpl__code_units_cache[]
    local array::WasmArray{WasmI16}
    if cached !== nothing && wasm_array_length(cached) >= n
        array = cached
    else
        local cap::Int
        if cached === nothing
            cap = n > JSStringImpl__code_units_cache_size ? n : JSStringImpl__code_units_cache_size
        else
            local cur = wasm_array_length(cached)
            local doubled = cur < (Int(typemax(Int32)) >> 1) ? (cur << 1) : n
            cap = n > doubled ? n : doubled
        end
        array = wasm_array_new(WasmArray{WasmI16}, cap)
        JSStringImpl__code_units_cache[] = array
    end
    n > 0 || return JSStringImpl_from_char_code_array(array, 0, 0)
    # Fast ASCII path: widen bytes < 0x80 directly into `array[0:k)` with one branch per byte.
    local k = 0
    local a::UInt8 = 0x00
    while k < n
        a = wasm_string_codeunit(source, start + k)
        a < 0x80 || break
        wasm_array_write!(array, k, UInt16(a))
        k += 1
    end
    k == n && return JSStringImpl_from_char_code_array(array, 0, n)
    # Base's `src[i]` is the byte at offset `start + i - 1`, `dst`'s push! a write at `length`.
    local length = k
    local i = k + 1
    while true
        if a < 0x80
            (wasm_array_write!(array, length, UInt16(a)); length += 1)
        elseif i < n && -64 <= a % Int8 <= -12 # multi-byte character
            local b = wasm_string_codeunit(source, start + (i += 1) - 1)
            if -64 <= (b % Int8) || a == 0xf4 && 0x8f < b
                # invalid UTF-8 (non-continuation or too-high code point)
                (wasm_array_write!(array, length, UInt16(a)); length += 1)
                a = b; continue
            elseif a < 0xe0 # 2-byte UTF-8
                (wasm_array_write!(array, length, xor(0x3080, UInt16(a) << 6, b)); length += 1)
            elseif i < n # 3/4-byte character
                local c = wasm_string_codeunit(source, start + (i += 1) - 1)
                if -64 <= (c % Int8) # invalid UTF-8 (non-continuation)
                    (wasm_array_write!(array, length, UInt16(a)); length += 1); (wasm_array_write!(array, length, UInt16(b)); length += 1)
                    a = c; continue
                elseif a < 0xf0 # 3-byte UTF-8
                    (wasm_array_write!(array, length, xor(0x2080, UInt16(a) << 12, UInt16(b) << 6, c)); length += 1)
                elseif i < n
                    local d = wasm_string_codeunit(source, start + (i += 1) - 1)
                    if -64 <= (d % Int8) # invalid UTF-8 (non-continuation)
                        (wasm_array_write!(array, length, UInt16(a)); length += 1); (wasm_array_write!(array, length, UInt16(b)); length += 1); (wasm_array_write!(array, length, UInt16(c)); length += 1)
                        a = d; continue
                    elseif a == 0xf0 && b < 0x90 # overlong encoding
                        (wasm_array_write!(array, length, xor(0x2080, UInt16(b) << 12, UInt16(c) << 6, d)); length += 1)
                    else # 4-byte UTF-8
                        (wasm_array_write!(array, length, 0xe5b8 + (UInt16(a) << 8) + (UInt16(b) << 2) + (c >> 4)); length += 1)
                        (wasm_array_write!(array, length, xor(0xdc80, UInt16(c & 0xf) << 6, d)); length += 1)
                    end
                else # too short
                    (wasm_array_write!(array, length, UInt16(a)); length += 1); (wasm_array_write!(array, length, UInt16(b)); length += 1); (wasm_array_write!(array, length, UInt16(c)); length += 1)
                    break
                end
            else # too short
                (wasm_array_write!(array, length, UInt16(a)); length += 1); (wasm_array_write!(array, length, UInt16(b)); length += 1)
                break
            end
        else # invalid UTF-8 (continuation byte or too-high code point)
            (wasm_array_write!(array, length, UInt16(a)); length += 1)
        end
        i < n || break
        a = wasm_string_codeunit(source, start + (i += 1) - 1)
    end
    return JSStringImpl_from_char_code_array(array, 0, length)
end
