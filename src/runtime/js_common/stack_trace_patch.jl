# parity(sdk/lib/_internal/wasm/js_common/stack_trace_patch.dart): dart's JS patch of dart:core's StackTrace at
# the pin, its port a Julia method of the module Runtime (src/julia/parity.jl RUNTIME_FILES): the current stack
# trace, JavaScript's, held by the JS runtime's JavaScriptStack (src/runtime/js_common/js_helper.jl).

"""
The current stack trace, as the JS patch defines it (dart's `@patch @pragma("wasm:entry-point")
@pragma('wasm:never-inline') static StackTrace get current => JavaScriptStack.current()`): JavaScript's,
a JavaScriptStack. Never inlined, as dart's pragma says (Julia's @noinline), and kept in every JS-target
program's closed world (JS_ROOTS), as dart's entry-point pragma keeps it in the JS patch library dart
compiles a JS-target program with; a call of dart:core's declaration (StackTrace_get_current) is bound to it
there (KernelNodes.stackTraceCurrent).

dart compiles one patch library per target, so its two `StackTrace.current`s never meet; WasmTarget loads both
patches into the one module Runtime, so the standalone patch's port is `StackTrace_current` and this one takes
the naming rule's other admitted name for the symbol, `current`, as the two printToConsole ports take the rule's
two names (src/runtime/standalone/print_patch.jl).
"""
@parity "sdk/lib/_internal/wasm/js_common/stack_trace_patch.dart:13 StackTrace.current" @noinline current()::JavaScriptStack =
    JavaScriptStack_current()
