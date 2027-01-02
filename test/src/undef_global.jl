# A global declared with no value (`global x::T`, a binding Julia holds as PARTITION_KIND_GLOBAL with no value): its
# read before any write raises UndefVarError(name, module) (julia/src/codegen.cpp:3294 emit_globalref, :5587
# emit_checked_var), as dart's late static field with no initializer throws LateError.fieldNI until it is written
# (pkg/front_end/lib/src/kernel/late_lowering.dart:271); a write sets it, and every later read is the value written.
# src/code_generator.jl's StaticFieldInitializerCodeGenerator raises it from the field's lazy initializer. Each case's
# answer is native Julia's, compared in both modules.
module UndefGlobalTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module UndefGlobalCases
# each case its own binding, none given a value before its case writes it: native's run of one case writes only its own
global _ug_read::Int64
global _ug_int::Int64
global _ug_io::IOBuffer
global _ug_io_read::IOBuffer
# the error a read before any write raises, by its fields: its variable's name and the module it was looked up in
_ug_error(e, name::Symbol)::Int64 =
    e isa UndefVarError ? (e.var === name ? Int64(-10) : Int64(-20)) - (e.scope === UndefGlobalCases ? Int64(1) : Int64(2)) : Int64(-100)
# an Int64 binding (dart's explicit initialized flag) read before any write
function read_before_write(x::Int64)::Int64
    try
        return _ug_read + x
    catch e
        return _ug_error(e, :_ug_read)
    end
end
# an Int64 binding written, read, written again and read
function write_then_read(x::Int64)::Int64
    global _ug_int = x
    global _ug_int = _ug_int * 3 + 1
    return _ug_int
end
# an IOBuffer binding (a non-nullable reference, null signals uninitialized) written, then printed to and taken
function iobuffer_written(x::Int64)::Int64
    global _ug_io = IOBuffer()
    print(_ug_io, x, '.')
    print(_ug_io, x + 1)
    local s = String(take!(_ug_io))
    return ncodeunits(s) * 1000 + Int64(codeunit(s, 1))
end
# an IOBuffer binding read before any write
function iobuffer_read_before_write(x::Int64)::Int64
    try
        print(_ug_io_read, x)
        return Int64(position(_ug_io_read))
    catch e
        return _ug_error(e, :_ug_io_read)
    end
end
# a type named with a name that nothing defines (`lu!` of a sparse factor writes `Symbolic{Tv, Ti}` in a method with no
# `where {Tv, Ti}`), on a path the program may never take
struct Held{T}
    x::T
end
function type_of_no_name(x::Int64)::Int64
    try
        x > 1 && return Held{_ug_no_such_type}(x).x
        return x + 7
    catch e
        return _ug_error(e, :_ug_no_such_type)
    end
end
end

const UC = UndefGlobalCases

