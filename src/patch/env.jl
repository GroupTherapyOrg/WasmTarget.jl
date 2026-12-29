# The environment by overlay (julia/base/env.jl): Base reads and writes the process's through the C library's getenv, setenv, unsetenv
# and environ. A module is no process and has none, so it keeps its own, one an instance, empty as it starts, which the program sets.
# precedent(musl: src/env/setenv.c, putenv.c and unsetenv.c, as wasi-libc builds them for Wasm: a variable set again stays where it
# is, a new one goes last, one unset closes its gap, and a name that is empty or holds a `=` is EINVAL). Julia's differs: the
# variables are Strings, so no text is parsed at its `=`.

@quarantine pin"julia/base/env.jl:130 ENV" "the environment of a module's one instance, its variables in the order they were set" Core.Pair const module_environment = Pair{String,String}[]

# a name or a value as the C library is given it: a String with no NUL
@quarantine pin"julia/base/strings/cstring.jl:65 cconvert" "Base converts a variable's name and value to a Cstring, which a NUL inside refuses" Core.String function env_text(s::AbstractString)::String
    local t = String(s)
    '\0' in t && throw(ArgumentError("embedded NULs are not allowed in C strings: $(repr(t))"))
    return t
end

@quarantine pin"julia/base/env.jl:180 get" "getenv's search of the environment, a variable's place or 0" Base.length function env_index(var::String)::Int
    for i in 1:length(module_environment)
        module_environment[i].first == var && return i
    end
    return 0
end

@quarantine pin"julia/base/env.jl:186 in" "Base's _hasenv asks the C library's getenv; a module searches its own environment" Base._hasenv @overlay METHOD_TABLE Base._hasenv(s::AbstractString)::Bool = env_index(env_text(s)) != 0

@quarantine pin"julia/base/env.jl:179 getindex" "Base's access_env reads the C library's getenv; a module reads its own environment" Base.access_env @overlay METHOD_TABLE function Base.access_env(onError::Function, var::AbstractString)::Any
    local i = env_index(env_text(var))
    return i == 0 ? onError(var) : module_environment[i].second
end

@quarantine pin"julia/base/env.jl:190 setindex!" "Base's _setenv calls the C library's setenv; a module sets its own environment's variable" Base._setenv @overlay METHOD_TABLE function Base._setenv(var::AbstractString, val::AbstractString, overwrite::Bool = true)::Nothing
    local name, value = env_text(var), env_text(val)
    (isempty(name) || '=' in name) && throw(SystemError("setenv", Libc.EINVAL, nothing))
    local i = env_index(name)
    i == 0 ? push!(module_environment, name => value) : overwrite && (module_environment[i] = name => value)
    return nothing
end

@quarantine pin"julia/base/env.jl:189 delete!" "Base's _unsetenv calls the C library's unsetenv; a module removes its own environment's variable" Base._unsetenv @overlay METHOD_TABLE function Base._unsetenv(var::AbstractString)::Nothing
    local name = env_text(var)
    (isempty(name) || '=' in name) && throw(SystemError("unsetenv", Libc.EINVAL, nothing))
    local i = env_index(name)
    i == 0 || deleteat!(module_environment, i)
    return nothing
end

@static if Sys.iswindows()
# Base's state there is a place in the block of texts Windows gives, two pointers; here the number of a variable, held as one
# (behind a barrier: folded, it would be a constant pointer, which a module refuses as an address of the machine that compiles)
@quarantine pin"julia/base/env.jl:250 length" "Base walks the block of the process's variables; a module walks its own environment" Base.iterate @overlay METHOD_TABLE function Base.iterate(::Base.EnvDict, block::Tuple{Ptr{UInt16},Ptr{UInt16}} = (Ptr{UInt16}(0), Ptr{UInt16}(0)))::Union{Nothing,Tuple{Pair{String,String},Tuple{Ptr{UInt16},Ptr{UInt16}}}}
    local i = Int(UInt(block[1])) + 1
    return i <= length(module_environment) ? (module_environment[i], (Ptr{UInt16}(UInt(Base.compilerbarrier(:const, i))), block[2])) : nothing
end
else
@quarantine pin"julia/base/env.jl:250 length" "Base walks the C library's environ; a module walks its own environment" Base.iterate @overlay METHOD_TABLE Base.iterate(::Base.EnvDict, i = 0)::Union{Nothing,Tuple{Pair{String,String},Any}} =
    i < length(module_environment) ? (module_environment[i + 1], i + 1) : nothing
end

# Windows says its version by a call no page answers; everywhere else, a module among them, it is 0.0
@quarantine pin"julia/base/terminfo.jl:360 ttyhastruecolor" "Base on Windows asks the system for its version, to know a console's colors; a module runs on no Windows" Base.Sys.windows_version @overlay METHOD_TABLE Base.Sys.windows_version()::VersionNumber = v"0.0"

# The C library's texts of its error numbers, those of the machine that compiles, whose numbers Base.Libc's constants are.
@quarantine pin"julia/base/libc.jl:344 strerror" "strerror's table, read from the C library of the machine that compiles" Core.String const errno_texts = String[unsafe_string(ccall(:strerror, Cstring, (Int32,), e)) for e in 0:133]
@quarantine pin"julia/base/libc.jl:344 strerror" "strerror's text of a number it does not know, up to the number" Core.String const errno_unknown = String(chopsuffix(unsafe_string(ccall(:strerror, Cstring, (Int32,), 9999)), "9999"))

@quarantine pin"julia/base/libc.jl:344 strerror" "Base's strerror calls the C library's; a module holds its texts" Base.Libc.strerror @overlay METHOD_TABLE Base.Libc.strerror(e::Integer)::String =
    0 <= e < length(errno_texts) ? errno_texts[Int(e) + 1] : string(errno_unknown, e)
