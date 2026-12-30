# Running a compiled artifact under Node and comparing it with native Reactant (XLA CPU) on the same
# program: `check(f, args...)`. Arrays cross as raw little-endian bytes, so NaN, infinities, signed zeros
# and 64-bit integers arrive as they left.

using Test, WasmTarget, Reactant, LinearAlgebra, Random, Statistics

const NODE = get(ENV, "NODE", "node")
# the backends that differ in their Float32 kernels
const BOTH = (:wasm_gc, :wasm_simd)

# The leaves of an argument list, in the order the artifact's input layout names them.
leaves(x::AbstractArray) = Any[Array(x)]
leaves(x::Array{<:Reactant.AbstractConcreteNumber}) = Any[map(Reactant.to_number, x)]
leaves(x::Reactant.AbstractConcreteArray) = Any[Array(x)]
leaves(x::Reactant.AbstractConcreteNumber) = Any[fill(Reactant.to_number(x))]
leaves(x::AbstractFloat) = Any[fill(x)]
leaves(x::Union{Tuple,NamedTuple}) = reduce(vcat, map(leaves, values(x)); init = Any[])
leaves(x::Number) = Any[fill(x)]
leaves(::Nothing) = Any[]

to_native(x::AbstractArray) = Reactant.to_rarray(Array(x))
to_native(x::AbstractFloat) = Reactant.to_rarray(x; track_numbers = AbstractFloat)
to_native(x::Union{Tuple,NamedTuple}) = map(to_native, x)
to_native(x) = x

"The outputs of `f(args...)` run by Reactant itself."
native(f, args...) = leaves(Reactant.@jit f(map(to_native, args)...))

raw(x::AbstractArray{Bool}) = UInt8.(vec(x))
raw(x::AbstractArray) = collect(reinterpret(UInt8, vec(x)))
raw(x::AbstractArray{<:Any,0}) = raw([x[]])

# the glue's function, and what it needs before it
_entry(art) = art.backend === :webgpu ? "instantiateReactantWebGPU" : "instantiateReactantWasm"

"""
The outputs of a compiled artifact on `inputs` (one list of arrays per run), each run in the one
instance. A `:webgpu` artifact runs on the device of the `webgpu` package under `ENV["WEBGPU_NODE"]`.
"""
function run_artifact(art, runs::Vector)
    return mktempdir() do dir
        write(joinpath(dir, "model.wasm"), art.wasm_bytes)
        write(joinpath(dir, "runtime.mjs"), art.js_glue)
        for (r, inputs) in enumerate(runs), (i, x) in enumerate(inputs)
            write(joinpath(dir, "in_$(r)_$i.bin"), raw(x))
        end
        gpu = art.backend === :webgpu
        write(joinpath(dir, "run.mjs"), """
        import fs from "node:fs";
        import * as rt from "./runtime.mjs";
        $(gpu ? """
        import { createRequire } from "node:module";
        const { create, globals } = await import(createRequire("$(ENV["WEBGPU_NODE"])/x.js").resolve("webgpu"));
        Object.assign(globalThis, globals);
        Object.defineProperty(globalThis, "navigator", { value: { gpu: create([]) } });
        """ : "")
        const at = (n) => new URL(n, import.meta.url);
        const m = await rt.$(_entry(art))(fs.readFileSync(at("./model.wasm")));
        for (let r = 1; r <= $(length(runs)); r++) {
          const ins = rt.INPUT_LAYOUT.map((l, i) => {
            const b = fs.readFileSync(at(`./in_\${r}_\${i + 1}.bin`));
            return new l.typedArray(b.buffer.slice(b.byteOffset, b.byteOffset + b.length));
          });
          const res = await m.run(...ins);
          const outs = rt.OUTPUT_LAYOUT.length === 1 ? [res] : res;
          outs.forEach((o, i) => fs.writeFileSync(at(`./out_\${r}_\${i + 1}.bin`), new Uint8Array(o.buffer, o.byteOffset, o.byteLength)));
        }
        process.exit(0);
        """)
        err = IOBuffer()
        p = run(pipeline(ignorestatus(`$NODE $(joinpath(dir, "run.mjs"))`); stderr = err))
        success(p) || error("the artifact failed under Node:\n" * String(take!(err)))
        function output(r, i, l)
            bytes = read(joinpath(dir, "out_$(r)_$i.bin"))
            vals = l.eltype === Bool ? Bool[b != 0 for b in bytes] : collect(reinterpret(l.eltype, bytes))
            return reshape(vals, Tuple(l.julia_shape))
        end
        return [Any[output(r, i, l) for (i, l) in enumerate(art.output_layout)] for r in 1:length(runs)]
    end
