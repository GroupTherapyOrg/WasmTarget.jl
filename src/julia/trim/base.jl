# Layered juliac --trim overlays in `TRIM_METHOD_TABLE` (D58: active when `Config.trim_patches == true`,
# zero mutation of `Base`, zero `eval`/`delete_method`, zero world-age bumps).
# precedent(juliac: share/julia/juliac/juliac-trim-base.jl; gpucompiler: overlay method table).

# Base's own body for a program run as Julia runs by default (--depwarn=no): a warning is made only where `force` asks for one. The
# caller it would name is read from the backtrace, which a module has none of (src/patch/show_errors.jl), so the record
# names none, and `maxlog` counts by the function's name
@quarantine pin"julia/base/deprecated.jl:251 depwarn" "Base's _depwarn reads JLOptions from libjulia and names its caller from the backtrace; a wasm module has neither, so its options are Julia's defaults and its caller unknown" Base.depwarn @overlay TRIM_METHOD_TABLE function Base.depwarn(msg, funcsym; force::Bool = false)::Nothing
    force || return nothing
    Base.CoreLogging.@logmsg(Base.CoreLogging.Warn, msg, _module = Core, _file = "", _line = -1, _id = (C_NULL, funcsym),
                             _group = :depwarn, maxlog = funcsym === nothing ? nothing : 1)
    return nothing
end

@static if VERSION >= v"1.14-"
# Julia 1.14 warns by it of a read of a `Type{X}` as the DataType it was
@quarantine pin"julia/base/deprecated.jl:251 depwarn" "Base asks libjulia whether a generated function is running, which none is in a module" Base.depwarn_if_not_pure @overlay TRIM_METHOD_TABLE Base.depwarn_if_not_pure(msg, funcsym)::Nothing = Base.depwarn(msg, funcsym)
end

@quarantine pin"julia/base/error.jl:247 _assert_tostring" "julia/base/error.jl:247 _assert_tostring wraps Base.string(msg) in a bootstrap compilerbarrier; in trimmed WasmGC call string(msg) directly so concrete @assert messages compile and match native Julia verbatim" Base._assert_tostring @overlay TRIM_METHOD_TABLE @inline function Base._assert_tostring(msg)::String
    return string(msg)
end

# sprint of show by a MIME type's name (src/patch/multimedia.jl), a matrix's elements each shown by sprint(show, "text/plain", x; ...) (julia/base/arrayshow.jl:108)
@quarantine pin"julia/base/strings/io.jl:110 sprint" "Base's sprint of show by a MIME type's name; a module holds the methods its types name, so the name written in the program is carried to them" Base.sprint @overlay TRIM_METHOD_TABLE function Base.sprint(::typeof(show), m::AbstractString, x; context = nothing, sizehint::Integer = 0)::String
    Base.@constprop :aggressive
    @inline
    return sprint(show, MIME(m), x; context, sizehint)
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

@quarantine pin"julia/base/show.jl:968 show" "julia/base/show.jl:968 show hides its type behind an inferencebarrier; the type inference knows is kept, so its text is a constant" Base.show @overlay TRIM_METHOD_TABLE function Base.show(io::IO, x::Type{T})::Nothing where {T}
    return Base._show_type(io, x)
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

# The clocks and the standard streams, from the host (src/julia/runtime/rtutils.jl JULIA_HOST_MODULE), in place of libuv
# and the OS: WasmCodegen.jl's src/trim/wasm-io.jl and src/foreigncall.jl (at 11757379), whose names, signatures and
# byte-at-a-time writes these are. A byte crosses as Julia writes it, so text split between two writes, or between two
# bytes of one character, reaches the host whole; the host decodes and shows it (js/julia.mjs)
@quarantine pin"julia/base/Base_compiler.jl:195 time_ns" "Base.time_ns is ccall(:jl_hrtime), the OS's monotonic clock; a wasm module reads its host's" Base.time_ns @overlay TRIM_METHOD_TABLE function Base.time_ns()::UInt64
    return ccall((:hrtime, "julia"), UInt64, ())
end

@quarantine pin"julia/base/libc.jl:295 time" "Base.time is ccall(:jl_clock_now), the OS's time of day; a wasm module reads its host's" Base.Libc.time @overlay TRIM_METHOD_TABLE function Base.Libc.time()::Float64
    return ccall((:clock_now, "julia"), Float64, ())
end

@quarantine pin"julia/base/libc.jl:187 TimeVal" "Base's TimeVal is ccall(:jl_gettimeofday), the OS's time of day; a wasm module reads its host's" Base.Libc.TimeVal @overlay TRIM_METHOD_TABLE function Base.Libc.TimeVal()::Base.Libc.TimeVal
    local microseconds = round(Int64, Base.Libc.time() * 1.0e6)
    return Base.Libc.TimeVal(fld(microseconds, 1_000_000), mod(microseconds, 1_000_000))
