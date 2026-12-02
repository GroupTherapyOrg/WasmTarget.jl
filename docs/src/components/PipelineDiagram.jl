# PipelineDiagram.jl - Single-level hairline-divided compilation pipeline diagram.

const _PIPELINE_STAGES = [
    (
        num = "01",
        name = "Julia Type Inference",
        sub = "Julia 1.12 / 1.13",
        detail = "Julia parses, expands macros, optimizes, and specializes your entry function natively.",
    ),
    (
        num = "02",
        name = "Closed-World Discovery",
        sub = "WasmTarget.METHOD_TABLE",
        detail = "Collects every reachable function and applies Wasm-only method overlays at a fixed world age.",
    ),
    (
        num = "03",
        name = "Static Verification",
        sub = "TrimVerifier",
        detail = "Checks that every call resolves statically and reports dynamic dispatch with source locations.",
    ),
    (
        num = "04",
        name = "Structured Control Flow",
        sub = "block / loop / try",
        detail = "Converts Julia basic blocks, loops, and try/catch regions into structured WebAssembly control flow.",
    ),
    (
        num = "05",
        name = "Checked Binary Encoder",
        sub = "Pure-Julia Encoder",
        detail = "Validates operand types and control stacks as each WebAssembly instruction is written to bytes.",
    ),
    (
        num = "06",
        name = "Binaryen wasm-opt",
        sub = "Browser / Node WasmGC",
        detail = "Runs Binaryen optimization passes to produce a compact, standalone .wasm module.",
    ),
]

function PipelineDiagram(; compact::Bool = false)
    return Div(
        :class => "wt-blueprint-panel overflow-hidden",
        Div(
            :class =>
                "flex flex-wrap items-center justify-between gap-2 px-5 py-3.5 border-b border-[var(--hairline)] bg-[var(--surface-2)]/60",
            Span(
                :class => "font-mono text-xs font-medium text-[var(--text)]",
                "Compilation Pipeline",
            ),
            Span(:class => "font-mono text-xs wt-muted", "Julia Function -> WasmGC .wasm"),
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
