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
end

const UC = UndefGlobalCases

@testset "a global declared with no value: UndefVarError before its first write" begin
    local cases = Main.WTChild.RunCase[]
    for (f, xs) in ((UC.read_before_write, (1, 2)), (UC.write_then_read, (1, 2)), (UC.iobuffer_written, (1, 2)),
                    (UC.iobuffer_read_before_write, (1,)))
        local (p, o) = Main.WTVerdict._modules(WasmTarget.compile, f, (Int64(1),))
        for x in xs
            push!(cases, Main.WTChild.RunCase("undef_global/$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    # native's answers: UndefVarError of the binding's name in its module before a write, the value after one
    @test [c.native for c in cases] == [-11, -11, 4, 7, 3049, 3050, -11]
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

end # module
