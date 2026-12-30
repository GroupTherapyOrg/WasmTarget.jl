# The dart2wasm oracle and WasmTarget's scope

What counts as done is `dev/CHARTER.md`; the open work is `dev/MARCH.md`; the measured state
is the output of `julia --project=. test/parity_ratchet.jl`. This file holds the two facts
those rely on and do not restate: which dart2wasm is the oracle, and where WasmTarget's
supported surface ends.

## The oracle pin

dart-lang/sdk **`898a1e4bbfbc472dc0a9505dc7d2e4c21d6f856e`** — the compiler in
`pkg/dart2wasm/lib/`, the builder in `pkg/wasm_builder/lib/src/`
(<https://github.com/dart-lang/sdk/tree/898a1e4bbfbc472dc0a9505dc7d2e4c21d6f856e/pkg/dart2wasm>).
Every `@parity "<file>.dart:<line> <Symbol>"` anchor in `src/` cites a line at this commit, and
`AGENTS.md` pins the same hash (L128 compares the two). Moving the pin re-audits every anchor.

dart2wasm is a structural oracle, not a feature checklist: Julia and Dart have different
semantics, so a dart-shaped implementation is accepted only when native Julia agrees on
behavior, and anything Julia does not force stays out.

## The second oracle: LLVM's WebAssembly stackifier

dart2wasm has no counterpart for structuring control flow, since Kernel is already structured;
Julia's IR is a flat CFG of basic blocks. Where dart provides no port, the port comes from Julia's
compiler and a production compiler of another language (dev/LEDGER.md D42), never an invented
algorithm: llvm/llvm-project **`7a941dfb2877a0b8cf30323fefa85ad019e0b0f5`** (llvmorg-23.1.4),
the WebAssembly backend behind Rust, C, C++ and C#'s NativeAOT-LLVM:
`llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp`,
`WebAssemblyCFGSort.cpp` and `WebAssemblyCFGStackify.cpp`, with the loop and dominator headers they
cite (<https://github.com/llvm/llvm-project/tree/7a941dfb2877a0b8cf30323fefa85ad019e0b0f5/llvm/lib/Target/WebAssembly>).
`dev/fetch_llvm.sh` makes the sparse checkout at `~/.cache/wasmtarget/llvm-project`. The inputs are
Julia's own (D3): Core.Compiler's CFG and dominator tree stand where LLVM reads its
MachineFunction's blocks and MachineDominatorTree. The formal statement the model checks against is
Norman Ramsey, "Beyond Relooper: recursive translation of unstructured control flow to structured
control flow", ICFP 2022 (GHC's wasm backend, `GHC.Wasm.ControlFlow.FromCmm`).


## The third pin: Julia's own C and C++ sources

What Julia forces and dart lacks (src/julia: its representations, throwers and runtime helpers) is
ported too, never built bespoke (dev/LEDGER.md D45): from Julia's own sources at the commit of the
julia WasmTarget runs, JuliaLang/julia **`6d172b025e4befc4d274d9fbc9339917a8a86b65`** (v1.12.7),
the units `JULIA_FILES` names (`src/julia.h`, `genericmemory.c`, `builtins.c`, `cgutils.cpp`,
`codegen.cpp`, `rtutils.c`, `jl_uv.c`, `ccall.cpp`, and Base's and Julia's compiler's own Julia,
`base/genericmemory.jl`, `base/array.jl`, `Compiler/src/typeinfer.jl`, `methodtable.jl`,
`abstractinterpretation.jl`). `dev/fetch_julia.sh` makes the sparse checkout at
`~/.cache/wasmtarget/julia`; an anchor `julia/src/<unit>.<c|cpp|h>:<line> <X>` or
`julia/<base|Compiler/src>/<unit>.jl:<line> <X>` resolves there under L213's rule.

### A pin derived from Julia's: utf8proc

Base's Unicode functions (`Base.Unicode.category_code`, `isletter`, `isspace`, `uppercase`, ...) ccall
utf8proc, Julia's own C dependency: libjulia links it, and the julia pin names its exact commit in
`deps/utf8proc.version` (`UTF8PROC_SHA1`, the line Julia's build reads, deps/utf8proc.mk). So it is
no new oracle but a pin derived from the julia pin (dev/LEDGER.md D42, D45), never typed by hand:
`dev/fetch_julia.sh` reads that line from the julia checkout and checks out JuliaStrings/utf8proc at
it, at `~/.cache/wasmtarget/utf8proc`, and the resolver (src/julia/parity.jl `_c_pin_checkout`)
reads the same line. At the julia pin it reads JuliaStrings/utf8proc
**`a1b99daa2a3393884220264c927a48ba1251a9c6`** (`UTF8PROC_BRANCH=v2.10.0`; derived by
`git -C ~/.cache/wasmtarget/julia show 6d172b025e4befc4d274d9fbc9339917a8a86b65:deps/utf8proc.version`;
L213 compares this record with the line). A port of it is a `@quarantine` overlay in src/patch whose
pin is `precedent(utf8proc: <file>.<c|h>:<line> <X>)` (or the anchor `utf8proc/<file>.<c|h>:<line> <X>`),
resolving at that checkout as a Julia C anchor does; a table it reads is copied verbatim from the
pinned file, never regenerated.
## The optimizer: wasm-opt, dart's opt phase

dart2wasm's opt phase (`compile.dart:711`, its flags `:159` and `:185` verbatim) runs Binaryen's
wasm-opt over each module, and the user-facing `dart compile wasm` runs it by default
(`pkg/dartdev/lib/src/commands/compile.dart:874-875`); `WasmTarget.compile` does the same
(`optimize = false` leaves it out). wasm-opt comes from **Binaryen_jll `0.130.0`** (wasm-opt
version 130), pinned in `Project.toml`. dart's own binaryen at the pin is rev
**`9926156a583cec3d22d521232b31c70fa9a87dc1`** (`DEPS`, `binaryen_rev`), newer than 130: the gap is
one flag, `--emit-module-names` (the module's name kept in the name section), which wasm-opt 130
lacks and the opt phase leaves out. wasm-opt's output is not built by WasmTarget's builder, so the
differential runner checks the optimized module against native Julia beside the unoptimized one.

## Scope

A reachable construct outside the supported surface rejects loudly and located
(`reject!`, src/julia/reject.jl); an exclusion never permits a stub that returns a value.

- **One frozen, closed-world module (single or multi-entry).** `eval`, world-age mutation
  and runtime method definition are not part of it yet (`dev/MARCH.md`), nor is deferred loading. Build-time cyclic constant graphs are lowered via formal-first Tarjan-SCC lazy
  initializers (`dev/formal/CyclicConstant.tla`), and trim overlays layer over `WasmInterpreter`
  without mutating `Base`.
- **Calls that run time resolves.** A call inference splits over its matching methods compiles as
  the `isa` tests Julia emitted. One it leaves open is resolved by the program's type flow
  (src/julia/type_flow.jl, dart's `pkg/vm` type flow): each type that can reach it is a case, tested
  in turn, and a call no method takes raises Julia's MethodError. Where the type flow cannot say
  what reaches a call, the program is rejected at that call. A field access on a receiver Julia left
  abstract dispatches through dart's table of field selectors (src/dispatch_table.jl;
  dev/formal/FieldSelectorTable.tla).
- **Tasks and atomics, on one thread.** Tasks, channels, timers and locks run in the order of a
  Julia started with one thread, over the host's stack switching (JSPI); atomic operations are plain
  ones. Browsers cannot share WasmGC objects between threads, so there are no threads beyond
  the first. dart's async functions (`async`, `async*`, `sync*`, with `Future` and `Stream`) are a form of
  dart's own, which Julia has no counterpart of.
- **Native and host capabilities.** Arbitrary `ccall`, `dlopen`, `Ptr`-based libraries,
  BLAS/LAPACK/SuiteSparse binaries, the filesystem, sockets, host entropy and time do not
  become browser-safe because their Julia call sites are visible. Each needs an explicit host
  import, a pure-Julia overlay, a C library compiled to wasm and linked into the module
  (src/lib: PCRE2, GMP, MPFR), or a separately built linear-memory sidecar module
  (its ownership protocol modeled spec-first in `dev/formal/` before landing). Existing
  host JLL artifacts cannot be loaded by a browser.
- **Evidence.** The differential corpus proves the signatures and compositions it tests, not
  all of Julia; package support is established by end-to-end differential cases through
  ordinary package APIs.
