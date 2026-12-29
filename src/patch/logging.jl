# Logging by overlay (julia/base/logging/logging.jl): the macros, the loggers and the scoped logger are Base's own. Two things are a
# module's. Base asks a logger through `invoke` with its arguments' own types, to keep a package's logger from invalidating compiled
# code; no code of a module is ever invalidated, so each is the plain call it stands for. And the logger a program starts with is the
# one Base's __init__ makes as Julia starts (julia/base/Base.jl:398), a ConsoleLogger that writes to stderr, which the module holds.

@quarantine pin"julia/base/logging/logging.jl:49 shouldlog" "Base's invoke of shouldlog with its arguments' own types is the call itself" Base.CoreLogging._invoked_shouldlog @overlay METHOD_TABLE Base.CoreLogging._invoked_shouldlog(logger, level, _module, group, id)::Bool =
    Base.CoreLogging.shouldlog(logger, level, _module, group, id)::Bool

@quarantine pin"julia/base/logging/logging.jl:86 _invoked_min_enabled_level" "Base's invoke of min_enabled_level with its argument's own type is the call itself" Base.CoreLogging._invoked_min_enabled_level @overlay METHOD_TABLE Base.CoreLogging._invoked_min_enabled_level(logger)::Base.CoreLogging.LogLevel =
    Base.CoreLogging.min_enabled_level(logger)::Base.CoreLogging.LogLevel

@quarantine pin"julia/base/logging/logging.jl:90 _invoked_catch_exceptions" "Base's invoke of catch_exceptions with its argument's own type is the call itself" Base.CoreLogging._invoked_catch_exceptions @overlay METHOD_TABLE Base.CoreLogging._invoked_catch_exceptions(logger)::Bool =
    Base.CoreLogging.catch_exceptions(logger)::Bool

# the program's global logger: what Base's __init__ sets as Julia starts, made as the program asks for it first
@quarantine pin"julia/base/logging/logging.jl:628 global_logger" "Base's global logger is the compiling session's; a module has its own, and starts with the one Julia does" Base.CoreLogging.LogState const program_logstate = Base.RefValue{Base.CoreLogging.LogState}()

@quarantine pin"julia/base/logging/logging.jl:628 global_logger" "the program's global logger, a ConsoleLogger as it starts (julia/base/Base.jl:398)" Base.CoreLogging.ConsoleLogger function program_logger()::Base.CoreLogging.LogState
    isassigned(program_logstate) || (program_logstate[] = Base.CoreLogging.LogState(Base.CoreLogging.ConsoleLogger()))
    return program_logstate[]
end

@quarantine pin"julia/base/logging/logging.jl:537 current_logstate" "Base falls back on the session's global logger, a module on its own" Base.CoreLogging.current_logstate @overlay METHOD_TABLE function Base.CoreLogging.current_logstate()::Base.CoreLogging.LogState
    local scoped = Base.ScopedValues.get(Base.CoreLogging.CURRENT_LOGSTATE)
    return scoped === nothing ? program_logger() : something(scoped)
end

@quarantine pin"julia/base/logging/logging.jl:626 global_logger" "Base's global logger is the session's; a module answers its own" Base.CoreLogging.global_logger @overlay METHOD_TABLE Base.CoreLogging.global_logger()::Base.CoreLogging.AbstractLogger =
    program_logger().logger

@quarantine pin"julia/base/logging/logging.jl:628 global_logger" "Base sets the session's global logger; a module sets its own" Base.CoreLogging.global_logger @overlay METHOD_TABLE function Base.CoreLogging.global_logger(logger::Base.CoreLogging.AbstractLogger)::Base.CoreLogging.AbstractLogger
    local previous = program_logger().logger
    program_logstate[] = Base.CoreLogging.LogState(logger)
    return previous
end

