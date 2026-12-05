# Layered juliac --trim overlays in `TRIM_METHOD_TABLE` (D58: active when `Config.trim_patches == true`,
# zero mutation of `Base`, zero `eval`/`delete_method`, zero world-age bumps).
# precedent(juliac: share/julia/juliac/juliac-trim-base.jl; gpucompiler: overlay method table).

@quarantine pin"julia/base/deprecated.jl:251 depwarn" "julia/share/julia/juliac/juliac-trim-base.jl:12 stubs depwarn in trimmed binaries; layered into TRIM_METHOD_TABLE without mutating Base" Base.depwarn @overlay TRIM_METHOD_TABLE @inline function Base.depwarn(@nospecialize(msg), @nospecialize(funcsym))::Nothing
    return nothing
end

@quarantine pin"julia/base/deprecated.jl:251 depwarn" "keyword-argument entry for juliac-trim-base.jl:12 depwarn in TRIM_METHOD_TABLE" Core.kwcall @overlay TRIM_METHOD_TABLE @inline function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.depwarn), @nospecialize(msg), @nospecialize(funcsym))::Nothing
    return nothing
end

@quarantine pin"julia/base/error.jl:247 _assert_tostring" "julia/base/error.jl:247 _assert_tostring wraps Base.string(msg) in a bootstrap compilerbarrier; in trimmed WasmGC call string(msg) directly so concrete @assert messages compile and match native Julia verbatim" Base._assert_tostring @overlay TRIM_METHOD_TABLE @inline function Base._assert_tostring(msg)::String
    return string(msg)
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

@static if VERSION < v"1.13-"
@quarantine pin"julia/base/strings/io.jl:32 print" "Base.print(io::IO, x) dispatches to Base.show(io, x::Type) which splits over Core.TypeofBottom and calls inferencebarrier; on Julia 1.12 trimmed WasmGC specialize on static Type{T} and write the type name directly" Base.print @overlay TRIM_METHOD_TABLE function Base.print(io::IO, ::Type{T})::Nothing where {T}
    if T isa DataType
        Base.show_type_name(io, T.name)
    elseif T === Union{}
        write(io, "Union{}")
    else
        write(io, "Type")
    end
    return nothing
end

@quarantine pin"julia/base/show.jl:968 show" "Base.show(io::IO, x::Type) uses inferencebarrier and dynamic type-alias lookup; on Julia 1.12 trimmed WasmGC specialize on static Type{T} and write the type name directly" Base.show @overlay TRIM_METHOD_TABLE function Base.show(io::IO, ::Type{T})::Nothing where {T}
    if T isa DataType
        Base.show_type_name(io, T.name)
    elseif T === Union{}
        write(io, "Union{}")
    else
        write(io, "Type")
    end
    return nothing
end
end

@quarantine pin"julia/base/path.jl:156 _splitdir_nodrive" "Base.Filesystem._splitdir_nodrive uses a PCRE Regex (pulling libpcre2-8, SpinLock, and GC foreign calls into basename/dirname/@logmsg); replace with pure-Julia byte scanning in trimmed WasmGC" Base.Filesystem._splitdir_nodrive @overlay TRIM_METHOD_TABLE function Base.Filesystem._splitdir_nodrive(a::String, b::String)::Tuple{String,String}
    local n = ncodeunits(b)
    local last_sep = 0
    local i = n
    while i >= 1
        local cu = codeunit(b, i)
        if cu === UInt8('/') || (Sys.iswindows() && cu === UInt8('\\'))
            last_sep = i
            break
        end
        i -= 1
    end
    last_sep == 0 && return (a, b)
    local j = last_sep
    while j >= 1
        local cu = codeunit(b, j)
        if cu === UInt8('/') || (Sys.iswindows() && cu === UInt8('\\'))
            j -= 1
        else
            break
        end
    end
    local c1_end = j
    local dir = c1_end == 0 ? string(a, Char(codeunit(b, last_sep))) : string(a, SubString(b, 1, prevind(b, c1_end + 1)))
    local tail = last_sep == n ? "" : String(SubString(b, last_sep + 1, prevind(b, n + 1)))
    return (dir, tail)
end

@quarantine pin"julia/base/logging/logging.jl:350 logmsg_code" "julia/base/logging/logging.jl:341 current_logger_for_env reads dynamic task-local/global logger state and pulls Core.invokelatest into @warn/@info/@debug/@logmsg (including runtime LogLevel in SciMLLogging._emit_log); in trimmed WasmGC return nothing unconditionally so all logging blocks fold away at inference time" Base.CoreLogging.current_logger_for_env @overlay TRIM_METHOD_TABLE @inline function Base.CoreLogging.current_logger_for_env(std_level::Base.CoreLogging.LogLevel, @nospecialize(group), @nospecialize(_module))::Nothing
    return nothing
end

@quarantine pin"julia/base/tuple.jl:463 _totuple" "Tuple(Iterators.repeated(x, n)) (e.g. ImageQualityIndexes._ssim_statistics with n = ndims(img)) falls back to dynamic _totuple producing Tuple{Vararg{T}}; unroll small constant n (0..4) via @constprop :aggressive so Tuple(repeated(x, ndims(A))) infers concrete NTuple{N,T}" Base.Tuple @overlay TRIM_METHOD_TABLE @inline function Base.Tuple(r::Base.Iterators.Take{Base.Iterators.Repeated{T}})::Tuple where {T}
    local n = r.n
    local x = r.xs.x
    n == 0 && return ()
    n == 1 && return (x,)
    n == 2 && return (x, x)
    n == 3 && return (x, x, x)
    n == 4 && return (x, x, x, x)
    return ntuple(_ -> x, n)