end

same(a::Number, b::Number, rtol, atol) = isequal(a, b) || a == b || (isnan(a) && isnan(b))
function same(a::T, b::T, rtol, atol) where {T<:AbstractFloat}
    (isequal(a, b) || a == b || (isnan(a) && isnan(b))) && return true
    (isfinite(a) && isfinite(b)) || return isequal(a, b)
    return abs(a - b) <= max(atol, rtol * max(abs(a), abs(b)))
end
same(a::Complex, b::Complex, rtol, atol) = same(real(a), real(b), 0, atol + rtol * abs(b)) && same(imag(a), imag(b), 0, atol + rtol * abs(b))

"Whether two lists of outputs hold the same types, shapes and numbers; prints each output's first difference."
function agree(got::Vector, ref::Vector; rtol, atol, label = "")
    length(got) == length(ref) || (println("  $label: $(length(got)) outputs, expected $(length(ref))"); return false)
    ok = true
    for (k, (g, r)) in enumerate(zip(got, ref))
        if eltype(g) !== eltype(r) || size(g) != size(r)
            println("  $label output $k: $(eltype(g))$(size(g)), expected $(eltype(r))$(size(r))")
            ok = false
            continue
        end
        # an element may be off by `atol` or by `rtol` of the larger of itself and the array's scale
        scale = eltype(r) <: Union{AbstractFloat,Complex} ? maximum(x -> isfinite(x) ? Float64(abs(x)) : 0.0, r; init = 0.0) : 0.0
        for i in eachindex(g, r)
            same(g[i], r[i], rtol, atol + rtol * scale) && continue
            println("  $label output $k at $i: $(g[i]), expected $(r[i])")
            ok = false
            break
        end
    end
    return ok
end

_default_rtol(ref) = maximum(r -> real(eltype(r)) <: AbstractFloat ? 16 * Float64(eps(real(eltype(r)))) : 0.0, ref; init = 0.0)

"""
`f(args...)` compiled for each backend agrees with Reactant's own CPU run. `more` holds other argument
lists of the same shapes, run in the same instance. `expect` is a function whose value is the answer in
place of Reactant's, for a case where XLA's CPU compiler departs from the StableHLO specification.
`changed` is the number of arguments `f` changes in place, which come after its result.
"""
function check(f, args...; backends = (:wasm_simd,), more = (), rtol = nothing, atol = 0.0, label = "", expect = nothing, changed = 0)
    lists = (args, more...)
    refs = [expect === nothing ? native(f, a...) : leaves(expect(a...)) for a in lists]
    tol = rtol === nothing ? maximum(_default_rtol, refs) : rtol
    for b in backends
        art = WasmTarget.compile_reactant(f, args...; backend = b)
        outs = run_artifact(art, [reduce(vcat, map(leaves, a); init = Any[]) for a in lists])
        for (o, r) in zip(outs, refs)
            @test agree(o[1:(end - changed)], r; rtol = tol, atol = atol, label = "$label :$b")
        end
    end
end

"""
A function that runs the `main` of a StableHLO module, for operations no Julia function lowers to. A Julia
array of size (2, 3) is its `tensor<3x2>`, the elements in the same order in memory.
"""
hlo(text::String) = function (args...)
    r = Reactant.Ops.hlo_call(text, map(_reversed, args)...)
    return length(r) == 1 ? _reversed(r[1]) : map(_reversed, r)
end
_reversed(x) = ndims(x) < 2 ? x : permutedims(x, ntuple(k -> ndims(x) + 1 - k, ndims(x)))

"`f(args...)` is refused at compile time, in a message holding each of `words`."
function refused(f, args...; backend = :wasm_simd, words = ())
    e = try
        WasmTarget.compile_reactant(f, args...; backend = backend)
        nothing
    catch err
        err
    end
    e === nothing && (println("  compiled, but a refusal was expected"); return false)
    msg = sprint(showerror, e)
    for w in words
        occursin(w, msg) || (println("  \"$w\" is not in: ", first(msg, 600)); return false)
    end
    return true
end
