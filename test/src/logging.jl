# Logging answers as native Julia: Base's macros, its loggers and a program's own, over the logger the program sets. A record names
# its file alone, and no path of the machine that compiled the program is in the module (src/patch/logging.jl).
module LoggingTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
using Logging
# a record's place, `@ Main <path>:<line>`, by its file alone, as a module writes it
by_file(s) = join((occursin("@ ", l) ? string(first(split(l, "@ ")), "@ ", last(split(last(split(l, "@ ")), ('/', '\\', ' ')))) : l for l in split(s, '\n')), '\n')
function g1(n)
    io = IOBuffer()
    with_logger(SimpleLogger(io)) do
        @info "hello" n
        @warn "careful $n"
        @debug "not shown"
    end
    by_file(String(take!(io)))
end
function g2(n)
    io = IOBuffer()
    with_logger(ConsoleLogger(io, Logging.Debug; meta_formatter = (l, a...) -> (:normal, string(l), ""), show_limited = false)) do
        @info "hello" n x = [1.5, n]
        @debug "shown"
        @error "bad" exception = ErrorException("e$n")
    end
    String(take!(io))
end
struct Mine <: AbstractLogger; got::Vector{String}; end
Logging.min_enabled_level(::Mine) = Logging.Info
Logging.shouldlog(::Mine, l, m, g, id) = l != Logging.Warn
Logging.handle_message(m::Mine, l, msg, mod, g, id, file, line; kw...) = (push!(m.got, string(l, ":", msg, ":", length(kw), ":", sum(Int[v for (k, v) in kw if v isa Int]; init = 0))); nothing)
function g3(n)
    m = Mine(String[])
    with_logger(m) do
        @info "a" n k = 2n
        @warn "b"
        @error "c" n
        @debug "d"
        @logmsg Logging.LogLevel(500) "e"
        for i in 1:3; @info "once $i" maxlog = 1; end
    end
    join(m.got, ",")
end
function g4(n)
    @warn "to nobody" n
    with_logger(() -> (@info "x"; n + 1), NullLogger()) |> string
end
g6(n) = string(Logging.current_logger() isa AbstractLogger, Logging.min_enabled_level(NullLogger()), Logging.Info < Logging.Warn, string(Logging.Warn), repr(Logging.LogLevel(n)))
g7(n) = string(sort([:b, :a, :ab, Symbol("é"), :B, :abc]), cmp(:a, :b), isless(:x, :x), :a < Symbol("a", n))

end

warns(n::Int64) = (n > 5 && @warn("too big", n); n + 1)
module Raises
using Logging
# a record whose message raises: a SimpleLogger lets it pass, as Base's catch_exceptions says of it
function r1(n::Int64)
    local io = IOBuffer()
    try
        with_logger(() -> @error(error("computed")), SimpleLogger(io))
    catch err
        return Int64(err isa ErrorException && err.msg == "computed")
    end
    return Int64(2)
end
end

@testset "logging answers as native Julia" begin
    texts_match(Texts; inputs = 1:3)
    programs_match(Raises; inputs = 1:1)
end

@testset "a module with a log record holds no path of this machine" begin
    local bytes = String(copy(W.compile(warns, (Int64,); optimize = false)))
    @test !occursin(dirname(@__DIR__), bytes) && !occursin(homedir(), bytes)
end

end # module
