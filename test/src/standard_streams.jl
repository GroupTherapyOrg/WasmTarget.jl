# Standard output, standard error and the clocks, which a wasm module takes from its host
# (src/julia/runtime/rtutils.jl JULIA_HOST_MODULE, the names and signatures of JuliaWASM/WasmCodegen.jl's js/julia.mjs):
# the bytes a module writes to each stream are native Julia's, and a program that writes none imports none.
module StandardStreamsTest
using Test, WasmTarget
const W = WasmTarget

module Cases
core(n::Int64)::Int64 = (println(Core.stdout, "a", n); n)
line(n::Int64)::Int64 = (println("a", n); n)
shown(n::Int64)::Int64 = (@show n; n)
# two streams, a character of several bytes, a line left open
both(n::Int64)::Int64 = (print(stderr, 'é', 1.5); print("no newline ∀"); n)
values(n::Int64)::Int64 = (println([1, n], " ", (n, 2.5), " ", :sym, " ", nothing, true, 0x1f); show("q\n"); println(); println(Float32(n)); n)
loop(n::Int64)::Int64 = (for i in 1:n; print(i, i < n ? ", " : "\n"); end; n)
monotonic(n::Int64)::Int64 = (a = time_ns(); b = time_ns(); a > 0 && b >= a ? n : 0)
wall(n::Int64)::Int64 = 1.7e9 < time() < 4e9 ? n : 0
# the display a program starts with is of its own standard output, and one it pushes stands before it
displays(n::Int64)::Int64 = (display([1, n]); display("a$n"); display(n => 2.5); display(MIME("text/plain"), (n, 'c')); display("text/plain", [1.5 n; 2 3]); n)
struct Kept <: AbstractDisplay; io::IOBuffer; end
Base.display(d::Kept, x) = (print(d.io, "<", x, ">"); nothing)
function pushed(n::Int64)::Int64
    local d = Kept(IOBuffer())
    pushdisplay(d); display(n); display("s"); popdisplay(d); display(n + 1)
    print(String(take!(d.io)), displayable("text/plain"), displayable("image/png"))
    return n
end
struct Adder end
(::Adder)(x::Int64)::Int64 = div(12, x) + 1
failing(n::Int64)::Int64 = n > 5 ? n : error("no good: $n")
beyond(n::Int64)::Int64 = [1, 2][n]
fine(n::Int64)::Int64 = n + 2
silent(n::Int64)::Int64 = n + 1
redirected(n::Int64)::Int64 = (redirect_stdout(devnull); n)
end
const C = Cases

const HOST = """
const fs = require('fs'), m = new WebAssembly.Module(fs.readFileSync(process.argv[1]), {builtins: ['js-string'], importedStringConstants: ''});
const streams = {1: [], 2: []}, dart = new Proxy({}, {get: () => () => '', has: () => true});
const julia = {write_byte: (fd, b) => { streams[fd].push(b); }, hrtime: () => process.hrtime.bigint(), clock_now: () => Date.now() / 1000};
const used = WebAssembly.Module.imports(m).filter(i => i.module === 'julia').map(i => i.name).sort().join(',');
const answer = String(new WebAssembly.Instance(m, {dart, julia}).exports[process.argv[2]](3n));
console.log([answer, Buffer.from(streams[1]).toString('hex'), Buffer.from(streams[2]).toString('hex'), used].join('|'));"""

function wasm_streams(f)
    local path = tempname() * ".wasm"
    write(path, W.compile(f, (Int64,)))
    local said = readchomp(`node -e $HOST $path $(string(nameof(f)))`)
    rm(path)
    return split(said, '|')
end
function native_streams(f)
    local out, err = tempname(), tempname()
    local answer = open(out, "w") do o; open(err, "w") do e; redirect_stdio(() -> f(Int64(3)); stdout = o, stderr = e); end; end
    local said = [string(answer), bytes2hex(read(out)), bytes2hex(read(err))]
    rm(out); rm(err)
    return said
end

@testset "the bytes a module writes to each stream are native Julia's" begin
    for f in (C.core, C.line, C.shown, C.both, C.values, C.loop)
        local got = wasm_streams(f)
        @test got[1:3] == native_streams(f) || (@info nameof(f) got; false)
        @test got[4] == "write_byte"
    end
end

# Julia's own display writes to the stream it started with, so its answer is asked of one made on the stream it is given here
function native_displays(f)
    Base.Multimedia.pushdisplay(TextDisplay(IOContext(stdout)))
    try; return f(Int64(3)); finally; Base.Multimedia.popdisplay(); end
end

@testset "display writes to standard output" begin
    for f in (C.displays, C.pushed)
        local got, out = wasm_streams(f), tempname()
        open(o -> redirect_stdout(() -> native_displays(f), o), out, "w")
        @test String(hex2bytes(got[2])) == read(out, String)
        rm(out)
    end
end

# what an entry ends in, by the host: its answer, or that it threw a Julia error, and the text on standard error
function ends_in(f; options...)
    local path = tempname() * ".wasm"
    write(path, W.compile(f, (Int64,); options...))
    local host = replace(HOST, "const answer = String(new WebAssembly.Instance(m, {dart, julia}).exports[process.argv[2]](3n));" =>
        "const inst = new WebAssembly.Instance(m, {dart, julia}); let answer; try { answer = String(inst.exports[process.argv[2]](3n)); } catch (e) { answer = e.is(inst.exports['\$exceptionTag']) ? 'error' : 'other'; }")
    local said = split(readchomp(`node -e $host $path $(string(nameof(f)))`), '|')
    rm(path)
    return said[1], String(hex2bytes(said[3]))
end
native_error(f) = try; f(Int64(3)); ""; catch e; "ERROR: " * sprint(showerror, e) * "\n"; end

@testset "an error no entry catches is shown where asked for" begin
    for f in (C.failing, C.beyond), optimize in (false, true)
        @test ends_in(f; optimize, show_errors = true) == ("error", native_error(f))
        @test ends_in(f; optimize) == ("error", "")
    end
    @test ends_in(C.fine; show_errors = true) == ("5", "")
    # an object with nothing in it is an entry too, by its type's name
    @test occursin("Adder", String(W.compile(C.Adder(), (Int64,); show_errors = true, strip_names = false)))
    @test_throws "show_errors needs exception_mode" W.compile(C.fine, (Int64,); show_errors = true, exception_mode = :none)
end

@testset "the clocks are the host's" begin
    local ticks, day = wasm_streams(C.monotonic), wasm_streams(C.wall)
    @test ticks[1] == "3" && ticks[4] == "hrtime"
    @test day[1] == "3" && day[4] == "clock_now"
end

@testset "a program that uses none of them imports none, and the streams are not redirected" begin
    @test wasm_streams(C.silent)[4] == ""
    @test (try; W.compile(C.redirected, (Int64,)); nothing; catch e; e; end) isa W.RejectionError
end

end # module
