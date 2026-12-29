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
    for f in Iterators.reverse(STACK); length(at) < 12 && push!(at, String(f.name)); end
    return string("the page itself failed: ", why, "; in ", join(at, " < "))
end
"Run source text in `Main` as a file of it would run; what it printed, then its value as `repr` writes it or as the prompt shows it, or the error as Julia shows it."
function evaluate(source::String, prompt::Bool = false)::String
    empty!(EXCEPTIONS); empty!(STACK)
    local shown = try
        local v = call(Any[base(:include_string), ROOT.Main, source, "page"])
        v === nothing || prompt && endswith(rstrip(source), ';') ? "" : call(Any[base(prompt ? :page_display : :repr), v])::String
    catch e
        e isa PageThrow || return string(printed(), stopped(e))
        local x = e.value
        while x isa PObj && x.type.name.name === :LoadError; x = x.f[3]; end
        string("ERROR: ", try; call(Any[base(:sprint), base(:showerror), x])::String; catch; "an error that cannot be shown"; end)
    end
    return string(printed(), shown)
end
