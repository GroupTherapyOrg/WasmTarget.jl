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
   compiled compiler needs no new struct types to compile code about new types.
2. **World ages.** Julia runs its compiler in the world it was built in (`jl_typeinf_world`), so a program that redefines a method of Base
   does not change it. A closed compiled world is that by construction. (Today a redefined `string` drops the compiler's own code
   too, and compiling in the page becomes unusable.)

## What was measured

Time in the page for one small function with a comprehension, interpreted: parsing 25 ms, lowering 75 ms, inference and optimizing about 100 ms
the first time. So the parser and lowering are half of it, and they work on text and trees and seldom ask about types.

## Where the precedent does not fit

Found by an adversarial review of this plan, and to be settled before step 4:

- WasmTarget holds what it knows of a type (its name, supertype, field types, hash) in tables by class id, made when the program is compiled. A type
  made in the page has no row. The compiled compiler reads those fields of the page's types all the time.
- Two objects for one type would make `===` false. Either every type constant of the compiled part is the image's object, or the two are translated
  where one side calls the other.
- Dart's later modules only add classes to calls that look at one receiver. A method of Julia is chosen by all its arguments, and may be added for types the
  compiled part already has.

The first idea was that the compiled compiler works on the page's own type objects (`PData`, `PObj`), its queries (`<:`, method lookup, bindings) going to
the page's ports, and only its own data (IR, lattice elements, work lists) being WasmTarget's structs.

### Types made while the page runs

WasmTarget keeps a `DataType` as two values, its class id and its parameters. Its other fields (`name`, `super`, `types`, `hash`, `flags`) are read from
tables by class id, and `name` and `layout` from none. A type made in the page has no class id, so no row.

The proposal, after `jl_datatype_t` (`julia/src/julia.h:626`) and dart's modules above:

- A type value gets one more field, `made`: empty for a type of the compiled part, whose tables answer as today, and for a type made in the page a record
  of Julia's own fields.
- A class id past the main module's last is a type the page made. A read of a field looks at the id first.
- `jl_apply_type1`, `jl_apply_type2` and `jl_apply_tuple_type` make such types, and look in one cache first, so that a type is one object and `===`
  compares references. The types of the compiled part are put in that cache when the page starts.
- The ports in `src/types.jl` and `src/intersect.jl` work on `PData` today. Written over an interface of six reads (`name`, `super`, `parameters`, `types`,
  `hash`, `flags`), one text serves both.

Not tried yet. The first test is `Vector{T}` for a `T` the program picks as it runs, its fields and supertype read back and compared with native Julia's.

## Steps

Each has a number that says whether to go on.

1. **The parser**: JuliaSyntax compiled by WasmTarget, as `Meta.parse` already is for ordinary programs. Text in, the page's `Expr` or syntax tree
   out. Measure the time and the size.
2. **Lowering**: JuliaLowering the same way. Its questions about modules go to the page's ports, macros to the interpreter.
   *Done as a module of its own* (branch `feat/julia-1.14`, `dev/lowering`): the whole of `Base.JuliaLowering` compiles, and four programs (a function,
   a closure with a loop, a comprehension, keyword arguments with `try`, `catch` and `finally`) lower to the trees native Julia gives. 7.6 MB as
   compiled, 3.6 MB after `wasm-opt -O2`, 0.66 MB compressed; the first program takes 54 ms and later ones less than 1 ms. It needed 14 small
   overlays: names made unique by a counter, Julia's options, and the printing of compiled code in messages. Left: macros, names asked of modules.
3. **What stands in the way of the compiler**: compile `Base.Compiler`'s entry (`typeinf_ext_toplevel`) as it is, and count the refusals by cause.
   *Counted* for one function on Julia 1.14: 1,458 bodies, 305 calls resolved at run time, and about 75 C functions. They are of four kinds.
   - Bookkeeping: the caches of code, the engine's reservations, backedges, timing, coverage, the JIT (`jl_mi_cache_insert`, `jl_engine_reserve`,
     `jl_promote_ci_to_current`, `jl_add_codeinsts_to_jit` and others). An `AbstractInterpreter` of the page's own, with a table for its cache, has none
     of it. GPUCompiler.jl and Julia's own `Compiler` tests do this.
   - Questions about types: intersection, equality, `UnionAll`, instantiation, field types, free variables. The page has ports of most, over its
     own type objects.
   - Questions about methods: `jl_matching_methods`, `jl_specializations_get_linfo`, `jl_normalize_to_compilable_sig`. The page has the first.
   - Reading code: `jl_uncompress_ir`, `jl_uncompress_argnames`, `jl_ir_nslots`, `jl_ir_slotflag`, `jl_compress_codelocs`. To be written, or not needed
     where the page keeps its code as objects.
4. **Inference of one function** by the compiled compiler, its optimized code compared with native Julia's, statement by statement.
5. **All programs**, with the compiled compiler in place of the interpreted one, and the size of the download, raw and compressed.
6. **Shared layouts** for the code the page makes.
7. **Binaryen in the page**: measured with and without, kept as an optional download if it clearly helps.
8. **The REPL**: Julia's own, over a terminal in the page.

## Open questions

- Whether WasmTarget itself, which is Julia code, can be compiled the same way and take the place of the small generator for code that runs often.
- What the compiler keeps in global state that a closed world would have to give back to the page (`CodeInstance` caches, bindings).
- Which refusals of step 3 come from the compiler's own use of `Any`, and whether the type flow resolves them.
