module WasmTargetLoggingExt

using Base.Experimental: @overlay
using Logging
using WasmTarget

# In standalone WasmGC, Logging.with_logger executes the body directly without touching task-local dynamic logger state.
@overlay WasmTarget.EXT_METHOD_TABLE @inline function Logging.with_logger(f::F, logger::Logging.AbstractLogger) where {F}
    return f()
end

end # module WasmTargetLoggingExt
