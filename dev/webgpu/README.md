# Julia functions as WebGPU shaders, a first try

`wgsl.jl` writes the WGSL of a Julia function of `Float32`s from Julia's own typed, optimized code. IRStructurizer.jl makes nested loops and
branches of its jumps, and the rest is one line of WGSL for each statement. There is no LLVM.

* `try.jl` writes five shaders, with native Julia's answers to compare with. It needs IRStructurizer.jl.
* `run.mjs` runs them on the GPU in Chromium and compares. Set `PLAYWRIGHT_FROM` to a folder that has Playwright, with a slash at its end.

It knows `Float32`, `Int32`, `UInt32`, `Bool` and the `Int64` of loop counters, and refuses anything else by name. Answers can differ from native
Julia's in the last digit, where the GPU's compiler fuses a product and a sum.

`prelude.jl` is from [WebGPU.jl](https://github.com/JuliaAPlavin/WebGPU.jl) (`src/compiler/prelude.jl`), under the license in `LICENSE-WebGPU.jl`.
