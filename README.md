<div align="center">

# WasmTarget.jl

### Strict Julia-to-WebAssembly (WasmGC) Compiler

Compile trim-verified Julia functions to standalone WebAssembly (WasmGC) for browsers and Node.js. Pure Julia, no LLVM backend, and no custom GC runtime.

[![CI](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/ci.yml)
[![Formal](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/formal.yml/badge.svg)](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/formal.yml)
[![Docs](https://img.shields.io/badge/docs-stable-blue.svg)](https://grouptherapyorg.github.io/WasmTarget.jl/)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE.md)

</div>

## Overview

WasmTarget.jl compiles Julia's strict static subset (the exact subset accepted by Julia's own `Core.Compiler.TrimVerifier`) directly from Julia's optimized typed IR into **WebAssembly GC (WasmGC)** bytecode.

Instead of inventing a bespoke compiler architecture, WasmTarget.jl is a faithful, source-anchored port of three production systems (pinned in [`dev/PARITY_MASTER.md`](dev/PARITY_MASTER.md)):

1. **[dart2wasm & wasm_builder](https://dart.dev/web/wasm)** (`dart-lang/sdk`): compiler structure, type/closure/dispatch/exception lowering, validating WasmGC instruction builder, and serializer.
2. **[LLVM's WebAssembly stackifier](https://llvm.org/)** (`llvm/llvm-project`): `WebAssemblyFixIrreducibleControlFlow`, `WebAssemblyCFGSort`, and `WebAssemblyCFGStackify`, ported directly over `Core.Compiler`'s CFG and dominator tree to structure Julia's flat basic-block IR.
3. **[Julia's compiler & C runtime](https://github.com/JuliaLang/julia)** (plus its pinned `utf8proc` dependency): behavioral ground truth, type inference and trim verification, runtime helpers, and method overlays (`src/patch/` via `lib/WasmInterpreter`).

## Quick Start

```julia
using WasmTarget

function add(a::Int32, b::Int32)::Int32
    return a + b
end

wasm_bytes = WasmTarget.compile(add, (Int32, Int32))
write("add.wasm", wasm_bytes)
```

Run the compiled module in Node.js (26+) or any WasmGC-capable browser:

```javascript
import fs from "node:fs";

const bytes = fs.readFileSync("add.wasm");
const { instance } = await WebAssembly.instantiate(bytes);
console.log(instance.exports.add(5, 3)); // 8
```

### API and Multi-Function Exports

```julia
WasmTarget.compile(f, argtypes::Tuple; optimize::Bool = true, world::UInt = Base.get_world_counter())::Vector{UInt8}
```

- **Entry and `@ccallable` exports:** `f` is exported under its method name (`add`). Any reachable method marked with `Base.@ccallable` (or `Base.@ccallable "custom_name" g(...)`) is also exported under its declared symbol name, matching `juliac`. Duplicate export names are rejected with `ProgramError`.
- **Optimization:** `optimize = true` (default) runs `wasm-opt` via `Binaryen_jll`. Pass `optimize = false` to emit unoptimized WasmGC bytes directly from the builder.
- **Explicit world age:** `world` sets the single method world age read across inference, trim verification, and lowering.
- **Standalone imports:** Pure numeric kernels instantiate with zero imports (`WebAssembly.instantiate(bytes)`). Modules that use strings or host services import the standardized `wasm:js-string` builtins and standalone embedder hooks (see [`test/runner.jl`](test/runner.jl)).

## How It Works

```text
Julia source
  -> Core.Compiler.typeinf_ext_toplevel + TrimVerifier (one world age, WasmInterpreter overlays)
       -> ClosedWorld -> NirWorld (NIR + LLVM CFGStackify)
            -> dart2wasm CodeGenerator + validating WasmBuilder
                 -> Serializer (+ optional wasm-opt) -> ModuleBytes (.wasm)
```

1. **Single inference and strict-subset gate (`ClosedWorld`):** Every program is inferred once at `world` through `lib/WasmInterpreter` (which applies `src/patch/` method overlays where Julia's Base body reaches uncompilable C or SIMD internals) and checked by Julia's `TrimVerifier`. Anything outside the strict subset, such as dynamic dispatch or abstract containers, fails loudly with `WasmTarget.RejectionError` (`OutsideSubset`), reporting Julia's verifier message and an innermost-first inline call stack.
2. **NIR and LLVM stackification (`NirWorld`):** Verified `CodeInfo` bodies lower into typed NIR (`NirStmt`, `NirValue`, `NirBinding`) and run through the ported LLVM WebAssembly CFG stackifier over Julia's own CFG and dominator tree.
3. **Codegen and validating emission (`WasmBuilder`):** Structs, tuples, arrays, UTF-8 strings, closures, dispatch tables, `try`/`catch`/`finally` (`try_table`), and ported Julia runtime functions lower to WasmGC. The builder tracks Wasm's operand and control stacks and throws at the emitting line on any invalid instruction.

## Architecture and Guarantees

WasmTarget.jl follows [`dev/CHARTER.md`](dev/CHARTER.md) (`C0` through `C11`). Core invariants are enforced at macro-expansion time and when `using WasmTarget` loads (see the `construction_check` calls at the end of [`src/WasmTarget.jl`](src/WasmTarget.jl)):

- **Ported, never invented (`C2`):** Every file outside `src/julia/` loads strictly through `include_dart` from the pinned file map, and every definition carries `@parity "<file>:<line> <Symbol>"` verified live against the pinned `dart-lang/sdk` and `llvm-project` checkouts. Every definition in `src/julia/` carries `@quarantine pin"<citation>"` resolving a real pinned source and Julia API (`dev/quarantine_unpinned.txt` is empty).
- **One source of truth (`C1`):** Single verifying constructors and load-time checks enforce one inference path (`ClosedWorld` / `one_inference`), one class-ID and supertype numbering (`ClassIdNumbering`), one binding reader (`NirBinding`), one runtime-ports table (`RUNTIME_PORTS`), one source-location reader (`nir_statement_frames`), and dart2wasm's two type translators (`check_translators`).
- **Strict typing and exhaustive sums (`C4`, `C5`):** Every `Union` in `src/` is declared `@closed` and dispatched with `@exhaustive` (checked at macro expansion and load by concrete type identity). Open abstract hierarchies are refused, method parameters, struct fields, and marked return types are checked at load, and untyped `Any` fields in `src/julia/` are permitted only in named `HETEROGENEOUS_SEAMS`.
- **Correct or loud, and located (`C6`):** Rejections form the `@closed` sum `Rejection` (`OutsideSubset`, `ProgramError`, `InvalidModule`, `Internal`, and related kinds) and carry source frames read through `nir_statement_frames`. No silent fallback or fabricated value is emitted.
- **Valid by construction (`C7`):** `Instructions` come exclusively from the validating `InstructionsBuilder` (`SPEC_VALIDATION`), and `ModuleBytes` come exclusively from the serializer or `wasm-opt`.
- **Formal methods (`C8`):** Core algorithms (stackification, operand stack, definite initialization, closure/dispatch/subtyping, constant layout, and others) carry TLA+ models under [`dev/formal/`](dev/formal/README.md), each paired with `Broken` negative configurations that TLC must reject, and linked bidirectionally to `src/` at load time (`check_formal_anchors`, `check_formal_implements`).

## Verification and Testing

WasmTarget.jl is checked across four independent layers:

| Layer | Command | What it verifies |
| :--- | :--- | :--- |
| **Charter ratchet** | `julia --project=. test/parity_ratchet.jl` | Every construction lock, planted negative test, provenance and charter invariant (`C0` to `C11`), and port completeness |
| **Differential corpus** | `julia --project=. test/smoke.jl` | Full corpus (including ported `dart2wasm` tests) compiled unoptimized and `wasm-opt`-optimized and checked bit-exact against native Julia in Node.js, with outcomes tracked in [`test/ladder.tsv`](test/ladder.tsv) |
| **Unit test suite** | `julia --project=. -e 'using Pkg; Pkg.test()'` | Component and regression tests under `test/src/` (pass `WT_VALIDATE=1` to cross-check emitted modules with `wasm-tools validate`) |
| **TLA+ model checking** | `bash dev/formal/run_tlc.sh` | Runs TLC over all positive and `Broken` model-checking configs under `dev/formal/` |
| **Full matrix** | `bash dev/lanes.sh` | Runs all verification lanes together (ratchet, formal, Julia 1.12 and 1.13 smokes, byte probes, and sharded `Pkg.test()`) |

If a function is rejected with `OutsideSubset`, standard Julia static-analysis tools such as [JET.jl](https://github.com/aviatesk/JET.jl), [AllocCheck.jl](https://github.com/JuliaLang/AllocCheck.jl), or [DispatchDoctor.jl](https://github.com/MilesCranmer/DispatchDoctor.jl) are helpful for finding dynamic dispatch and type instability before compiling.

## Ecosystem and Roadmap

WasmTarget.jl is the compiler foundation for the GroupTherapyOrg WebAssembly ecosystem:

- **[Therapy.jl](https://github.com/GroupTherapyOrg/Therapy.jl):** Julia web framework compiling interactive `@island` components to WebAssembly.
- **[WasmMakie.jl](https://github.com/GroupTherapyOrg/WasmMakie.jl):** Makie-compatible plotting compiled to WebAssembly for browser canvases.
- **[Snapshot.jl](https://github.com/GroupTherapyOrg/Snapshot.jl):** Self-contained client-side Wasm exports of reactive Julia notebooks.

Upcoming work is tracked in [`dev/MARCH.md`](dev/MARCH.md), in order:

1. Native-vs-Wasm differential fuzzing and JS-host interop testing (`1.V`).
2. Full drift re-audits across the finished port (`1.W`) and Lean formalization assessment (`1.X`).
3. Julia 1.14 support (`1.J`), Julia-specific extensions including `juliac` and Wasm JLL integration (`1.Y`), downstream host-contract adoption (`1.P`), and compile-time optimization (`1.Z`).

## Requirements

- **Julia 1.12 or 1.13** (`julia = "~1.12, ~1.13"`; typed IR is minor-version-specific, and `Binaryen_jll` is installed automatically).
- **Node.js 26+** for executing compiled modules (requires V8 WasmGC and `try_table` exception handling with reference results; older Node majors trap on `try_table`).
- **Optional (for full verification lanes):** `wasm-tools` (`WT_VALIDATE=1` cross-check), Java (for TLC model checking via `dev/formal/run_tlc.sh`), and an FMA-capable CPU for bit-exact differential math checks.

## Installation

```julia
using Pkg
Pkg.add("WasmTarget")
```

## License

Apache License 2.0. See [LICENSE.md](LICENSE.md).
