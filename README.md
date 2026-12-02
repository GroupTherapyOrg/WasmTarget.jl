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

Requires **Julia 1.12 or 1.13** (`Binaryen_jll` is installed automatically for `wasm-opt` optimization).

```julia
using Pkg
Pkg.add("WasmTarget")
```

To run compiled modules outside the browser, use **Node.js 26+** (required for WasmGC and `try_table` exception handling with reference results).

## Quick Start

```julia
using WasmTarget

function add(a::Int32, b::Int32)::Int32
    return a + b
end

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

### API and Multi-Function Exports

```julia
WasmTarget.compile(
    f,
    argtypes::Tuple;
    optimize::Bool = true,
    world::UInt = Base.get_world_counter(),
)::Vector{UInt8}
```

- **Entry and `@ccallable` exports:** `f` is exported under its method name (`add`). Any reachable method marked with `Base.@ccallable` (or `Base.@ccallable "custom_name" g(...)`) is also exported under its declared symbol name, matching `juliac`. Duplicate export names raise an error at compile time.
- **Optimization:** `optimize = true` (the default) runs `wasm-opt` via `Binaryen_jll`. Pass `optimize = false` to emit unoptimized WasmGC bytes directly from the builder.
- **Zero-import numeric modules:** Pure numeric functions compile to standalone `.wasm` modules with zero imports (`WebAssembly.instantiate(bytes)`). Modules that use strings or host services import standard `wasm:js-string` builtins and standalone embedder hooks.

## Writing Wasm-Compatible (Trimmable) Julia

WasmTarget.jl compiles the exact static subset accepted by Julia's built-in trim verifier (`Core.Compiler.TrimVerifier`). Every call target and field layout must resolve to concrete types during type inference, with no runtime dynamic dispatch.

If a function falls outside this subset, `WasmTarget.compile` rejects it loudly with a `WasmTarget.RejectionError` showing Julia's verifier message and inline call stack rather than silently miscompiling.

Here is how normal dynamic Julia compares side by side with the concrete, trimmable Julia that compiles cleanly to WasmGC:

<table>
<tr>
<th>Normal Julia (rejected: dynamic dispatch / abstract types)</th>
<th>Trimmable Julia (compiles cleanly to WasmGC)</th>
</tr>
<tr>
<td>

```julia
# Abstract field type forces runtime dispatch
struct Body
    mass::Real
    vel::Vector
end

# Non-constant global has unknown type Any
scale = 2.0

function kinetic_energy(bodies::Vector{Any})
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
# Parameterized struct with concrete fields
struct Body{T<:AbstractFloat}
    mass::T
    vel::Vector{T}
end

# Typed constant (or pass as a function argument)
const SCALE::Float64 = 2.0

function kinetic_energy(bodies::Vector{Body{Float64}})::Float64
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
# Mixed container widens elements to Any
function sum_items(flag::Bool)
    xs = Any[1, 2.5]
    return flag ? xs[1] : xs[2]
end
```

</td>
<td>

```julia
# Uniform element type or small concrete Union
function sum_items(flag::Bool)::Float64
    xs = Float64[1.0, 2.5]
    return flag ? xs[1] : xs[2]
end
```

</td>
</tr>
</table>

### Helpful Authoring Tools

Before compiling a larger function, standard Julia static-analysis tools help pinpoint type instability and dynamic dispatch early:

- [JET.jl](https://github.com/aviatesk/JET.jl) (`@report_call`)
- [AllocCheck.jl](https://github.com/JuliaLang/AllocCheck.jl) (`@check_allocs`)
- [DispatchDoctor.jl](https://github.com/MilesCranmer/DispatchDoctor.jl) (`@stable`)

## How It Works

1. **Julia's own frontend and inference:** WasmTarget.jl lets Julia handle parsing, macros, type inference, inlining, and trim verification, applying method overlays only where Base calls into uncompilable C or SIMD runtime internals.
2. **Structured control flow:** Julia's flat basic-block IR is structured into WebAssembly `block`, `loop`, and `try_table` constructs using a port of LLVM's WebAssembly CFG stackifier over Julia's own CFG and dominator tree.
3. **WasmGC lowering and validation:** Structs, tuples, arrays, UTF-8 strings, closures, small unions, dispatch tables, and `try`/`catch`/`finally` exceptions lower directly to WasmGC types and instructions. The builder validates operand and control stacks as every instruction is emitted, and `Binaryen_jll` runs `wasm-opt` when `optimize = true`.

## Ecosystem

WasmTarget.jl is the compiler backend powering the GroupTherapyOrg WebAssembly ecosystem:

- **[Therapy.jl](https://github.com/GroupTherapyOrg/Therapy.jl):** Julia web framework compiling interactive `@island` components to WebAssembly.
- **[WasmMakie.jl](https://github.com/GroupTherapyOrg/WasmMakie.jl):** Makie-compatible plotting compiled to WebAssembly for browser canvases.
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
