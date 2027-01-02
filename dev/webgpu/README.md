# Kernels on WebGPU

KernelAbstractions.jl kernels on WebGPU, without LLVM. Work in progress, not part of the package yet.

- `device.jl`: what a kernel can use on the GPU (arrays, shared and private memory, atomics, `Float32` math)
- `compile.jl`: Julia's compiler over those methods, nested by IRStructurizer.jl
- `writer.jl`: that code written as WGSL, WebGPU's language
- `prelude.jl`: 64-bit whole numbers in WGSL, from WebGPU.jl (MIT, `LICENSE-WebGPU.jl`)
- `kernels.jl`, `fake.jl`, `run.jl`: kernels, a backend that only records its launches, and the program that writes them to `out/` with the CPU's answers
- `gpu.mjs`: runs them in Chromium and compares every element

Run `julia --project=<an environment with KernelAbstractions 0.10, IRStructurizer 0.8, Atomix and Adapt> run.jl`, then `node gpu.mjs` (with Playwright; `PLAYWRIGHT_FROM` is the folder it is installed in).

Arrays:

- `array.jl`: `WebGPUArray`, a GPUArrays.jl array type, and the KernelAbstractions backend, so broadcasting, sums, sorting and matrix products run on the GPU
- `live.jl`, `live.mjs`: a browser's WebGPU for a native Julia, for tests
- `arrays.jl`: 26 array operations against the same on the CPU (needs GPUArrays 13; run it with `PLAYWRIGHT_FROM` set)

Compiled programs:

- `host.jl`, `webgpu.mjs`: what a program compiled by WasmTarget asks of the browser's GPU. The shaders are made when the program is compiled and are constants in it
- `wt.jl`, `page.mjs`: compile KernelAbstractions programs and run them in headless Chromium (`page.mjs` needs `julia_host.mjs` and `julia_task.mjs` beside it: `WasmTarget.write_host_files`)
- `gpuarrays_suite.jl`: GPUArrays.jl's own test suite on `WebGPUArray`
- `fixed.jl`: AcceleratedKernels.jl's reduction with the size of a block fixed, since a compiled program has only the shaders made with it
- `demo.jl`, `demo.html`, `draw.jl`, `shot.mjs`: a reaction and diffusion, 16 steps a frame, drawn from the GPU's memory: `julia wt.jl demo`, then `node shot.mjs`
