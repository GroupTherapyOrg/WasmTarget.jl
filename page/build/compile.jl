# Compiles the runtime to WasmGC: `julia --project=<WasmTarget> --startup-file=no page/build/compile.jl <folder>`
using WasmTarget
module Page
include("../src/kernel.jl")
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
compile_after(n::Int64)::Nothing = (COMPILE_AT[] = n; nothing)
run_prompt()::Nothing = (print(evaluate(String(copy(INPUT[])), true)); nothing)
end
const dir = ARGS[1]
const quick = length(ARGS) > 1
t = @elapsed bytes = WasmTarget.compile([Entry(Page.reserve, (Int64,)), Entry(Page.put, (Int64, Int64)), Entry(Page.boot, ()), Entry(Page.run_source, ()), Entry(Page.run_prompt, ()), Entry(Page.compile_after, (Int64,))];
    config = Config(; optimize = !quick, opt_level = :O3, strip_names = !quick))
write(joinpath(dir, "page.wasm"), bytes)
WasmTarget.write_host_files(dir)
println(length(bytes), " bytes in ", round(t; digits = 1), " s")
