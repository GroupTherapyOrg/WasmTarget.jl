# Compiles the runtime to WasmGC: `julia --project=<WasmTarget> --startup-file=no lib/WasmREPL/build/compile.jl <folder>`, AHEAD=<file> with the
# functions build/select.jl picked, QUICK=1 without wasm-opt
using WasmTarget
module Page
import WasmTarget
include("../src/kernel.jl")
haskey(ENV, "AHEAD") && include(abspath(ENV["AHEAD"]))
# what JavaScript calls: the image and the source text come in eight bytes at a time
const INPUT = Ref(UInt8[])
reserve(n::Int64)::Nothing = (INPUT[] = Vector{UInt8}(undef, n); nothing)
function put(at::Int64, x::Int64)::Nothing
    local b = INPUT[]
    for k in 0:7; at + k < length(b) && (b[at+k+1] = (x >> (8k)) % UInt8); end
    return nothing
end
boot()::Nothing = open_image!(INPUT[])
run_source()::Nothing = (print(evaluate(String(copy(INPUT[])))); nothing)
nest_most(n::Int64)::Nothing = (MOST_NESTED[] = n; nothing)
host_most(weight::Int64, n::Int64)::Nothing = (HOST_WEIGHT[] = weight % Int32; MOST_DEEP[] = n % Int32; nothing)
compile_after(n::Int64)::Nothing = (COMPILE_AT[] = n; WARM_AT[] = min(n, 300); nothing)
generate(on::Int64)::Nothing = (GENERATING[] = on != 0; nothing)
fast()::Nothing = (FAST[] = true; nothing)
fast_words(i::Int32) = WasmTarget.wasm_memory_data(words_at(i))
fast_bytes(i::Int32) = WasmTarget.wasm_memory_bytes(bytes_at(i))
keep_files()::Nothing = keep_files!()
"A file of an earlier visit: the length of its path in eight bytes, the path, what is in it."
function put_file()::Nothing
    local b = INPUT[]; local n = 0
    for k in 8:-1:1; n = n << 8 | Int(b[k]); end
    return restore_file!(String(b[9:8+n]), b[9+n:end])
end
run_prompt()::Nothing = (print(evaluate(String(copy(INPUT[])), true)); nothing)
end
const dir = ARGS[1]
const quick = length(ARGS) > 1 || haskey(ENV, "QUICK")
const NUMBERS = Dict(Page.I32 => Int32, Page.I64 => Int64, Page.F32 => Float32, Page.F64 => Float64)
const WHOLE = [Entry(getfield(Page, name), Tuple(params)) for (name, params, _) in Page.WHOLE_HELPERS if name !== :fast_overflows]
const HELPERS = [Entry(getfield(Page, name), Tuple(NUMBERS[p] for p in params)) for (name, params, _) in Page.HELPERS]
# A host may link modules, and so give one an object whose fields another filled: WasmTarget knows nothing of what those hold. A page has no other
# module that makes objects of the runtime's types: what comes in (`WHOLE`) is what went out, and every field was filled by code of this one.
Core.eval(WasmTarget, :(flow_given(entries::Vector{Any})::Base.IdSet{DataType} = Base.IdSet{DataType}()))
# An exported function keeps the exception stack and the scope for JavaScript, which has neither. What the written functions call (`whole_…`, `fast_…`)
# is called by Julia code, which keeps them where it catches, and some of it a hundred million times.
let file = joinpath(pkgdir(WasmTarget), "src", "functions.jl"), text = read(file, String), condition = "if export_name !== nothing && "
    local at = first(findfirst("function get_function(self::FunctionCollector, target::Reference)", text))
    local own = text[at:last(findnext("\nend\n", text, at))]
    count(condition, own) == 1 || error("WasmTarget's get_function has changed")
    Core.eval(WasmTarget.Dart2Wasm, Meta.parse(replace(own, condition => "if export_name !== nothing && (startswith(export_name, \"whole_\") || startswith(export_name, \"fast_\")) ||\n        export_name !== nothing && ")))
end
t = @elapsed bytes = WasmTarget.compile([Entry(Page.reserve, (Int64,)), Entry(Page.put, (Int64, Int64)), Entry(Page.boot, ()), Entry(Page.run_source, ()), Entry(Page.generate, (Int64,)), Entry(Page.nest_most, (Int64,)), Entry(Page.host_most, (Int64, Int64)), Entry(Page.run_prompt, ()), Entry(Page.compile_after, (Int64,)), Entry(Page.fast, ()), Entry(Page.called_back, (Int32,)), Entry(Page.keep_files, ()), Entry(Page.put_file, ()), Entry(Page.fast_words, (Int32,)), Entry(Page.fast_bytes, (Int32,)), HELPERS...,
    WHOLE..., Entry(Page.whole_base, (Int64,)), Entry(Page.whole_record, (Int64,))];
    config = Config(; optimize = !quick, opt_level = :O3, strip_names = !quick, host_modules = ["julia_fast"], show_errors = false))
write(joinpath(dir, "page.wasm"), bytes)
WasmTarget.write_host_files(dir)
println(length(bytes), " bytes in ", round(t; digits = 1), " s")
