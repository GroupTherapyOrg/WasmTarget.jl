using WasmTarget

function total()
    xs, ws = [1.0, 2.0, 3.0], [0.5, 0.25, 0.25]
    println(ccall((:weighted_sum, "libmine"), Float64,
        (Ptr{Float64}, Ptr{Float64}, Int64), xs, ws, length(xs)))
end

write("total.wasm", WasmTarget.compile(total, (); libraries = ["libmine" => "mine.o"]))
