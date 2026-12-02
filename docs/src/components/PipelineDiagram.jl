# PipelineDiagram.jl - Single-level hairline-divided compilation pipeline diagram.

const _PIPELINE_STAGES = [
    (
        num = "01",
        name = "Typed IR",
        sub = "Julia 1.12 / 1.13",
        detail = "Parsing, macros, SSA optimization, and specialization run natively inside Julia.",
    ),
    (
        num = "02",
        name = "WasmInterpreter",
        sub = "Closed World + Overlays",
        detail = "Walks reachable MethodInstances over WasmTarget.METHOD_TABLE at a pinned world age.",
    ),
    (
        num = "03",
        name = "TrimVerifier",
        sub = "ClosedWorld Typestate",
        detail = "Verifies static dispatch and rejects dynamic paths with located OutsideSubset errors.",
    ),
    (
        num = "04",
        name = "NIR & Stackifier",
        sub = "Structured CFG",
        detail = "Lowers Julia basic blocks to Wasm block, loop, br, and try/catch constructs.",
    ),
    (
        num = "05",
        name = "WasmBuilder",
        sub = "Valid by Construction",
        detail = "Checks operand and control stacks at every emission into immutable ModuleBytes.",
    ),
    (
        num = "06",
        name = "Binaryen wasm-opt",
        sub = "Browser / Node WasmGC",
        detail = "Runs Binaryen_jll optimization passes to emit compact standalone .wasm modules.",
    ),
]

function PipelineDiagram(; compact::Bool = false)
    return Div(
        :class => "wt-blueprint-panel overflow-hidden",
        Div(
            :class =>
                "flex flex-wrap items-center justify-between gap-2 px-5 py-3.5 border-b border-[var(--hairline)] bg-[var(--surface-2)]/60",
            Span(
                :class =>
                    "font-mono text-xs font-medium text-[var(--text)]",
                "Compilation Pipeline",
            ),
            Span(:class => "font-mono text-xs wt-muted", "Julia Typed IR -> WasmGC .wasm"),
        ),
        Div(
            :class =>
                "grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 bg-[var(--hairline)] gap-px",
            [
                Div(
                    :class => "bg-[var(--surface)] p-5 space-y-1.5",
                    Div(
                        :class => "flex items-center justify-between gap-2",
                        Span(:class => "wt-step-num", s.num),
                        Span(:class => "font-mono text-[11px] wt-muted", s.sub),
                    ),
                    P(:class => "font-semibold text-[15px] text-[var(--text)] m-0", s.name),
                    compact ? Span(:class => "hidden", "") :
                    P(:class => "text-[13px] wt-body m-0 leading-relaxed", s.detail),
                )
                for s in _PIPELINE_STAGES
            ]...,
        ),
    )
end
