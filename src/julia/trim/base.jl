# Layered juliac --trim overlays in `TRIM_METHOD_TABLE` (D58: active when `Config.trim_patches == true`,
# zero mutation of `Base`, zero `eval`/`delete_method`, zero world-age bumps).
# precedent(juliac: share/julia/juliac/juliac-trim-base.jl; gpucompiler: overlay method table).

@quarantine pin"julia/base/deprecated.jl:251 depwarn" "julia/share/julia/juliac/juliac-trim-base.jl:12 stubs depwarn in trimmed binaries; layered into TRIM_METHOD_TABLE without mutating Base" Base.depwarn @overlay TRIM_METHOD_TABLE @inline function Base.depwarn(@nospecialize(msg), @nospecialize(funcsym))::Nothing
    return nothing
end

@quarantine pin"julia/base/deprecated.jl:251 depwarn" "keyword-argument entry for juliac-trim-base.jl:12 depwarn in TRIM_METHOD_TABLE" Core.kwcall @overlay TRIM_METHOD_TABLE @inline function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.depwarn), @nospecialize(msg), @nospecialize(funcsym))::Nothing
    return nothing
end

@quarantine pin"julia/base/error.jl:247 _assert_tostring" "julia/share/julia/juliac/juliac-trim-base.jl:13 stubs _assert_tostring so @assert messages stay static and compact in trimmed WasmGC" Base._assert_tostring @overlay TRIM_METHOD_TABLE @inline function Base._assert_tostring(@nospecialize(msg))::String
    return ""
end

@quarantine pin"julia/base/strings/io.jl:110 sprint" "julia/share/julia/juliac/juliac-trim-base.jl:22 specializes Base.sprint on F and Vararg{Any,N} so Core._apply_iterate stays concrete under trim verification (needed by unescape_string / TOML.parse)" Base.sprint @consistent_overlay TRIM_METHOD_TABLE function Base.sprint(f::F, args::Vararg{Any,N})::String where {F,N}
    local s = IOBuffer()
    f(s, args...)
    return String(Base._unsafe_take!(s))
end

@quarantine pin"julia/base/strings/io.jl:110 sprint" "keyword-argument entry for juliac-trim-base.jl:22 Base.sprint specializing F and Vararg{Any,N}" Core.kwcall @consistent_overlay TRIM_METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.sprint), f::F, args::Vararg{Any,N})::String where {F,N}
    local sizehint = haskey(kwargs, :sizehint) ? Int(kwargs[:sizehint]) : 0
    local context = haskey(kwargs, :context) ? kwargs[:context] : nothing
    local s = IOBuffer(; sizehint = sizehint)
    if context isa Tuple
        f(IOContext(s, context...), args...)
    elseif context !== nothing
        f(IOContext(s, context), args...)
    else
        f(s, args...)
    end
    return String(Base._unsafe_take!(s))
end

@quarantine pin"julia/base/show.jl:1071 show_type_name" "julia/share/julia/juliac/juliac-trim-base.jl:42 prints T.name.name directly without pulling in is_global_function, check_world_bounded, or DataType.name host C pointers (fixes show_vector error paths in Statistics.median)" Base.show_type_name @overlay TRIM_METHOD_TABLE function Base.show_type_name(io::IO, tn::Core.TypeName)::Nothing
    print(io, tn.name)
    return nothing
end

@quarantine pin"julia/base/sort.jl:186 searchsortedfirst" "julia/share/julia/juliac/juliac-trim-base.jl:141 specializes searchsortedfirst kwargs on lt::LT and by::BY for LinearAlgebra SVD and custom comparators" Core.kwcall @consistent_overlay TRIM_METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.Sort.searchsortedfirst), v::AbstractVector, x)::Int
    local lt = haskey(kwargs, :lt) ? kwargs[:lt] : isless
    local by = haskey(kwargs, :by) ? kwargs[:by] : identity
    local rev = haskey(kwargs, :rev) ? kwargs[:rev] : nothing
    local order = haskey(kwargs, :order) ? kwargs[:order] : Base.Sort.Forward
    return Int(Base.Sort.searchsortedfirst(v, x, Base.Sort.ord(lt, by, rev, order)))
