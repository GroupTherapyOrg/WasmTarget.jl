# Notes for the next rounds of GPU work

What real kernels ran into, and what became of it. Each line is something to support, to refuse with a clear message, or to say in the docs.

## Supported after a program needed it

| What a kernel used | What was done |
|---|---|
| Base's `@atomic a[i] += x`, where KernelAbstractions' examples use Atomix's | both work on GPU arrays |
| `x^5` of a Float32, which Base computes with Float64 | written out as products |
| `first:step:last` in a kernel, which Base checks with Int128 | its own methods, right but for ranges that end near `typemax(Int)` |
| A linear index into a reshaped view, which Base divides by an inverse in Int128 | divides |
| A barrier inside `if` or `while`, which WGSL allows only where it can prove that all of a group come by | one member answers for the group (`workgroupUniformLoad`) |
| Structs with `Bool`, `Int8` or `Int16` in them | read and written by bytes, with atomics, so neighbours do not lose a write |
| A kernel that takes any number of arguments | its tuple is taken apart |
| A type as an argument, such as `Float32` | known when the shader is made, takes no bytes |
| `Symmetric`, `LowerTriangular`, which hold a `Char` | a `Char` is a UInt32 |

| `x < 0.5`, `Float32(0.5 * x)`: a Float64 constant beside a Float32, common in code written for CUDA | a comparison, or one operation rounded to Float32 at once, gives the same answer in Float32 and is done there. Longer Float64 arithmetic is refused |
| An Int32 compared with a Float32, which Base does in Float64 | compared exactly, as Base does for 64 bits |
| A tuple such as `(Float32, Int64)` in an array, which Julia lays out with a gap | the GPU's side keeps the gap too. It read the wrong word before, so `findmin` was wrong |

## To say in the docs

- Division and `sqrt` of a Float32 can differ from the processor in the last digit, as WGSL allows.
- Numbers below about 1.2e-38 become 0. `norm` of a vector with values near 1e38 is 0 for that reason: its scale is such a number.

## Refused when the program is compiled, with a message

- Float64 and Float16, and what to write instead
- a call for which there is no method: it was an error while the kernel ran, which nobody sees until an array is read
- a value whose type is known only as the kernel runs, `try`, Int128, text
- arrays that can hold `nothing` or `missing`

## To do

- [x] The line of the kernel in each refusal, and the calls that lead to it
- [ ] `reduce` with a function of one's own is refused, for it may need its elements in order. CUDA.jl accepts it
- [ ] `unique` keeps NaNs whose bits differ
- [ ] Longer Float64 arithmetic as Float32, as an opt-in, for packages written for CUDA
- [ ] `@atomic` on `@localmem` arrays
- [ ] Atomics on Int64, and on numbers of 1 and 2 bytes
- [ ] An error in a kernel says only that there was one. Keep which kernel, and which kind of error.
- [ ] `sort`, `cumsum`, `findall`, reductions along a dimension and matrix products in a compiled program: AcceleratedKernels.jl picks sizes while running (`fixed.jl` fixes them for `sum`)
- [ ] `cumsum` of a tuple type needs 32,784 bytes of a group's memory, and the most a browser here gives is 32,768: pick a smaller block
- [ ] `Base.mightalias` of two strided views of different arrays says yes
- [ ] Float64 by two Float32, as an opt-in number type
- [ ] Warn when a loop reads the GPU back every turn: each read waits for it
- [ ] Warn of scalar indexing, as GPUArrays.jl does at a prompt
- [ ] Device limits: say which one a kernel passes, and how much it asked for
- [ ] A kernel's first run waits for its pipeline. Make them ahead, while the page loads
- [ ] KernelAbstractions' `CPU()` in a compiled program
- [ ] The module of the first demo is 776 KB: find what is in it
- [ ] Safari and Firefox

## From packages

- WaterLily.jl 1.13.0 runs compiled ahead of time, in Chromium, with a circle that can be dragged. On an Apple M4 a step takes 3.6, 4.6 and 10.6 ms for 25,000, 98,000 and 393,000 cells (in Firefox 9.8, 11.6 and 21.8). The same simulation compiled for the processor, one thread, takes 4.5, 18.0 and 72.4 ms (in Firefox 6.9, 27.6 and 112.5) (`lily_cpu.jl`, `lily_both.mjs`). From a desktop session its speeds were within 1.1e-6 of the processor's after 80 steps. What it took:
  - `hasmethod` of types known when compiled, and functions with a docstring inside a function: in WasmTarget now
  - a simulation whose type is known: `demos/waterlily.jl` uses the constructors that take the arrays. The same numbers as the usual one, bit for bit
  - `restrictML` with the number of dimensions in the type. [ ] WaterLily could take this: `ntuple(f, Val(n))` where it has `ntuple(f, n)`
  - `WaterLily.workgroup(::WebGPUBackend) = ()`
