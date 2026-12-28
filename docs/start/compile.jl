using WasmTarget

function squares(n::Int64)
    for i in 1:n
        println(i, " squared is ", i^2)
    end
end

write("squares.wasm", WasmTarget.compile(squares, (Int64,)))

# The two files a page needs to run it.
for file in ("julia_host.mjs", "julia_task.mjs")
    cp(joinpath(pkgdir(WasmTarget), "src", "js", file), file; force = true)
end