@testset "a global declared with no value: UndefVarError before its first write" begin
    local cases = Main.WTChild.RunCase[]
    for (f, xs) in ((UC.read_before_write, (1, 2)), (UC.write_then_read, (1, 2)), (UC.iobuffer_written, (1, 2)),
                    (UC.iobuffer_read_before_write, (1,)), (UC.type_of_no_name, (1, 2)))
        local (p, o) = Main.WTVerdict._modules(WasmTarget.compile, f, (Int64(1),))
        for x in xs
            push!(cases, Main.WTChild.RunCase("undef_global/$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    # native's answers: UndefVarError of the binding's name in its module before a write, the value after one
    @test [c.native for c in cases] == [-11, -11, 4, 7, 3049, 3050, -11, 8, -11]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end


# a name nothing defines: refused where every call ends at it, and Julia's UndefVarError as the program runs where one may not
module NameOfNothing
always(n::Int64) = no_such_function(n)
called(n::Int64) = length(string(n, always(n)))
after_loop(n::Int64) = (s = 0; for i in 1:n; s += i; end; NoSuchModule.f(s))
both(n::Int64) = n > 3 ? error("large") : no_such_value
sometimes(n::Int64) = n > 3 ? no_such_function(n) : n
caught(n::Int64) = try; always(n); catch e; e isa UndefVarError ? n + 1 : 0; end
end

@testset "a name nothing defines" begin
    for (f, name, line) in ((NameOfNothing.always, "no_such_function", "always"), (NameOfNothing.called, "no_such_function", "always"),
        (NameOfNothing.after_loop, "NoSuchModule", "after_loop"), (NameOfNothing.both, "no_such_value", "both"))
        text = try; WasmTarget.compile(f, (Int64,); optimize = false); ""; catch e; sprint(showerror, e); end
        @test occursin("ends in an UndefVarError: $name is not defined in", text) && occursin("read in $line at", text) && occursin("undef_global.jl:", text)
    end
    @test WasmTarget.compile(NameOfNothing.sometimes, (Int64,); optimize = false) isa Vector{UInt8}
    @test WasmTarget.compile(NameOfNothing.caught, (Int64,); optimize = false) isa Vector{UInt8}
end


# a global a program only assigns, as a page's setter does, and assignments Julia checks as they run
module Assigned
global only::Int64 = 0
global typed::String = "a"
const FIXED = [1, 2]
@noinline hide(@nospecialize(x))::Any = x
set(n::Int64)::Int64 = (global only = n; n + 1)
converted(n::Int64)::Int64 = try; global typed = n > 5 ? "bc" : hide(n); ncodeunits(typed); catch e; e isa MethodError ? -1 : -2; end
constant(n::Int64)::Int64 = (setglobal!(@__MODULE__, :FIXED, [n]); FIXED[1])
unchecked(n::Int64)::Int64 = (setglobal!(@__MODULE__, :typed, hide(n)); ncodeunits(typed))
end
@testset "globals a program assigns" begin
    for f in (Assigned.set, Assigned.converted)
        local plain, optimized = WasmTarget.compile(f, (Int64,); optimize = false), WasmTarget.compile(f, (Int64,))
        for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$f($k)", plain, (k,), Main.WTChild.native_answer(f, (k,)); optimized) for k in Int64[1, 6]])
            @test r.ok || (@info r.label r.why; false)
        end
    end
    for (f, why) in ((Assigned.constant, "a setglobal! of the constant"), (Assigned.unchecked, "which converts it"))
        @test occursin(why, try; WasmTarget.compile(f, (Int64,); optimize = false); ""; catch e; sprint(showerror, e); end)
    end
end

# a global one module declares and others import, by its name, by another, or through a module between: one global, whoever assigns it
module Owner
global count::Int64 = 1
global loose = 1
global words::Vector{String} = ["a"]
global late::Int64
global state::Any = Ref(0)
bump(n::Int64) = (global count = n; global loose = n; global words = [string(n)]; nothing)
start(n::Int64) = (global late = n; nothing)
back() = (global count = 1; global loose = 1; global words = ["a"]; nothing)
export count
end
module Between
using ..Owner: count, words as names
end
module Reader
using ..Owner: Owner, count as c, loose, words, late, bump, start, back
using ..Between: names
import ..Between
renamed(n::Int64)::Int64 = (back(); bump(n); c + 10 * (loose::Int64))
arrays(n::Int64)::Int64 = (back(); bump(n); push!(names, "x"); length(words) + 10 * ncodeunits(words[1]))
through(n::Int64)::Int64 = (back(); bump(n); Between.count + getfield(Between, :count) + getglobal(Owner, :count))
lately(n::Int64)::Int64 = (a = isdefinedglobal(@__MODULE__, :late); start(n); a + 2 * isdefinedglobal(@__MODULE__, :late) + 4 * late)
end
# defined as the program runs, and only assigned
module Later
global number::Int64
global text::String
global either::Union{Nothing,Vector{Int64}}
global never::Int64
global free
struct Held; x::Int64; end
global kept::Any = Held(1)
global maybe::Union{Nothing,Held} = nothing
defined(n::Int64)::Int64 = (a = isdefinedglobal(Later, :number); global number = n; a + 2 * isdefinedglobal(Later, :number) + 4 * number + 1000 * isdefinedglobal(Later, :never))
referred(n::Int64)::Int64 = (a = @isdefined(text); n > 0 && (global text = "abc"); a + 2 * @isdefined(text) + 4 * n)
nullable(n::Int64)::Int64 = (a = @isdefined(either); global either = nothing; a + 2 * @isdefined(either) + 4 * n)
untyped(n::Int64)::Int64 = (a = @isdefined(free); global free = n; a + 2 * @isdefined(free) + 4 * (free::Int64))
only_kept(n::Int64)::Int64 = (global kept = n; global maybe = nothing; n + 1)
end
module Foreign
using ..Owner: count
assign(n::Int64)::Int64 = (setglobal!(Foreign, :count, n); n)
end
@testset "a global named from other modules, and one defined as the program runs, as native Julia" begin
    for f in (Later.defined, Later.referred, Later.nullable, Later.untyped, Reader.lately, Reader.renamed, Reader.arrays, Reader.through, Later.only_kept)
        # compiled before native Julia assigns anything
        local plain, optimized = WasmTarget.compile(f, (Int64,); optimize = false), WasmTarget.compile(f, (Int64,))
        for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$f", plain, (5,), Main.WTChild.native_answer(f, (5,)); optimized)])
            @test r.ok || (@info r.label r.why; false)
        end
    end
    @test occursin("imports from", try; WasmTarget.compile(Foreign.assign, (Int64,); optimize = false); ""; catch e; sprint(showerror, e); end)
end
# (a read before any assignment, in a module where nothing has assigned it)
module Unset
global number::Int64
field(n::Int64)::Int64 = (n > 0 && (global number = n); try; getfield(Unset, :number); catch e; e isa UndefVarError ? -1 : -2; end)
end
@testset "a module's field read before and after its assignment" begin
    local w = WasmTarget.compile(Unset.field, (Int64,); optimize = false)
    for r in Main.WTChild.run_cases([Main.WTChild.RunCase("field $n", w, (n,), Main.WTChild.native_answer(Unset.field, (n,))) for n in Int64[0, 7]])
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module
