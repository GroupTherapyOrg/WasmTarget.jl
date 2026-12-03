# Regression tests for Julia 1.13 Base.print_to_string / Base.print / Base.string_with_env
# length-bound Vararg{Any, N} overlays and Base.unsafe_takestring!(::IOBuffer) (src/patch/io.jl):
# 1. prevind / nextind (error path calls 2-arg string("n cannot be negative: ", n))
# 2. parse(Int64, SubString(...)) (Base.tryparse_internal error path calls 6-arg string(...) and repr/takestring!)
# 3. Multi-arg heterogeneous string(a, b, ...) at 2, 6, and 12 args (exceeds 1.13 max_args=1 and 1.12 max_args=10)
# 4. Multi-arg heterogeneous print(io, ...), println(io, ...), string_with_env, and sprint(show, ...)
module PrintToStringVarargTest

using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases

function _str_hash(s::String)::Int64
    local h = Int64(ncodeunits(s))
    for i in 1:ncodeunits(s)
        h = h * Int64(131) + Int64(codeunit(s, i))
    end
    return h
end

function prevind_nextind_case(n::Int64)::Int64
    local s = n > 0 ? "αβγδε" : "abcdef"
    local last_i = lastindex(s)
    local p1 = prevind(s, last_i, 1)
    local p2 = prevind(s, last_i, 2)
    local n1 = nextind(s, 1, 1)
    local n2 = nextind(s, 1, 2)
    return p1 * 1000000 + p2 * 10000 + n1 * 100 + n2
end

function parse_substring_case(k::Int64)::Int64
    local raw = k > 0 ? "val=12345;neg=-678" : "val=09876;neg=-042"
    local a = parse(Int64, SubString(raw, 5, 9))
    local b = parse(Int64, SubString(raw, 15, ncodeunits(raw)))
    return a * 1000 + b
end

function multiarg_string_case(n::Int64, x::Float64)::Int64
    local s2 = string("x=", n)
    local sub = SubString("hello world", 7, 11)
    local s6 = string("n=", n, " sub=", sub, " ok=", n > 0)
    local s12 = string("a", n, ':', x, ',', true, ';', 'Z', '|', sub, '#', n + 1, "!")
    local ok = (s2 == (n == 42 ? "x=42" : "x=-7"))
    return _str_hash(s2) + _str_hash(s6) * 3 + _str_hash(s12) * 7 + Int64(ok)
end

function multiarg_print_env_case(n::Int64, x::Float64)::Int64
    local io = IOBuffer()
    print(io, "n=", n, ", x=", x, ", c=", '!', ", b=", n > 0)
    println(io, " | tail=", n + 1, " ", "end")
    local s_io = String(take!(io))
    local s_env = Base.string_with_env(:compact => true, "v=", x, ", k=", n)
    local s_sp = sprint(show, n > 0 ? "hi" : "bye")
    return _str_hash(s_io) + _str_hash(s_env) * 5 + _str_hash(s_sp) * 11
end

end # module Cases

@testset "Length-bound vararg string/print/parse execute with native parity" begin
    local runs = Main.WTChild.RunCase[]
    for (name, f, argtypes, args_list) in (
        ("prevind_nextind", Cases.prevind_nextind_case, (Int64,), ((Int64(1),), (Int64(0),))),
        ("parse_substring", Cases.parse_substring_case, (Int64,), ((Int64(1),), (Int64(0),))),
        ("multiarg_string", Cases.multiarg_string_case, (Int64, Float64), ((Int64(42), 1.5), (Int64(-7), -2.25))),
        ("multiarg_print_env", Cases.multiarg_print_env_case, (Int64, Float64), ((Int64(42), 3.141592653589793), (Int64(0), -0.5))),
    )
        local bytes = WasmTarget.compile(f, argtypes)
        for args in args_list
            push!(runs, Main.WTChild.RunCase("$name$args", bytes, args, Main.WTChild.native_answer(f, args)))
        end
    end
    local results = Main.WTChild.run_cases(runs)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(runs) && all(r -> r.ok, results)
end

end # module PrintToStringVarargTest
