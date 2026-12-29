# What a page calls: source text in, what it printed and the value of its last expression out.

base(n::Symbol) = global_value(ROOT.Base, n)
"What the program printed since the last time."
printed()::String = call(Any[T_.String, call(Any[base(:take!), PAGE_OUT[]])])::String
"Run source text in `Main` as a file of it would run; what it printed, then its value as `repr` writes it or as the prompt shows it, or the error as Julia shows it."
function evaluate(source::String, prompt::Bool = false)::String
    empty!(EXCEPTIONS); empty!(STACK)
    local shown = try
        local v = call(Any[base(:include_string), ROOT.Main, source, "page"])
        v === nothing || prompt && endswith(rstrip(source), ';') ? "" : call(Any[base(prompt ? :page_display : :repr), v])::String
    catch e
        e isa PageThrow || rethrow()
        local x = e.value
        while x isa PObj && x.type.name.name === :LoadError; x = x.f[3]; end
        string("ERROR: ", try; call(Any[base(:sprint), base(:showerror), x])::String; catch; "an error that cannot be shown"; end)
    end
    return string(printed(), shown)
end
