# The C libraries a program is given to link (Config.libraries): test/fixtures/counter, whose functions have the shapes C's have, and
# src/lib's zlib under a name of its own. What C would answer is computed here in Julia.
module GivenLibrariesTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
const COUNTER = ["libcounter" => joinpath(@__DIR__, "..", "fixtures", "counter", "counter.a")]
const ZLIB = ["libmine" => [joinpath(pkgdir(W), "src", "lib", "stdlib.a")]]

module Cases
const libcounter = "@rpath/libcounter.2.dylib"   # the name a Julia package's file has on one system
mutable struct Counter
    handle::Ptr{Cvoid}
    function Counter(name::String)
        local place = Ref{Ptr{Cvoid}}(C_NULL)
        ccall((:counter_open, libcounter), Cint, (Cstring, Ptr{Ptr{Cvoid}}), name, place) == 0 || error("no counter")
        return new(place[])
    end
end
add!(c::Counter, xs::Vector{Float64}) = ccall((:counter_add, libcounter), Cvoid, (Ptr{Cvoid}, Ptr{Float64}, Csize_t), c.handle, xs, length(xs))
function mean(c::Counter)
    local n = Ref{Cint}(0)
    local m = ccall((:counter_mean, libcounter), Cdouble, (Ptr{Cvoid}, Ref{Cint}), c.handle, n)
    return m, Int(n[])
end
name(c::Counter) = unsafe_string(ccall((:counter_name, libcounter), Cstring, (Ptr{Cvoid},), c.handle))
opened() = Int(@ccall libcounter.counter_opened()::Cint)
close!(c::Counter) = (ccall((:counter_close, libcounter), Cvoid, (Ptr{Cvoid},), c.handle); c.handle = C_NULL; nothing)

function handle(n::Int)
    local c, d = Counter("first"), Counter("välue " * string(n))
    add!(c, Float64[i^2 for i in 1:n])
    add!(d, [0.5]); add!(d, [1.5, 4.0])
    local (m, k), (u, v) = mean(c), mean(d)
    local said = string(name(c), ' ', m, ' ', k, ' ', name(d), ' ', u, ' ', v, ' ', opened())
    close!(c); close!(d)
    return string(said, ' ', opened())
end
handle_as_c(n::Int) = string("first ", sum(Float64[i^2 for i in 1:n]) / n, ' ', n, " välue ", n, " 2.0 3 2 0")
function list(n::Int)
    local cs = [Counter("c").handle for _ in 1:n]
    local before = opened()
    local closed = ccall((:counter_close_all, libcounter), Cint, (Ptr{Ptr{Cvoid}}, Cint), cs, n)
    return string(before, ' ', closed, ' ', opened(), ' ', all(==(C_NULL), cs))
end
list_as_c(n::Int) = "$n $n 0 true"
shorts(n::Int) = (xs = Int16[(-1)^i * i * 100 for i in 1:n]; ccall((:counter_double, libcounter), Cvoid, (Ptr{Int16}, Csize_t), xs, n); join(xs, ' '))
shorts_as_c(n::Int) = join((2 * (-1)^i * i * 100 for i in 1:n), ' ')
scaled(n::Int) = string(ccall((:counter_scale, libcounter), Cfloat, (Cfloat, Clonglong), 1.5f0, n))
scaled_as_c(n::Int) = string(1.5f0 * n)
struct Point; x::Cint; y::Cdouble; end
struct_of(n::Int) = (p = Ref(Point(n, 1.0)); Int(ccall((:counter_opened, libcounter), Cint, (Ref{Point},), p)))
wrongly(n::Int) = ccall((:counter_scale, libcounter), Cfloat, (Cdouble, Clonglong), 1.5, n) > 0
waits(n::Int) = Int(ccall((:counter_wait, libcounter), Cint, ()))
half(x::Float64)::Float64 = x / 2
calls_back(n::Int) = Int(ccall((:counter_apply, libcounter), Cdouble, (Ptr{Cvoid}, Cdouble), @cfunction(half, Float64, (Float64,)), n))
calls_back_later(n::Int) = (f = @cfunction(half, Float64, (Float64,)); k = Float64(n); Int(ccall((:counter_apply, libcounter), Cdouble, (Ptr{Cvoid}, Cdouble), f, k)))
@noinline applied(f::Ptr{Cvoid}, n::Int) = ccall((:counter_apply, libcounter), Cdouble, (Ptr{Cvoid}, Cdouble), f, n)
function calls_back_far(n::Int)
    try
        return Int(applied(@cfunction(half, Float64, (Float64,)), n))
    catch e
        return e isa ArgumentError && occursin("cannot call back", e.msg) ? 1 : 2
    end
