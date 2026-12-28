using WasmTarget

add(a, b) = a + b

write("add.wasm", WasmTarget.compile(add, (Float64, Int32)))
