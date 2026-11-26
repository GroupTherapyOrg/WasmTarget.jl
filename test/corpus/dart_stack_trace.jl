# dart's tests/language/stack_trace/, its behavior ported with native Julia as the answer (test/dart_tests.toml): an
# error thrown through a chain of calls and caught by its type, a try's result through catch and finally, a rethrow
# of a non-error value through a catch with and without the exception bound, and the caught object being the thrown
# one. Each dart test's checks of the stack trace itself (frame names, a non-null trace) are not ported: a WasmTarget
# module's trace is its host's, not Julia's backtrace.

# error_runtime_test.dart: an ArgumentError thrown four calls down, caught by its type, the try's last assignment the answer
@noinline _dst_er_throw(x::Int64)::Int64 = throw(ArgumentError("ArgumentError in func5"))
@noinline function _dst_er_func4(x::Int64, caught::Int64)::Int64
    local i = 0
    try
        i = 10
        _dst_er_throw(x)
    catch e
        e isa ArgumentError || rethrow()
        i = caught
    end
    return i
end
@noinline _dst_er_func3(x::Int64, caught::Int64)::Int64 = _dst_er_func4(x, caught)
@noinline _dst_er_func2(x::Int64, caught::Int64)::Int64 = _dst_er_func3(x, caught)
@noinline _dst_er_func1(x::Int64, caught::Int64)::Int64 = _dst_er_func2(x, caught)

# stack_trace_test.dart: Helper.f1, three trys over a throw, a catch that throws anew and a catch that rethrows, the
# last with a finally
struct _DstMyException
    message_::String
end
@noinline function _dst_func(x::Int64)::Int64
    local i = 0
    while i < 10
        i += 1
    end
    i > 0 && throw(_DstMyException("Exception Test for stack trace being printed"))
    return 10
end
@noinline function _dst_func1(x::Int64)::Int64
    try
        _dst_func(x)
    catch e
        e isa _DstMyException || rethrow()
        throw(_DstMyException("Exception Test for stack trace being printed"))
    end
    return 10
end
@noinline function _dst_func2(x::Int64)::Int64
    try
        _dst_func(x)
    catch e
        e isa _DstMyException || rethrow()
        rethrow()
    end
    return 10
end
function _dst_f1(x::Int64)::Int64
    local i = x
    try
        i = _dst_func(i)
        i = 10
    catch e
        e isa _DstMyException || rethrow()
        i = 50
    end
    try
        i = _dst_func1(i)
        i = 200
    catch e
        e isa _DstMyException || rethrow()
        i = 50
    end
    try
        i = _dst_func2(i)
        i = 200
    catch e
        e isa _DstMyException || rethrow()
        i = 50
    finally
        i = i + 800
    end
    return i
end

# stack_trace_test.dart: RethrowStacktraceTest, a String rethrown through a catch that binds it (config 0) and one
# that does not (config 1), reaching the outer catch as the same value
@noinline _dst_issue12940(x::Int64)::Int64 = throw("Progy")
@noinline function _dst_c(config::Int64)::Int64
    if config == 0
        try
            _dst_issue12940(config)
        catch e
            rethrow()
        end
    else
        try
            _dst_issue12940(config)
        catch
            rethrow()
        end
    end
    return 0
end
function _dst_rethrow_progy(config::Int64)::Int64
    try
        _dst_c(config)
    catch e
        return e isa String && (e::String) == "Progy" ? 1 : 2
    end
    return 3
end

# stacktrace_test.dart: the exception a catch receives is the one thrown
function _dst_caught_is_thrown(x::Int64)::Int64
    local ex = ErrorException(string("fail", x))
    try
        throw(ex)
    catch e
        return Int64(e === ex)
    end
    return 2
end

_g("dart_stack_trace", Any[
    ("error_runtime_helper1", (x::Int64) -> _dst_er_func1(x, Int64(100)), Int64(1)),
    ("error_runtime_helper2", (x::Int64) -> _dst_er_func1(x, Int64(200)), Int64(1)),
    ("stack_trace_helper_f1", (x::Int64) -> _dst_f1(x), Int64(1)),
    ("stack_trace_rethrow_bound", (x::Int64) -> _dst_rethrow_progy(x - 1), Int64(1)),
    ("stack_trace_rethrow_unbound", (x::Int64) -> _dst_rethrow_progy(x), Int64(1)),
    ("stacktrace_caught_is_thrown", (x::Int64) -> _dst_caught_is_thrown(x), Int64(1)),
])
