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

## Refused when the program is compiled, with a message

- Float64 and Float16, and what to write instead
- a call for which there is no method: it was an error while the kernel ran, which nobody sees until an array is read
- a value whose type is known only as the kernel runs, `try`, Int128, text
- arrays that can hold `nothing` or `missing`

## To do

- [ ] Say the line of the kernel in each refusal. Now it names the call, not the place.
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