end

@quarantine pin"julia/base/sort.jl:205 searchsortedlast" "julia/share/julia/juliac/juliac-trim-base.jl:141 specializes searchsortedlast kwargs on lt::LT and by::BY" Core.kwcall @consistent_overlay TRIM_METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.Sort.searchsortedlast), v::AbstractVector, x)::Int
    local lt = haskey(kwargs, :lt) ? kwargs[:lt] : isless
    local by = haskey(kwargs, :by) ? kwargs[:by] : identity
    local rev = haskey(kwargs, :rev) ? kwargs[:rev] : nothing
    local order = haskey(kwargs, :order) ? kwargs[:order] : Base.Sort.Forward
    return Int(Base.Sort.searchsortedlast(v, x, Base.Sort.ord(lt, by, rev, order)))
end

@quarantine pin"julia/base/sort.jl:88 issorted" "julia/share/julia/juliac/juliac-trim-base.jl:174 specializes issorted kwargs on lt::LT and by::BY" Core.kwcall @consistent_overlay TRIM_METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.Sort.issorted), itr)::Bool
    local lt = haskey(kwargs, :lt) ? kwargs[:lt] : isless
    local by = haskey(kwargs, :by) ? kwargs[:by] : identity
    local rev = haskey(kwargs, :rev) ? kwargs[:rev] : nothing
    local order = haskey(kwargs, :order) ? kwargs[:order] : Base.Sort.Forward
    return Bool(Base.Sort.issorted(itr, Base.Sort.ord(lt, by, rev, order)))
end

@quarantine pin"julia/base/Base.jl:368 __init__" "julia/share/julia/juliac/juliac-trim-base.jl:14 stubs reinit_stdio in trimmed WasmGC" Base.reinit_stdio @overlay TRIM_METHOD_TABLE @inline function Base.reinit_stdio()::Nothing
    return nothing
end

@quarantine pin"julia/base/Base.jl:368 __init__" "julia/share/julia/juliac/juliac-trim-base.jl:18 stubs disable_library_threading in single-threaded WasmGC" Base.disable_library_threading @overlay TRIM_METHOD_TABLE @inline function Base.disable_library_threading()::Nothing
    return nothing
end

@quarantine pin"julia/base/Base.jl:368 __init__" "julia/share/julia/juliac/juliac-trim-base.jl:19 stubs start_profile_listener in trimmed WasmGC" Base.start_profile_listener @overlay TRIM_METHOD_TABLE @inline function Base.start_profile_listener()::Nothing
    return nothing
end

@quarantine pin"julia/base/strings/io.jl:32 print" "Base.print(io::IO, x) dispatches to Base.show(io, x::Type) which splits over Core.TypeofBottom and calls inferencebarrier; in trimmed WasmGC write the type name directly" Base.print @overlay TRIM_METHOD_TABLE function Base.print(io::IO, @nospecialize(x::Type))::Nothing
    if x isa DataType
        Base.show_type_name(io, x.name)
    elseif x === Union{}
        write(io, "Union{}")
    else
        write(io, "Type")
    end
    return nothing
end

@quarantine pin"julia/base/show.jl:968 show" "Base.show(io::IO, x::Type) uses inferencebarrier and dynamic type-alias lookup; in trimmed WasmGC write the type name directly" Base.show @overlay TRIM_METHOD_TABLE function Base.show(io::IO, @nospecialize(x::Type))::Nothing
    if x isa DataType
        Base.show_type_name(io, x.name)
    elseif x === Union{}
        write(io, "Union{}")
    else
        write(io, "Type")
    end
    return nothing
end
