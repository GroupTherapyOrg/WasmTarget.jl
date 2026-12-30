# calls of Base's functions, run by the page's interpreter over Base's own lowered code, against Julia's answers
include("../src/kernel.jl"); include("../src/lift.jl"); init_types!()
t = @elapsed n = load_methods!(); println(n, " methods in ", round(t; digits = 1), " s")
for T in (PObj, PTuple, PMem, PRef, PPtr, PModule, PBinding, PMethod, PName, PData, PUnion, PAll, PVar, PTypeOf, PSvec, Op, PCode, Frame, PBuiltin); @eval Base.show(io::IO, x::$T) = print(io, "<", $(string(T)), ">"); end
function alike(@nospecialize(a), @nospecialize(b), d = 0)
    d > 12 && return true
    values_egal(a, b) && return true
    a isa Float64 && b isa Float64 && return isequal(a, b)
    if a isa PObj && b isa PObj
        a.type === b.type && length(a.f) == length(b.f) || return false
        if a.type.name === T_.Array
            x, y = array_elems(a), array_elems(b)
            return length(x) == length(y) && all(i -> alike(x[i], y[i], d + 1), eachindex(x))
        end
        return all(i -> alike(a.f[i], b.f[i], d + 1), eachindex(a.f))
    elseif a isa PTuple && b isa PTuple; return length(a.v) == length(b.v) && all(i -> alike(a.v[i], b.v[i], d + 1), eachindex(a.v))
    elseif a isa PMem && b isa PMem; return true
    elseif a isa PRef && b isa PRef; return a.at == b.at
    end
    false
end
shown(@nospecialize(x)) = x isa PObj ? string(show_type(x.type), "(", join([shown(y) for y in x.f[1:min(end,4)]], ", "), ")") : x isa PTuple ? string("(", join(map(shown, x.v), ", "), ")") : ptype(x) ? show_type(x) : x isa PMem ? "Memory($(x.n))" : x isa PRef ? "ref" : x isa PModule ? string("module ", x.name) : x isa PMethod ? string("method ", x.name) : repr(x)
trace_of(e, bt) = (fr = [string(f.func, ":", basename(string(f.file)), ":", f.line) for f in stacktrace(bt) if occursin("/lib/WasmJulia/src/", string(f.file))]; string(first(sprint(showerror, e), 300), "\n        ", join(fr[1:min(end, 7)], " < ")))
const LIMIT = Ref(0)
function try_call(@nospecialize(f), @nospecialize(xs...))
    COUNTS[4] = COUNTS[2] + 20_000_000
    want = try; Some(lift_object(deepcopy(f)(deepcopy(xs)...))); catch e; e; end
    got = try; Some(call(Any[lift_object(f), map(lift_object, deepcopy(xs))...])); catch e; e isa PageThrow ? e : (e, catch_backtrace()); end
    empty!(EXCEPTIONS); empty!(STACK)
    ok = want isa Some ? got isa Some && alike(something(got), something(want)) : got isa PageThrow && got.value isa PObj && got.value.type === lift(typeof(want))
    ok || println("✗ ", f, map(x -> first(repr(x), 60), xs), "\n   want ", first(want isa Some ? shown(something(want)) : string(typeof(want)), 300), "\n   got  ", first(got isa Some ? shown(something(got)) : got isa PageThrow ? "THROWS " * shown(got.value) * "\n        " * join([string(m.name, ":", m.line) for m in WHERE[][max(1,end-9):end]], " > ") : trace_of(got...), 700))
    return ok
end
flush(stdout)
ONLY = isempty(ARGS) ? nothing : parse(Int, ARGS[1])
cases = Any[(+,1,2), (+,1,2.5), (*,2,3.0), (div,7,2), (div,7,0), (mod,-7,3), (^,2,10), (^,2.0,0.5), (sqrt,2.0), (sin,1.0), (exp,1.0), (log,2.0), (hypot,3,4), (gcd,12,18), (string,1), (string,"a",1,'c',2.5), (string,1.5f0),
 (length,[1,2,3]), (sum,[1,2,3]), (sum,[1.0,2.5]), (reverse,[1,2,3]), (sort,[3,1,2]), (sort,["b","a"]), (map,abs,[-1,2]), (filter,iseven,[1,2,3,4]), (collect,1:5), (vcat,[1],[2,3]), (hcat,[1,2],[3,4]), (cumsum,[1,2,3]),
 (uppercase,"abc"), (split,"a,b,c",","), (join,["a","b"],"-"), (replace,"aXbX","X"=>"yy"), (parse,Int,"42"), (parse,Float64,"3.25"), (occursin,"b","abc"), (startswith,"abc","ab"), (repeat,"ab",3), (lpad,"1",3), (strip,"  a "),
 (Dict,1=>2,3=>4), (getindex,Dict(:a=>1),:a), (getindex,Dict(:a=>1),:b), (haskey,Dict("x"=>1),"x"), (Set,[1,2,2]), (merge,(a=1,),(b=2,)), (zip,[1],[2]), (collect,zip([1,2],[3,4])), (enumerate,[1]), (collect,enumerate([5,6])),
 (tuple,1,2), (Base.tail,(1,2,3)), (ntuple,identity,3), (repr,[1,2,3]), (repr,"a\n"), (repr,1.0), (repr,:a), (repr,(1,2)), (repr,1:3), (repr,'a'), (repr,nothing), (repr,Int), (repr,Vector{Int}), (repr,Dict(1=>2)), (repr,1//2), (repr,1+2im), (repr,[1.0 2.0; 3.0 4.0]), (repr,(a=1,b="x")), (repr,:(f(x)+1)),
 (getindex,[1,2],3), (+,1,"a"), (convert,Int,2.5), (Int8,300), (isless,1,2), (cmp,"a","b"), (hash,1), (hash,"abc"), (hash,:a), (hash,[1,2])]
r = Any[]
t = @elapsed for c in (ONLY === nothing ? cases : cases[ONLY:ONLY]); push!(r, (c, try_call(c...))); flush(stdout); end
println(count(last, r), " of ", length(r), " alike; ", round(t; digits = 1), " s; ", COUNTS[2], " calls run, ", COUNTS[1], " looked up")
