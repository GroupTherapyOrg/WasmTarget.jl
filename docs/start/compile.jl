using WasmTarget

function squares(n::Int64)
    for i in 1:n
        println(i, " squared is ", i^2)
    end
end

write("squares.wasm", WasmTarget.compile(squares, (Int64,)))

# The two files a page needs to run it.
WasmTarget.write_host_files()