end

@quarantine pin"julia/base/strings/lazy.jl:80 String" "Base.LazyString holds an untyped parts::Tuple whose default String(l) calls Base.print(io, ::Any); in trimmed WasmGC format known scalar/String parts via concrete type-checks without dynamic dispatch so lazy error/log strings across Base and SciML compile cleanly" Base.String @overlay TRIM_METHOD_TABLE function Base.String(l::Base.LazyString)::String
    local io = IOBuffer()
    local parts = l.parts
    for i in 1:nfields(parts)
        local p = getfield(parts, i)
        if p isa String
            write(io, p)
        elseif p isa SubString{String}
            write(io, p)
        elseif p isa Bool
            write(io, p ? "true" : "false")
        elseif p isa Char
            print(io, p)
        elseif p isa Int64
            print(io, p)
        elseif p isa Int32
            print(io, Int64(p))
        elseif p isa Int16
            print(io, Int64(p))
        elseif p isa Int8
            print(io, Int64(p))
        elseif p isa Int128
            print(io, p)
        elseif p isa UInt64
            print(io, p)
        elseif p isa UInt32
            print(io, UInt64(p))
        elseif p isa UInt16
            print(io, UInt64(p))
        elseif p isa UInt8
            print(io, UInt64(p))
        elseif p isa UInt128
            print(io, p)
        elseif p isa Float64
            print(io, p)
        elseif p isa Float32
            print(io, p)
        elseif p isa Float16
            print(io, Float32(p))
        elseif p isa Symbol
            print(io, p)
        elseif p isa Nothing
            write(io, "nothing")
        elseif p isa Missing
            write(io, "missing")
        else
            write(io, "<val>")
        end
    end
    return String(take!(io))
end

@quarantine pin"julia/base/Base_compiler.jl:195 time_ns" "Base.time_ns calls ccall(:jl_hrtime) (host POSIX monotonic clock, e.g. Krylov.gmres! timemax checks); in trimmed standalone WasmGC with no host clock import return UInt64(0)" Base.time_ns @overlay TRIM_METHOD_TABLE function Base.time_ns()::UInt64
    return UInt64(0)
end

@quarantine pin"julia/base/boot.jl:753 unsafe_write" "Core.unsafe_write on CoreSTDOUT/CoreSTDERR calls ccall(:jl_uv_puts) (libuv stdout, pulled in by verbose Printf paths in solvers like Krylov.gmres!); in trimmed WasmGC without libuv return nb" Core.unsafe_write @overlay TRIM_METHOD_TABLE function Core.unsafe_write(::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, ::Ptr{UInt8}, nb::UInt)::UInt
    return nb
end

@quarantine pin"julia/base/boot.jl:755 unsafe_write" "Core.unsafe_write on CoreSTDOUT/CoreSTDERR (Int length overload) calls ccall(:jl_uv_puts); in trimmed WasmGC without libuv return nb" Core.unsafe_write @overlay TRIM_METHOD_TABLE function Core.unsafe_write(::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, ::Ptr{UInt8}, nb::Int)::Int
    return nb
end

@quarantine pin"julia/base/boot.jl:757 write" "Core.write on CoreSTDOUT/CoreSTDERR calls ccall(:jl_uv_putb); in trimmed WasmGC without libuv return 1" Core.write @overlay TRIM_METHOD_TABLE function Core.write(::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, ::UInt8)::Int
    return 1
end

@quarantine pin"julia/base/irrationals.jl:101 _irrational_to_float" "Base._irrational_to_float calls setprecision(BigFloat, 256) which constructs a ScopedValues HAMT and calls MPFR; in trimmed WasmGC return the exact precomputed IEEE-754 rounded Float64/Float32 constant for Base.MathConstants irrationals (pi, e, eulergamma, catalan, golden) matching native Base bit-for-bit" Base._irrational_to_float @consistent_overlay TRIM_METHOD_TABLE @inline function Base._irrational_to_float(::Type{T}, x::Union{Irrational{:π}, Irrational{:ℯ}, Irrational{:γ}, Irrational{:catalan}, Irrational{:φ}}, r::RoundingMode)::T where {T<:Union{Float32,Float64}}
    local up = (r === RoundUp || r === RoundFromZero)
    local down = (r === RoundDown || r === RoundToZero)
    if T === Float64
        if x === Base.MathConstants.π
            return up ? 3.1415926535897936 : 3.141592653589793
        elseif x === Base.MathConstants.ℯ
            return up ? 2.7182818284590455 : 2.718281828459045
        elseif x === Base.MathConstants.γ
            return down ? 0.5772156649015328 : 0.5772156649015329
        elseif x === Base.MathConstants.catalan
            return up ? 0.9159655941772191 : 0.915965594177219
        else
            return down ? 1.6180339887498947 : 1.618033988749895
        end
    else
        if x === Base.MathConstants.π
            return down ? 3.1415925f0 : 3.1415927f0
        elseif x === Base.MathConstants.ℯ
            return up ? 2.718282f0 : 2.7182817f0
        elseif x === Base.MathConstants.γ
            return down ? 0.5772156f0 : 0.5772157f0
        elseif x === Base.MathConstants.catalan
            return down ? 0.91596556f0 : 0.9159656f0
        else
            return down ? 1.6180339f0 : 1.618034f0
        end
    end
end
