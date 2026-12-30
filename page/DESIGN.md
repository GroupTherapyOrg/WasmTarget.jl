# Julia's compiler, compiled

Goal: Julia's own parser, lowering, inference and optimizer, compiled to WasmGC by WasmTarget, so that a page compiles new Julia code
at a speed close to a terminal's. Today they run in the page interpreted (README.md). Every program of `test/programs.txt` answers as native
Julia that way, but compiling a new function takes 0.1 to 0.8 s. A faster interpreter gained 10 to 15%, so the way there is not a still
faster one.

## What is Julia's, and what is ours

| Part | Whose |
|---|---|
| Parser, macros, lowering, inference, optimizer, REPL | Julia's own source, compiled by WasmTarget, with as few overlays as it can be done with |
| Types, subtyping, method tables, modules (C in Julia) | ports of `julia/src/*.c`, tested against native Julia |
| Optimized code to machine code (LLVM in Julia) | a small WebAssembly generator, then the browser's engine; Binaryen for code that runs often, if its size and gain in the page are worth it |

The interpreter stays for code that runs once, as Julia's own does (`julia/src/interpreter.c`), and for what the generator does not take.

## One world of objects for two compilers

The compiled part is a closed world: WasmTarget numbers its types and knows every method. A page then adds types and methods. The precedent is
dart2wasm's dynamic modules (`pkg/dart2wasm/lib/dynamic_modules.dart`, Dart 3.8 to 3.10), which load a module into a program already compiled.
The Dart version WasmTarget is pinned to has them no more, so the port cites 3.10.0.

| Question | Dart's answer | Here |
|---|---|---|
| The type of an object | a class id in its header | the same header |
| Ids of new types | the main module's ids are fixed; a later module's are relative and get a range past the last (`registerModuleClassRange`) | one id for each concrete type, given when the page first makes an object of it |
| Layout | both declare the same struct types, which WebAssembly holds equal by structure | the same, by the layout tables WasmTarget writes with the compiled part |
| A call the main module makes on a new type | a table of functions that later modules fill (`getUpdateableFuncRef`) | the method lookup of the page (`gf.c`), reached when the class id is past the main module's last |
| A call of the main module's functions | exported ones, by a table index | each compiled method instance, by a table index in the image |

Two things are Julia's alone:

1. **Types are values.** The compiler handles a page's new types as `DataType` objects, data like any other, and seldom an object of them. So the
   compiled compiler needs no new struct types to compile code about new types. This is what makes the first step small.
2. **World ages.** Julia runs its compiler in the world it was built in (`jl_typeinf_world`), so a program that redefines a method of Base
   does not change it. A closed compiled world is that by construction. (Today a redefined `string` drops the compiler's own code
   too, and compiling in the page becomes unusable.)

## Steps

Each has a number that says whether to go on.

1. **What stands in the way.** Compile `Base.Compiler`'s entry (`typeinf_ext_toplevel`) with WasmTarget as it is, and count the refusals by cause.
2. **Inference of one function.** The compiled compiler infers and optimizes `f(x) = x + 1` against the image's methods. The runtime calls it makes
   (`julia/src/gf.c`, `subtype.c`) go to the ports, over the same `DataType` objects as the compiled code. Compare the optimized code with native
   Julia's, statement by statement. Measure the time and the size.
3. **All programs**, with the compiled compiler in place of the interpreted one, and the size of the download, raw and compressed.
4. **Shared layouts**: the page's generator reads and writes compiled objects directly, by the table above.
5. **Lowering and the parser** the same way.
6. **Binaryen in the page**: measured with and without, kept as an optional download if it clearly helps.
7. **The REPL**: Julia's own, over a terminal in the page.

## Open questions

- Whether WasmTarget itself, which is Julia code, can be compiled the same way and take the place of the small generator for code that runs often.
- What the compiler keeps in global state that a closed world would have to give back to the page (`CodeInstance` caches, bindings).
- Which refusals of step 1 come from the compiler's own use of `Any`, and whether the type flow resolves them.