- [x] A kernel's error word comes with every read, where it was a second read: WaterLily's step went from 10.1 to 6.8 ms
- [x] WaterLily waited for 9 reads a step, its solver's sums. `demos/waterlily.jl` has its own `solver!` that leaves sums on the GPU (`reduced` in `fixed.jl`) and reads 3 times, with the same numbers to the last bit. In Chromium 7.8 to 4.4 ms a step, in Firefox 17 to 9 ms
- [x] Firefox answers a read after 100 ms unless something is submitted meanwhile. Ask at once and then every millisecond: 1.1 ms a read. (from 23 to 17 ms a step) A tight loop of messages instead of timers makes it 200 ms
- [ ] Reading less should not need a solver of our own: a sum that stays on the GPU until it is asked for, for any package
- [x] In Firefox 13 of the 14 ms of a WaterLily step were waiting, for 286 dispatches handed over in three parts. Handing them over took 0.2 ms. With `itmx = 1` (one cycle had always been enough), `maxlevels = 3` and the length of a step read once for each picture, a step is 174 dispatches and a picture waits once: 3.0 ms in Firefox, 2.6 in Chromium, for 98,000 cells. On the processor these settings gave the same wake, with what is left unsolved at 0.0012 (WaterLily's own limit is 0.002)
- The newest timings, GPU and one thread of the processor, in ms a step: Chromium 1.2 and 4.4, 2.6 and 18, 9.1 and 73; Firefox 1.6 and 7.6, 3.0 and 28, 8.8 and 113. Those above are from before
- [ ] A dispatch costs about 15 microseconds however small it is. Several small loops in one dispatch?
- [ ] Time every demo in Firefox too, not only in Chromium
- [ ] Warn when a program keeps an object of unknown type in a global, and name the global: every error after that one only follows from it
- [ ] Firefox answers `onSubmittedWorkDone` late, about every 100 ms. Time with timestamp queries, and never wait for it in a loop

- [x] `@inbounds` did nothing: the writer wrote `true` for every `Expr(:boundscheck)`, where Julia's optimizer had already put `false`. Without the checks a step of WaterLily takes 0.8, 1.2 and 4.5 ms in Chromium and 1.0, 1.5 and 4.6 in Firefox (from 1.2, 2.6, 7.9 and 1.4, 2.7, 7.8), with the same sum and the same picture. A training step of `demos/learn.jl` went from 4 ms to under 1
- [x] A generated function runs in the world it was defined in, so a kernel's `const` defined later was "not a constant" there. The writer reads each global as it is in the kernel's own world (`globals_at!`)
- [ ] A kernel refused in a compiled program says only "unresolved invoke". It should give the writer's own sentence, as the prompt does
- [ ] Two shaders of one formula can round differently, since the browser's shader compiler may reorder floats. A chaotic simulation then parts after some seconds, as it does between two processors
- `demos/learn.jl`: a neural network, its gradient and Adam with arrays, 99 runs a picture at 4 steps

## Oceananigans.jl
- [x] Its shallow water runs on the GPU, natively driven and compiled into a page (`wtocean.jl`, 3.6 MB). After 200 steps of 384 × 256 cells with one jet the sum of uh² is 677265.125 in the browser and 677265.06 on a native CPU
- A step of 384 x 256 cells takes 0.45 ms in Chromium and Firefox, 12.6 ms natively on one core of an Apple M4 and 3.5 ms on four
- It needs the branch of its pull request 5799 (KernelAbstractions 0.10), and an extension as short as its one for Metal (`ocean_ext.jl`)
- [x] The writer took no value of an `@enum` (`Advection.Bias`). A primitive type that is no number is held as its bits now
- The model writes `1/2 * g * h^2`, a Float64, which no GPU without Float64 runs. `ocean_ext.jl` has it in Float32
- Its setup decides types as it runs, which a compiled program cannot. `rebuild.jl` runs the setup when the program is compiled, and writes the code that builds the same model: one grid size for each file
- [ ] Its other models solve for the pressure with an FFT, so they need one written as kernels
- Arrays thrown away while a program is compiled give their place back when they are collected, so `HEAP` has to be emptied after a collection

## The first outside review of the shader writer

Each claim became a kernel in `faults.jl`, run on the GPU and compared with plain Julia. 48 comparisons differed before the fixes, and none does now.

- [x] Powers of numbers below zero, `min` and `max` of 0 and -0, `hypot` of infinities, `sinpi` and `cospi` of whole numbers
- [x] Checked arithmetic of 8 and 16 bit integers, `typemin ÷ -1`, ranges and tuples out of bounds
- [x] A copy into part of a word kept nothing of the rest
- [x] A work-item that had failed wrote after a barrier
- [x] `fma` of Float32 is worked out with integers and rounds once, since WGSL may round twice (`device.jl`). The same as the processor's in 400 million cases natively, and in 200,000 on the GPU. `randn` needs it
- [x] `x / y` was 0 for `y` above 2^126: a GPU multiplies with 1/y, and WGSL promises nothing there. `norm` of very large numbers answered 0
- [x] Reductions whose operator minds the order (a product of matrices, `findmax` by a function) use AcceleratedKernels' ordered kernel. A program holds that kernel only where the operator's type says so
- [x] `memory_location` gave every array the same base, so GPUArrays took any two wrapped arrays for one memory and refused to reduce one into the other
- [x] `rand` of any type: the count of a work-item is in its own memory, where GPUArrays has a pointer
- `@atomic` of 8, 16 and 64 bit numbers, and `fma` of Float16, are refused with the reason
- [ ] A pass that asks for more workgroup memory than the GPU gives (AcceleratedKernels' scan of 32-byte structs) says so in the browser's words
- A square root or logarithm of a negative number is NaN, as with CUDA.jl, where Julia on a processor throws
- WGSL lets a shader compiler assume there is no NaN or infinity. Comparisons with them are as good as the browser's compiler
- GPUArrays' suite: 5267 tests pass and 113 fail (4849 and 433 before). What is left: whole numbers divided into Float64, arrays with `missing`, and the last digits of `norm` at the edges of Float32

## Found by people using it

- [x] Whole powers of Float32 by a number known at run time, and `x^2` under `@fastmath`, were wrong from `13d3a34c` to here: a check for large exponents was true of all of them. The moving circle of the WaterLily demo blew up. `faults.jl` has eight kinds of integers now
- [x] A launch of more than 65,535 groups in a dimension is split, as Vulkan's vkCmdDispatchBase does
- [x] The ocean blew up when it was stirred hard: the mouse now drags water toward its own speed, which has a limit
- Every demo is used roughly for 20 seconds in two browsers before it is released (`rough.mjs`), and the playground's example as a person would use it, with scrolling (`prompt_use.mjs`)

## FFTL.jl

Its transforms are KernelAbstractions kernels, and run as they are once it knows a group's most work-items and memory (`fftl.jl`).

- [x] `fft`, `ifft`, `rfft`, `irfft`, DCT-II and DCT-III, one to three dimensions, along a dimension, up to 2^20 numbers and with primes: 25 of 25 agree with the CPU to single precision (`fft.jl`)
- [ ] Ahead of time: it writes its kernels with `eval` when a plan is made

## The playground

Kernels typed in the page compile there and run on its GPU, in Chromium and Firefox, since the preview 0.1.0-dev.8.

- [x] `webgpu` as a library of the page, got as a program first calls it, as the C libraries are
- [x] the shader writer as a package of the page (`lib/WasmGPU`), so that a kernel typed there is compiled there
- [x] the draw call shows a picture under the prompt, and a loop of them is an animation
- [x] a ready-made "The GPU" example
- [x] A kernel reads a constant made at the prompt. A global that is not constant is refused, with the way to write it
- [x] The page's world counter never moved, so a changed constant or helper kept its old shader
- [x] Firefox forgets a canvas's settings each time its picture is taken (`transferToImageBitmap`): configure before every picture. That costs 0.01 ms
- `i / w` of two integers is a Float64, which WGSL does not have. Write `3.6f0 * i / w`. The refusal says so
- Times in Firefox on an Apple M4, with other work beside it: loading the packages 2.6 s, the first sum of a million numbers 13.5 s (its shaders and its code were made then), 100 more 1.2 s in all. In Chromium the first takes 4.4 s and 100 more 0.7 to 0.9 s
- [x] The package's file is made with a GPU that runs nothing (`build/null_gpu.mjs`), so the code of a first sum is in it: 4.3 s in Firefox and 2.2 s in Chromium. The file is 2.3 MB to download
- [ ] The first wait: keep the shaders of GPUArrays' own kernels in the package file
- [x] A kernel's shader is kept until something it calls changes, as GPUCompiler does
- [x] `animate(f, image)`: a picture that goes on under a free prompt. The page calls a function pointer for each frame. In Firefox it stopped for about a second every six: a worker whose queue is empty for a moment has all its memory collected five seconds later, which is 700 MB with Julia's. So the next frame is asked for before one is drawn, and nothing is read back from the GPU in a frame, since Firefox waits for a read in a loop that counts as idle (`MOZ_LOG=WorkerPrivate:4` shows both). One pause is left, after a line is done
- [ ] A lost GPU (a device reset) needs the page to be loaded again
- [ ] Safari
