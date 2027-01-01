# What a page calls: source text in, what it printed and the value of its last expression out.

base(n::Symbol) = global_value(ROOT.Base, n)
"What the program printed since the last time."
printed()::String = call(Any[T_.String, call(Any[base(:take!), PAGE_OUT[]])])::String
"What to say of an error of the runtime itself, which no program should meet: its kind, and the methods it was in."
function stopped(@nospecialize(e))::String
    local why = e isa ErrorException ? e.msg : e isa ArgumentError ? string("ArgumentError: ", e.msg::String) : e isa BoundsError ? "BoundsError" : e isa TypeError ? string("TypeError in ", String(e.func)) :
        e isa KeyError ? "KeyError" : e isa MethodError ? "MethodError" : e isa UndefRefError ? "UndefRefError" : e isa DivideError ? "DivideError" : e isa InexactError ? "InexactError" :
        e isa StackOverflowError ? "StackOverflowError" : e isa OutOfMemoryError ? "OutOfMemoryError" : e isa FieldError ? string("FieldError ", String(e.field)) : "an error of another kind"
    local at = String[]
    for f in Iterators.reverse(STACK); length(at) < 12 && push!(at, frame_name(f)); end
    return string("the page itself failed: ", why, "; in ", join(at, " < "))
end
"The places from the program's own top-level code on, without what the page called to run it."
of_program(places::Vector{Place})::Vector{Place} = (local k = findfirst(p -> !(p.frame.method isa PMethod), places); k === nothing ? places : places[k:end])
"What can be said of an error whose own text could not be made: its type and where it was, and why there is no text."
function unshown(@nospecialize(x), places::Vector{Place}, @nospecialize(why))::String
    local named(@nospecialize(v)) = (local t = type_of(v); t isa PData ? string(t.name.name, v isa PObj && !isempty(v.f) && v.f[1] isa String ? string(": ", v.f[1]) : "") : "error")
    local at(ps::Vector{Place}) = join(map(frame_name, ps[1:min(end, 8)]), " < ")
    return string(named(x), " in ", at(places), "\n(its text could not be made: ", why isa PageThrow ? string(named(why.value), " in ", at(why.places)) : "the page itself failed", ")")
end
"Run source text in `Main` as a file of it would run; what it printed, then its value as `repr` writes it or as the prompt shows it, or the error as Julia shows it."
function evaluate(source::String, prompt::Bool = false)::String
    empty!(EXCEPTIONS); empty!(STACK); NESTED[] = ONWARD[] = 0; to_depth!(Int32(0)); empty!(TRIES)
    local shown = try
        local v = call(Any[base(:include_string), ROOT.Main, source, "page"])
        prompt && v !== nothing && (declare_global!(ROOT.Main, :ans, true, nothing); set_global!(ROOT.Main, :ans, v))
        v === nothing || prompt && endswith(rstrip(source), ';') ? "" : call(Any[base(prompt ? :page_display : :repr), v])::String
    catch e
        e isa PageThrow || return string(printed(), stopped(e))
        local x = e.value
        while x isa PObj && x.type.name.name === :LoadError; x = x.f[3]; end
        string("ERROR: ", try; call(prompt ? Any[base(:sprint), base(:showerror), x, call(Any[base(:_reformat_bt), entries(of_program(e.places), 0)...])] : Any[base(:sprint), base(:showerror), x])::String
        catch e2; unshown(x, e.places, e2); end)
    end
    return string(printed(), shown)
end
