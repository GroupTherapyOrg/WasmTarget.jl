<div align="center">

# WasmTarget.jl

### Julia-to-WebAssembly (WasmGC) Compiler

Compile statically typed, trim-verified Julia functions directly to standalone WebAssembly (WasmGC) for browsers and Node.js. Pure Julia, no LLVM backend, and no custom GC runtime.

[![CI](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/ci.yml)
[![Aqua QA](https://juliatesting.github.io/Aqua.jl/dev/assets/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)
[![Fuzzy Tests](https://raw.githubusercontent.com/Seelengrab/Supposition.jl/main/badge.svg)](https://github.com/Seelengrab/Supposition.jl)
[![Docs](https://img.shields.io/badge/docs-stable-blue.svg)](https://grouptherapyorg.github.io/WasmTarget.jl/)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE.md)

</div>

## Installation

`Binaryen_jll` is installed automatically for `wasm-opt` optimization.

```julia
using Pkg
Pkg.add("WasmTarget")
```

To run compiled modules outside the browser, use **Node.js 26+** (required for WasmGC and `try_table` exception handling with reference results).

## Quick Start

```julia
using WasmTarget

add(a, b) = a + b

wasm_bytes = WasmTarget.compile(add, (Int32, Int32))
write("add.wasm", wasm_bytes)
```

Load and call the compiled `.wasm` module in JavaScript (Node.js 26+ or any modern WasmGC browser):

```javascript
import fs from "node:fs";

const bytes = fs.readFileSync("add.wasm");
const { instance } = await WebAssembly.instantiate(bytes);
console.log(instance.exports.add(5, 3)); // 8
```

### API, Configuration, and Multi-Function Exports

```julia
cfg = WasmTarget.Config(
    optimize = true,
    opt_level = :Os,
    exception_mode = :values,
    ir_cache = true,
    host_modules = String[],
)
wasm_bytes = WasmTarget.compile(
    [WasmTarget.Entry(add, (Int32, Int32))],
    config = cfg,
)
```

- **Entry and `@ccallable` exports:** Pass one or more `WasmTarget.Entry(f, argtypes)` descriptors, or use the shorthand `WasmTarget.compile(f, argtypes)`. Any reachable method marked with `Base.@ccallable` is also exported under its declared symbol name, matching `juliac`.
- **Caching and exception modes:** `ir_cache = true` caches validated world-pinned IR across repeated compiles. `exception_mode` chooses between full Julia exception payloads (`:values`), payload-free control traps (`:control`), or stripped exception handling (`:none`).
- **General-safe overlays:** Packages can register Wasm-only replacements with `WasmTarget.@wasm_overlay` into `WasmTarget.EXT_METHOD_TABLE` without touching `Base` or changing native CPU execution.
- **Zero-import numeric modules:** Pure numeric functions compile to standalone `.wasm` modules with zero imports (`WebAssembly.instantiate(bytes)`). Modules that use strings or host services import standard `wasm:js-string` builtins and explicit `host_modules`.
- **Zero-copy linear memory staging:** Public `WasmTarget.linear_mem_*` primitives (`linear_mem_ensure!`, `linear_mem_byte_length`, `linear_mem_store_*!` / `linear_mem_load_*` for `f32`/`f64`/`i32`/`i64`/`u16`/`u8`, `linear_mem_fill_u8!`, and `linear_mem_copy_f32!` / `linear_mem_copy_i32!` / `linear_mem_copy_u8!`) lazily define and export one `"memory"` only when referenced (zero memory section overhead otherwise), allowing hosts to construct zero-copy TypedArray views directly over `instance.exports.memory.buffer`.

## Writing Wasm-Compatible (Trimmable) Julia

WasmTarget.jl relies on Julia's type inference and built-in trim verifier (`Core.Compiler.TrimVerifier`), so functions generally work best when types can be inferred statically without falling back to runtime dynamic dispatch. When a call cannot be resolved statically, `WasmTarget.compile` raises a `WasmTarget.RejectionError` with the verifier message and call stack.

Most regular Julia code does not need heavy type annotations, because `WasmTarget.compile` specializes on the entry argument types you pass in. In practice, making code trimmable usually comes down to avoiding a few dynamic patterns, such as abstract struct fields, non-`const` globals, or `Any`-typed containers. Here is one small example showing common patterns to avoid alongside a trimmable version with minimal type annotations:

<table>
<tr>
<th>Dynamic patterns (may be rejected)</th>
<th>Trimmable style (minimal annotations)</th>
</tr>
<tr>
<td>

```julia
# Abstract field types
struct Body
    mass::Real
    vel::Vector
end

# Non-constant global
scale = 2.0

function energy(bodies::Vector{Any})
    total = 0.0
    for b in bodies
        v2 = sum(x -> x^2, b.vel)
        total += 0.5 * b.mass * v2 * scale
    end
    return total
end
```

</td>
<td>

```julia
# Parameterized struct fields
struct Body{T}
    mass::T
    vel::Vector{T}
end

# Constant global (or pass as arg)
const SCALE = 2.0

function energy(bodies)
    total = 0.0
    for b in bodies
        v2 = 0.0
        for x in b.vel
            v2 += x * x
        end
        total += 0.5 * b.mass * v2 * SCALE
    end
    return total
end
```

</td>
</tr>
<tr>
<td>

```julia
# Mixed container widens to Any
function pick(flag)
    xs = Any[1, 2.5]
    return flag ? xs[1] : xs[2]
end
```

</td>
<td>

```julia
# Uniform element type inferred
function pick(flag)
    xs = [1.0, 2.5]
    return flag ? xs[1] : xs[2]
end
```

</td>
</tr>
</table>

Entry types are supplied at the compile call site, for example `WasmTarget.compile(energy, (Vector{Body{Float64}},))` or `WasmTarget.compile(pick, (Bool,))`.

### Helpful Authoring Tools

Before compiling a larger function, standard Julia static-analysis tools help pinpoint type instability and dynamic dispatch early:

- [JET.jl](https://github.com/aviatesk/JET.jl) (`@report_call`)
- [AllocCheck.jl](https://github.com/JuliaLang/AllocCheck.jl) (`@check_allocs`)
- [DispatchDoctor.jl](https://github.com/MilesCranmer/DispatchDoctor.jl) (`@stable`)

## How It Works

1. **Julia's own frontend and inference:** WasmTarget.jl lets Julia handle parsing, macros, type inference, inlining, and trim verification, applying method overlays only where Base calls into uncompilable C or SIMD runtime internals.
2. **Structured control flow:** Julia's flat basic-block IR is structured into WebAssembly `block`, `loop`, and `try_table` constructs using a port of LLVM's WebAssembly CFG stackifier over Julia's own CFG and dominator tree.
3. **WasmGC lowering and validation:** Structs, tuples, arrays, UTF-8 strings, closures, small unions, dispatch tables, and `try`/`catch`/`finally` exceptions lower directly to WasmGC types and instructions. The builder validates operand and control stacks as every instruction is emitted, and `Binaryen_jll` runs `wasm-opt` when `optimize = true`.

## Tested Ecosystem Workloads

WasmTarget.jl differentially checks selected pure-Julia workloads bit-for-bit against native Julia. See the [Ecosystem Support Matrix](https://grouptherapyorg.github.io/WasmTarget.jl/support/) for exact verified kernels alongside what remains unverified or outside static compilation:

- **SciML (tested subset):** `OrdinaryDiffEq` (`Tsit5`, `Vern7`, stiff `Rodas5P` on concrete ODEs), host-lowered `ModelingToolkit` ODEs (symbolic `@mtkbuild` / `structural_simplify` runs on native Julia), `LinearSolve` (`LU`, `QR`, `GMRES`), `NonlinearSolve` (`SimpleNewtonRaphson`, `NewtonRaphson`, `TrustRegion`), `ForwardDiff` (explicit `Chunk`), and `StaticArrays`. Callbacks, SDE/DDE/DAE/BVP solvers, and sparse Jacobians are not yet verified.
- **Images and signal processing (tested subset):** `ImageFiltering` (`imfilter`), `ImageTransformations` (`imresize`), `ImageBinarization` (`otsu_threshold`), `ImageMorphology`, `canny`, `assess_ssim`, `ColorTypes`/`FixedPointNumbers`, and pure-Julia `FFTL.jl` (`fft`, `rfft`, `dct`). Disk codecs (`FileIO`/PNG/JPEG) and GPU arrays are outside scope.
- **Standard libraries (tested subsets):** pure-Julia dense real `LinearAlgebra`, `SparseMatrixCSC` multiply, `Statistics`, `Random.Xoshiro`, `Printf.@sprintf`, `Dates`, `TOML.parse`, folded `Logging`, and `Unicode.graphemes`. `SuiteSparse` C solves, `Unicode.normalize`, `Tasks`/`Threads`, and file/network I/O are outside static WasmGC.
- **GroupTherapyOrg browser stack:**
  - **[Therapy.jl](https://github.com/GroupTherapyOrg/Therapy.jl):** Julia web framework compiling interactive `@island` components to WebAssembly.
  - **[WasmMakie.jl](https://github.com/GroupTherapyOrg/WasmMakie.jl):** Makie-compatible 2D and 3D plotting compiled to WebAssembly for browser canvases.
  - **[Snapshot.jl](https://github.com/GroupTherapyOrg/Snapshot.jl):** Self-contained client-side Wasm exports of reactive Julia notebooks.

## Running Tests

```bash
# Core unit test suite
julia --project=. -e 'using Pkg; Pkg.test()'

# Native-vs-Wasm differential corpus (requires Node.js 26+)
julia --project=. test/smoke.jl

# Aqua.jl package QA and Supposition.jl differential fuzzing
julia --project=test/fuzz test/fuzz/run.jl smoke
```

## License

Apache License 2.0. See [LICENSE.md](LICENSE.md).