end
absent(n::Int) = Int(ccall((:counter_absent, libcounter), Cint, ()))
checksum(n::Int) = (v = UInt8[i % UInt8 for i in 1:n]; Int(ccall((:crc32, "libmine"), Culong, (Culong, Ptr{UInt8}, Cuint), 0, v, n)))
end

shown(f) = try; f(); "no rejection"; catch e; sprint(showerror, e); end

with(libraries) = (f, types) -> W.compile(f, types; libraries)

@testset "a program calls the library it was given" begin
    local cases = Main.WTChild.RunCase[]
    for (f, as_c) in ((Cases.handle, Cases.handle_as_c), (Cases.list, Cases.list_as_c), (Cases.shorts, Cases.shorts_as_c), (Cases.scaled, Cases.scaled_as_c))
        local hashed(n::Int64) = text_hash(f(n))
        local expected(n::Int64) = text_hash(as_c(n))
        local (plain, optimized) = Main.WTVerdict._modules((g, types; rest...) -> W.compile(g, types; libraries = COUNTER, rest...), hashed, (Int64(1),))
        append!(cases, [Main.WTChild.RunCase("$(nameof(f))($n)", plain, (n,), Main.WTChild.native_answer(expected, (n,)); optimized) for n in Int64.(1:3)])
    end
    local (plain, optimized) = Main.WTVerdict._modules((g, types; rest...) -> W.compile(g, types; libraries = ZLIB, rest...), Cases.checksum, (Int64(1),))
    push!(cases, Main.WTChild.RunCase("zlib by another name", plain, (Int64(100),), Main.WTChild.native_answer(n -> n == 100 ? 1710231362 : 0, (Int64(100),)); optimized))
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

@testset "what cannot cross, or is not there, is refused, and says why" begin
    local compile = with(COUNTER)
    @test occursin("counter_opened takes a Ref", shown(() -> compile(Cases.struct_of, (Int64,))))
    @test occursin("where the library's own takes and gives fl>f", shown(() -> compile(Cases.wrongly, (Int64,))))
    @test occursin("wasi_snapshot_preview1.sched_yield", shown(() -> compile(Cases.waits, (Int64,))))
    @test occursin("cannot call back", shown(() -> compile(Cases.calls_back, (Int64,))))
    @test occursin("cannot call back", shown(() -> compile(Cases.calls_back_later, (Int64,))))
    # where the program hides it, as it runs
    local (plain, optimized) = Main.WTVerdict._modules((g, types; rest...) -> W.compile(g, types; libraries = COUNTER, rest...), Cases.calls_back_far, (Int64(1),))
    local far = only(Main.WTChild.run_cases([Main.WTChild.RunCase("a callback a program hides", plain, (Int64(4),), Main.WTChild.native_answer(n -> 1, (Int64(4),)); optimized)]))
    @test far.ok || (@info far.why; false)
    @test occursin("counter_absent", shown(() -> compile(Cases.absent, (Int64,))))
    # without the library the same program is refused, before and after one compiled with it
    for _ in 1:2
        @test occursin("libcounter", shown(() -> W.compile(Cases.scaled, (Int64,))))
        @test shown(() -> compile(Cases.scaled, (Int64,))) == "no rejection"
    end
    mktempdir() do dir
        local other = joinpath(dir, "other.a")
        @test occursin("no file", shown(() -> W.Config(; libraries = ["libother" => other])))
        write(other, "not an object")
        @test occursin("not for WebAssembly", shown(() -> W.Config(; libraries = ["libother" => other])))
    end
end

@testset "the functions of an archive are its own, by their types" begin
    local counter = only(W.Config(; libraries = COUNTER).libraries)
    @test counter.functions[:counter_mean] == "ii>d" && counter.functions[:counter_scale] == "fl>f" && !haskey(counter.functions, :malloc)
    # as the lists beside WasmTarget's own archives say
    for name in ("stdlib", "special", "openblas")
        local read_ = only(W.Config(; libraries = [name => joinpath(pkgdir(W), "src", "lib", name * ".a")]).libraries).functions
        local listed = [split(line) for line in eachline(joinpath(pkgdir(W), "src", "lib", name * ".txt"))]
        @test !isempty(listed) && all(l -> get(read_, Symbol(l[1]), "") == l[2], listed)
    end
end

@testset "a library by any name its file has" begin
    @test all(n -> W.library_stem(n) == "libz", ("libz", "libz.so", "libz.so.1.3", "@rpath/libz.1.dylib", "/usr/lib/libz.1.dylib", "libz-1.dll", "libz.a"))
end
end
