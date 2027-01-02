include("fake.jl"); using Random, Printf
Random.seed!(1); n = 64 * 1000; x = rand(Float32, n); m = rand(Float32, 64, 48); k = rand(Float32, 48, 40); bs = [Body((randn(Float32), randn(Float32), randn(Float32)), rand(Float32)) for _ in 1:512]
v = rand(Int, 4096) .>> 8; z(T, d...) = zeros(T, d...)
CASES = (("saxpy", saxpy!, (rand(Float32, n), 2f0, x), n, nothing), ("blur", blur!, (z(Float32, 64, 48), m), (64, 48), nothing), ("mandel", mandel!, (z(Int, 200, 100), 200, 100), (200, 100), nothing),
    ("matmul", matmul!, (z(Float32, 64, 40), m, k), (64, 40), nothing), ("gravity", gravity!, (fill((0f0, 0f0, 0f0), 512), bs), 512, nothing), ("groupsum", groupsum!, (z(Float32, n ÷ 64), x), n, 64),
    ("histogram", histogram!, (z(Int32, 16), x), n, nothing), ("floatsum", floatsum!, (z(Float32, 1), x), n, nothing), ("bits", bits!, (z(Int, 4096), v), 4096, nothing), ("private", private!, (z(Float32, n), x), n, nothing),
    ("outside", outside!, (z(Float32, n), x), n, nothing), ("double", double!, (z(Float32, n), x), n, nothing))
ispath("out") || mkdir("out"); names = String[]
for (name, kern, args, r, g) in CASES
    try
        empty!(LOG); gpu = map(a -> a isa Array ? upload(a) : a, args); kw = g === nothing ? (;) : (; workgroupsize = g)
        t0 = @elapsed kern(Fake())(gpu...; ndrange = r, kw...); empty!(SHADERS); empty!(LOG); t = @elapsed kern(Fake())(gpu...; ndrange = r, kw...)
        (f, code, a, groups, items) = only(LOG); write("out/$name.wgsl", code); write("out/$name.args", a)
        if name != "outside"; kern(CPU())(args...; ndrange = r, kw...); KernelAbstractions.synchronize(CPU()); end
        write("out/$name.want", args[1]); push!(names, "{\"name\":\"$name\",\"groups\":$(collect(groups)),\"items\":$(collect(items)),\"at\":$(gpu[1].at),\"type\":\"$(eltype(args[1]))\"}")
        @printf("%-10s first %5.2f s, again %5.1f ms, %5d bytes of WGSL\n", name, t0, 1e3t, sizeof(code))
    catch e; println(rpad(name, 10), " ", first(sprint(showerror, e), 260)); e isa NotForTheGPU || Base.show_backtrace(stdout, catch_backtrace()[1:min(end, 12)]); println(); end
end
write("out/heap.bin", HEAP[]); write("out/cases.json", "[" * join(names, ",") * "]")
