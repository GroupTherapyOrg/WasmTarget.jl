# Base's match context (julia/base/pcre.jl:34 get_local_match_context) holds nothing but the JIT's stack: natively each thread
# makes one, with a stack for JIT-compiled matches (create_match_context). PCRE2 in a module has no JIT, so the context it matches
# with is none, C_NULL, PCRE2's own default. precedent(WasmCompat.jl, ext/WasmCompatPCRE2Ext.jl, the same overlay).
@quarantine pin"julia/base/pcre.jl:34 get_local_match_context" "the match context holds the JIT's stack alone (julia/base/pcre.jl:14 create_match_context), and PCRE2 in a module has no JIT, so it matches with PCRE2's default context" Base.PCRE.get_local_match_context @overlay METHOD_TABLE @inline Base.PCRE.get_local_match_context()::Ptr{Cvoid} = C_NULL

# Base compiles a pattern under a lock its __init__ makes (julia/base/pcre.jl:29 PCRE_COMPILE_LOCK), and without one where none is
# made yet: a module runs one thread and no __init__ of Base's, so it is that branch
@quarantine pin"julia/base/regex.jl:70 compile" "Base compiles a Regex under a lock made by its __init__, or with none before; a module has one thread and compiles as before one is made" Base.compile @overlay METHOD_TABLE function Base.compile(regex::Regex)::Regex
    if regex.regex == C_NULL
        regex.regex = Base.PCRE.compile(regex.pattern, regex.compile_options)
        Base.PCRE.jit_compile(regex.regex)
    end
    return regex
end
