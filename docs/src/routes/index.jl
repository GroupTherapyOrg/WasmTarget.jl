# routes/index.jl: the home page.

() -> Div(
    :class => "space-y-14",
    Section(
        :class => "space-y-9",
        Div(
            :class => "text-center max-w-3xl mx-auto space-y-5",
            H1(
                :class => "wt-display text-[2.1rem] sm:text-[3rem] leading-[1.06] text-balance",
                "Julia programs that run in the browser",
            ),
            P(
                :class => "wt-lede text-[1.05rem] leading-relaxed max-w-xl mx-auto text-balance",
                "WasmTarget compiles Julia to WebAssembly. No server, and no Julia to install.",
            ),
            Div(
                :class => "flex flex-wrap items-center justify-center gap-2.5",
                A(:href => docs_href("/getting-started/"), :class => "wt-btn wt-btn-accent", "Get started"),
                A(:href => docs_href("/playground/"), :class => "wt-btn", "Try Julia here"),
                A(:href => docs_href("/examples/"), :class => "wt-btn", "More examples"),
            ),
        ),
        Div(
            :class => "space-y-3",
            PendulumHero(),
            P(
                :class => "text-sm wt-muted text-center",
                "This is running in your browser: a neural network learns the force on a pendulum. Reactant compiles the training step and WasmMakie draws the plot.",
            ),
        ),
    ),
    Section(
        :class => "space-y-4",
        H2(:class => "wt-h2", "Where to go next"),
        points(
            (page("/getting-started/", "Getting started"), ": compile a function and put it in a page."),
            (page("/playground/", "Playground"), ": Julia's own prompt in the page, a preview in development."),
            (page("/works/", "What works"), ": the parts of Julia you can use, each with the test that checks it."),
            (page("/examples/", "Examples"), ": tasks, dates, big numbers, matrices and Julia's own parser."),
            (page("/differences/", "Differences"), ": what is not the same as in native Julia."),
        ),
    ),
)
