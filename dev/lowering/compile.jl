# Julia 1.14's own lowering (Base.JuliaLowering) as a module: four programs in, the lowered tree walked to a number that native Julia gives too.
# julia +rc --project=. dev/lowering/compile.jl <out>, then dev/lowering/check.jl <out>.wasm. Macros are not expanded, and names made unique take a counter
using WasmTarget
const JL = Base.JuliaLowering
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE JL.is_defined_and_owned_global(mod::Module, name::Symbol, world::UInt) = false
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE JL.expand_macro(ctx::JL.MacroExpansionContext, st::Base.Syntax) = throw(ArgumentError("a macro"))
# a note kept beside a node, asked for with a default of true or false, is one
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE function JL.getmeta(st::Base.Syntax, name::Symbol, default::Bool)::Bool
    return isnothing(st.meta) ? default : get(st.meta::Base.ImmutableDict{Symbol,Any}, name, default)::Bool
end
# the text of a node in the message of a bug of lowering's own: its kind alone
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.node_string(st::Base.Syntax, n::Int) = string("Syntax ", Base.head(st))
# (the text of a global's binding: no message of lowering holds one)
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.print_partition(io::IO, partition::Core.BindingPartition) = print(io, "a partition")
# (nor the text of compiled code)
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.show(io::IO, src::Core.CodeInfo; debuginfo::Symbol = :source) = print(io, "CodeInfo(...)")
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.show(io::IO, x::Core.MethodInstance) = print(io, "a MethodInstance")
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.show(io::IO, x::Core.CodeInstance) = print(io, "a CodeInstance")
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.show(io::IO, x::Core.DebugInfo) = print(io, "a DebugInfo")
# one world, a module's counter of names, and a CodeInfo's fields as they are
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.get_world_counter() = UInt(1)
const NAMES = Ref{UInt32}(0)
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE JL.module_unique_name(mod::Module) = (NAMES[] += 0x1; string(NAMES[]))
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.getproperty(ci::Core.CodeInfo, s::Symbol) = getfield(ci, s)
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE JL.reserve_module_binding_i(mod::Module, basename::String) = (NAMES[] += 0x1; string(basename, "##", NAMES[]))
# (Julia's command line: lowering asks it for `depwarn` alone)
Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE Base.JLOptions() = (; depwarn = Int8(0), warn_scope = Int8(0))
const SRC = (Meta.parse("f(x) = x + 1"), Meta.parse("x -> (y = 2x; while y > 3; y -= 1; end; y)"), Meta.parse("g1(v, k) = [a + k for a in v if a > 1]"), Meta.parse("function h(a::Int, b...; c = 2, d...) ; try; a += b[1]; catch e; rethrow(); finally; c = 3; end; (a, c); end"))
mix(h::Int64, s::String)::Int64 = (for c in codeunits(s); (c == UInt8('#') || UInt8('0') <= c <= UInt8('9')) && continue; h = (31h + c) % 1000000007; end; h)
function walk(h::Int64, st::Base.Syntax)::Int64
    h = mix(h, String(Base.head(st)))
    v = st.value
    v isa String ? (h = mix(h, v)) : v isa Symbol ? (h = mix(h, String(v))) : v isa Int64 ? (h = (31h + v) % 1000000007) : v isa Bool && (h = 7h + v)
    if !Base.JuliaSyntax.is_leaf(st); for c in Base.JuliaSyntax.children(st); h = walk(h, c); end; end
    return h
end
low(n::Int64)::Int64 = walk(1, JL.lower(Main, Base.expr_to_syntax(SRC[n], LineNumberNode(1, :x))))
println("native ", [low(n) for n in 1:4], " again ", [low(n) for n in 1:4])
t = time()
b = try WasmTarget.compile(low, (Int64,); optimize = false) catch e; m = sprint(showerror, e); write(ARGS[1] * ".txt", m); println("refused after ", round(time() - t; digits = 1), " s\n", first(m, 1100)); exit(1) end
println("bytes ", length(b), " in ", round(time() - t; digits = 1), " s"); write(ARGS[1] * ".wasm", b)