end

# How far the host's local time is ahead of UTC at a moment, in seconds, as dart's DateTime asks it
# (sdk/lib/_internal/wasm/standalone/date_patch_patch.dart:25 _timeZoneOffsetInSecondsForClampedSeconds), the moment held to
# those JavaScript's Date can name
@quarantine pin"sdk/lib/_internal/wasm/standalone/embedder.dart:406 timeZoneOffsetInSecondsForClampedSeconds" "C's localtime reads the OS's time zone; a wasm module asks its host, by dart's import" Base.clamp function _local_offset(seconds::Int64)::Int64
    return Int64(ccall((:timeZoneOffsetInSecondsForClampedSeconds, "dart"), Int32, (Int64,), clamp(seconds, -8_640_000_000_000, 8_640_000_000_000)))
end
# C's localtime_r: the calendar's arithmetic is musl's __secs_to_tm (src/time/__secs_to_tm.c), over the 400-year cycle that starts
# on 1 March 2000, its months from March. The host tells how far local time is from UTC and not whether that is daylight saving: it is
# where the year's January or July is less far
@quarantine pin"julia/base/libc.jl:237 strftime" "the TmStruct of a time, by which strftime takes it apart (its method is in the type's own body, :220), is ccall(:localtime_r), the OS's calendar and time zone; a wasm module computes the one and asks its host for the other" Base.Libc.TmStruct @overlay TRIM_METHOD_TABLE function Base.Libc.TmStruct(t::Real)::Base.Libc.TmStruct
    local utc = Int64(floor(t))
    local offset = _local_offset(utc)
    local days, second = fldmod(utc + offset, 86400)
    local cycles, day = fldmod(days - 11017, 146097)
    local century = min(day ÷ 36524, 3)
    day -= century * 36524
    local fours = min(day ÷ 1461, 24)
    day -= fours * 1461
    local years = min(day ÷ 365, 3)
    day -= years * 365
    local leap = years == 0 && (fours != 0 || century == 0)
    local yday = day + 59 + leap
    yday >= 365 + leap && (yday -= 365 + leap)
    local year = years + 4fours + 100century + 400cycles + 100
    local month = 0
    for n in (31, 30, 31, 30, 31, 31, 30, 31, 30, 31, 31)
        day < n && break
        day -= n
        month += 1
    end
    month += 2
    month >= 12 && (month -= 12; year += 1)
    local january = utc - yday * 86400
    return Base.Libc.TmStruct(second % 60, second ÷ 60 % 60, second ÷ 3600, day + 1, month, year, mod(days + 4, 7), yday,
        offset > min(_local_offset(january), _local_offset(january + 181 * 86400)))
end

@quarantine pin"julia/base/boot.jl:750 io_pointer" "io_pointer names libuv's stream of standard output or standard error; a wasm module's host names it by its file descriptor, 1 or 2" Core.CoreSTDOUT @inline _core_fd(io::Union{Core.CoreSTDERR, Core.CoreSTDOUT})::Int32 =
    io isa Core.CoreSTDOUT ? Int32(1) : Int32(2)

@quarantine pin"julia/base/boot.jl:757 write" "Core.write of a byte to standard output or standard error calls ccall(:jl_uv_putb) (libuv); a wasm module writes it through its host" Core.write @overlay TRIM_METHOD_TABLE function Core.write(io::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, x::UInt8)::Int
    ccall((:write_byte, "julia"), Cvoid, (Int32, Int32), _core_fd(io), Int32(x))
    return 1
end

@quarantine pin"julia/base/boot.jl:753 unsafe_write" "Core.unsafe_write to standard output or standard error calls ccall(:jl_uv_puts) (libuv); a wasm module writes each byte through its host" Core.unsafe_write @overlay TRIM_METHOD_TABLE function Core.unsafe_write(io::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, x::Ptr{UInt8}, nb::UInt)::UInt
    for i in 1:(nb % Int)
        Core.write(io, unsafe_load(x, i))
    end
    return nb
end

@quarantine pin"julia/base/boot.jl:755 unsafe_write" "Core.unsafe_write to standard output or standard error (its Int length method) calls ccall(:jl_uv_puts) (libuv); a wasm module writes each byte through its host" Core.unsafe_write @overlay TRIM_METHOD_TABLE function Core.unsafe_write(io::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, x::Ptr{UInt8}, nb::Int)::Int
    Core.unsafe_write(io, x, nb % UInt)
    return nb
end

@quarantine pin"julia/base/io.jl:884 write" "Base's write of a Symbol passes its jl_symbol_name pointer to unsafe_write; WasmGC writes its name's String, as src/patch/io.jl does into a buffer" Base.write @overlay TRIM_METHOD_TABLE function Base.write(io::Union{Core.CoreSTDERR, Core.CoreSTDOUT}, s::Symbol)::Int
    return write(io, wasm_symbol_name(s))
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
