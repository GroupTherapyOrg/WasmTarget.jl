using WasmTarget, Reactant, Lux, Random

model = Chain(Dense(2 => 16, tanh), Dense(16 => 1))
parameters, state = Lux.setup(Xoshiro(0), model)
predict(x, p) = first(model(x, p, state))

x = randn(Float32, 2, 8)    # the module takes inputs of this size and type
made = WasmTarget.compile_reactant(predict, x, parameters; bake = (2,))
write("model.wasm", made.wasm_bytes)
write("model.mjs", made.js_glue)
