# parity(sdk/lib/_internal/wasm/js_common/js_helper.dart): dart:_js_helper's helpers at the pin, the
# runtime's JS interop, each port a Julia method of the module Runtime (src/julia/parity.jl RUNTIME_FILES).

"""
Whether two host references are the same JS value (dart's `bool areEqualInJS(WasmExternRef? l,
WasmExternRef? r) => JS<bool>("(l, r) => l === r", l, r)`): JS's strict equality, the inline JS a
foreign call to the interop module hands its host (src/julia/runtime/rtutils.jl JS_INTEROP_LIBRARY),
its result the JS boolean as an i32. jl_egal compares a field holding a host reference by it (no eqref
holds an externref), as dart's JSValue == compares two JS values (src/intrinsics.jl, its egal arm,
through the runtime's jl_egal_host_references). dart's `WasmExternRef?` crosses as the
nullable externref (nir_foreign_param_type), Julia's `nothing` the null.
"""
@parity "sdk/lib/_internal/wasm/js_common/js_helper.dart:151 areEqualInJS" are_equal_in_js(l::WasmExternRef, r::WasmExternRef)::Bool =
    ccall(("(l, r) => l === r", "dart2wasm"), Bool, (WasmExternRef, WasmExternRef), l, r)

"""
A stack trace JavaScript made (dart's `class JavaScriptStack extends JSExternWrapper implements
StackTrace`): the JS value of an Error's `stack`, a host reference, and whether it is the current
trace (`_fromCurrent`), a subtype of dart:core's StackTrace (the abstract type
src/julia/runtime/rtutils.jl declares), the JS runtime's implementation of it, as the standalone
runtime's is _EmbedderStackTrace. dart's JSExternWrapper (js_helper.dart:865), the base class holding
the wrapped reference (`final WasmExternRef? _externRef`), has no Julia counterpart of its own: a Julia
type has one supertype, StackTrace's here, so the wrapper's one field is held first, as the wrapper's
field comes first in dart's layout. dart's `late final String _stringified` and `toString`, which render
the trace through a JS call into a JSStringImpl, are not ported, as _EmbedderStackTrace's toString is not.
"""
@parity "sdk/lib/_internal/wasm/js_common/js_helper.dart:830 JavaScriptStack" struct JavaScriptStack <: StackTrace
    _extern_ref::Union{Nothing,WasmExternRef}
    _from_current::Bool
    # the struct's one inner constructor: each field set, as dart's two constructors' initializer lists set
    # them (js_helper.dart:833 `_fromCurrent = false, super(ref)`, :857 `_fromCurrent = true, super(...)`);
    # dart's constructors are its outer functions over it (JavaScriptStack_current)
    JavaScriptStack(extern_ref::Union{Nothing,WasmExternRef}, from_current::Bool) = new(extern_ref, from_current)
end

"""
The current JS stack trace (dart's `@pragma("wasm:never-inline") JavaScriptStack.current() :
_fromCurrent = true, super(JS<WasmExternRef?>("() => new Error().stack"))`): a new Error's `stack`,
read by the inline JS `() => new Error().stack`, a foreign call to the interop module (src/julia/runtime/rtutils.jl
JS_INTEROP_LIBRARY), held as the current trace. Never inlined, as dart's pragma says (Julia's @noinline).
"""
@parity "sdk/lib/_internal/wasm/js_common/js_helper.dart:857 JavaScriptStack.current" @noinline JavaScriptStack_current()::JavaScriptStack =
    JavaScriptStack(ccall(("() => new Error().stack", "dart2wasm"), WasmExternRef, ()), true)