# Base hides the types of a record's values, as it hides the logger's: one body for every log statement, whose calls it finds as it
# runs. The body is Base's own with the types kept, so each statement's call of its logger is found as the program is compiled
@quarantine pin"julia/base/logging/logging.jl:431 handle_message_nothrow" "Base's body hides its arguments' types to spare Julia's compiler one body a statement; a module's calls are found by those types" Base.CoreLogging.handle_message_nothrow @overlay METHOD_TABLE function Base.CoreLogging.handle_message_nothrow(logger, level, msg, _module, group, id, file, line; kwargs...)::Any
    @inline
    local answer = try
        Base.CoreLogging.handle_message(logger, level, msg, _module, group, id, file, line; kwargs...)
    catch err
        Base.CoreLogging.logging_error(logger, level, _module, group, id, file, line, err, true)
    end
    # of any type to its caller, as the answer of Base's invokelatest is
    return Core.compilerbarrier(:type, answer)
end

# What failed as a record was made or written is named, with an ErrorException's own text, where Base shows the whole exception
# and its backtrace: the exception may be any the program throws, so to show it is to hold the printing of every one of them and
# of all they hold in each module that logs a line.
@quarantine pin"julia/base/logging/logging.jl:498 logging_error" "Base's body hides its arguments' types to spare Julia's compiler one body a statement, and shows any exception; a module's calls are found by those types, and the exception is named" Base.CoreLogging.logging_error @overlay METHOD_TABLE function Base.CoreLogging.logging_error(logger, level, _module, group, id, filepath, line, @nospecialize(err), real::Bool)::Nothing
    Base.CoreLogging._invoked_catch_exceptions(logger) || (real ? rethrow(err) : throw(err))
    local msg = string("Exception while generating log record in module ", _module, " at ", filepath, ":", line)
    local what = (err isa ErrorException ? string(err.msg) : string(nameof(typeof(err))))::String
    Base.CoreLogging.handle_message(logger, Base.CoreLogging.Error, msg, _module, :logevent_error, id, filepath, line; exception = Text(what))
    return nothing
end

# Where a record was made. Base gives the file's whole path, set right for where Julia is installed; the path is one of the machine
# that compiles, which is no use where the module runs, and tells whoever reads the module about that machine. A module's record names
# the file alone, found as the program is compiled so that the path is not in the module (src/julia/wasm_interpreter.jl
# abstract_call_known).
@quarantine pin"julia/base/path.jl:205 basename" "the last part of a source file's path, found as the program is compiled" Base.codeunit function source_file_name(path::String)::String
    local from = 0
    for i in 1:ncodeunits(path)
        local c = codeunit(path, i)
        (c == UInt8('/') || c == UInt8('\\')) && (from = i)
    end
    return String(codeunits(path)[from+1:end])
end

@quarantine pin"julia/base/methodshow.jl:130 fixup_stdlib_path" "Base sets the path right for where Julia is installed; a module names the file alone" Base.fixup_stdlib_path @overlay METHOD_TABLE Base.fixup_stdlib_path(path::String)::String = source_file_name(path)

@static if VERSION < v"1.14-"
@quarantine pin"julia/base/path.jl:531 contractuser" "Base writes the user's home folder as ~; a module has none" Base.contractuser @overlay METHOD_TABLE Base.contractuser(path::AbstractString)::AbstractString = path
else
@quarantine pin"julia/base/path.jl:531 contractuser" "Base writes the user's home folder as ~; a module has none" Base.contractuser @overlay METHOD_TABLE Base.contractuser(path::Union{String,SubString{String}})::String = path
end

# a backtrace may hold a place in Julia's interpreter, whose text shows the whole lowered body; no code of a module is interpreted
@quarantine pin"julia/base/errorshow.jl:1022 show" "Base shows an interpreter's place with its lowered body, which reaches Julia's compiler; a module's backtrace never holds one" Base.show @overlay METHOD_TABLE Base.show(io::IO, ip::Base.InterpreterIP)::Nothing =
    print(io, "Base.InterpreterIP in top-level CodeInfo for ", ip.mod, " at statement ", Int(ip.stmt))
