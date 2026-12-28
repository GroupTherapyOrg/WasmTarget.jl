using WasmTarget
using WasmTarget: WasmExternRef, to_js_string

@noinline set_title(text) = ccall((:set_title, "page"), Cvoid, (WasmExternRef,), to_js_string(text))

greet(n::Int64) = set_title("Hello, visitor number $n")

write("greet.wasm", WasmTarget.compile(greet, (Int64,); host_modules = ["page"]))
