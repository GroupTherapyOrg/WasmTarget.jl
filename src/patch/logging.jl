# Base.CoreLogging dead-code folding overlays for standalone closed-world WasmGC:
# Base's @debug/@info/@warn/@error macros call Base.CoreLogging.current_logger_for_env(std_level, group, _module)
# and when the result is not nothing dispatch through Core.invokelatest(shouldlog, ...) and handle_message_nothrow
# (julia/base/logging/logging.jl:341, :409-424). Folding constant log levels (every standard @debug/@info/@warn/@error
# level) to nothing eliminates the entire logging block and all Core.invokelatest calls at inference time, while an
# unknown ::LogLevel still infers Union{Nothing, Base.CoreLogging.AbstractLogger} matching native Julia.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

@quarantine pin"julia/base/logging/logging.jl:350 logmsg_code" "julia/base/logging/logging.jl:341 current_logger_for_env reads dynamic task-local/global logger state and pulls Core.invokelatest into every @warn/@info/@debug; in standalone WasmGC fold constant log levels to nothing so logging macros become dead code at inference time" Base.CoreLogging.current_logger_for_env @overlay METHOD_TABLE @inline function Base.CoreLogging.current_logger_for_env(std_level::Base.CoreLogging.LogLevel, @nospecialize(group), @nospecialize(_module))::Union{Nothing, Base.CoreLogging.AbstractLogger}
    if std_level.level == typemax(Int32)
        return Base.CoreLogging.current_logstate().logger
    end
    return nothing
end

@quarantine pin"julia/base/logging/logging.jl:49 shouldlog" "julia/base/logging/logging.jl:77 _invoked_shouldlog dynamically invokes shouldlog; in standalone WasmGC logging is disabled so return false" Base.CoreLogging._invoked_shouldlog @overlay METHOD_TABLE @inline function Base.CoreLogging._invoked_shouldlog(@nospecialize(logger), @nospecialize(level), @nospecialize(_module), @nospecialize(group), @nospecialize(id))::Bool
    return false
end

@quarantine pin"julia/base/logging/logging.jl:86 _invoked_min_enabled_level" "julia/base/logging/logging.jl:86 _invoked_min_enabled_level dynamically invokes min_enabled_level; in standalone WasmGC return AboveMaxLevel" Base.CoreLogging._invoked_min_enabled_level @overlay METHOD_TABLE @inline function Base.CoreLogging._invoked_min_enabled_level(@nospecialize(logger))::Base.CoreLogging.LogLevel
    return Base.CoreLogging.AboveMaxLevel
end

@quarantine pin"julia/base/logging/logging.jl:498 logging_error" "julia/base/logging/logging.jl:498 logging_error invokes catch_exceptions and prints to stderr via Core.invokelatest; in standalone WasmGC logging is disabled" Base.CoreLogging.logging_error @overlay METHOD_TABLE @inline function Base.CoreLogging.logging_error(@nospecialize(logger), @nospecialize(level), @nospecialize(_module), @nospecialize(group), @nospecialize(id), @nospecialize(filepath), @nospecialize(line), @nospecialize(err), catch_exc::Bool)::Nothing
    return nothing
end

@quarantine pin"julia/base/atomics.jl:123 atomic_cas!" "julia/base/atomics.jl getindex(::Threads.Atomic{Int32}) uses llvmcall load atomic (used by CoreLogging._min_enabled_level[]); WasmGC is single-threaded so read the struct field directly" Base.getindex @consistent_overlay METHOD_TABLE @inline function Base.getindex(x::Base.Threads.Atomic{Int32})::Int32
    return getfield(x, :value)::Int32
end

@quarantine pin"julia/base/atomics.jl:123 atomic_cas!" "julia/base/atomics.jl getindex(::Threads.Atomic{Int64}) uses llvmcall load atomic; WasmGC is single-threaded so read the struct field directly" Base.getindex @consistent_overlay METHOD_TABLE @inline function Base.getindex(x::Base.Threads.Atomic{Int64})::Int64
    return getfield(x, :value)::Int64
end

@quarantine pin"julia/base/atomics.jl:123 atomic_cas!" "julia/base/atomics.jl getindex(::Threads.Atomic{Bool}) uses llvmcall load atomic; WasmGC is single-threaded so read the struct field directly" Base.getindex @consistent_overlay METHOD_TABLE @inline function Base.getindex(x::Base.Threads.Atomic{Bool})::Bool
    return getfield(x, :value)::Bool
end
