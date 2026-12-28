# routes/index.jl: the home page.

() -> Div(
    :class => "space-y-14",
    Section(
        :class => "grid grid-cols-1 lg:grid-cols-[minmax(250px,1.05fr)_minmax(0,1.95fr)] items-start gap-8 lg:gap-x-12 pt-1",
        Div(
            :class => "space-y-5 lg:pt-10",
            H1(
                :class => "wt-display text-3xl sm:text-[2.25rem] lg:text-[2.35rem] leading-[1.08]",
                "Julia programs that run in the browser",
            ),
            P(
                :class => "wt-lede text-[0.975rem] leading-relaxed",
                "WasmTarget compiles a Julia function to WebAssembly. A web page runs it without a server and without installing Julia.",
            ),
            Div(
                :class => "flex flex-wrap items-center gap-2.5",
                A(:href => docs_href("/getting-started/"), :class => "wt-btn wt-btn-accent", "Get started"),
                A(:href => docs_href("/examples/"), :class => "wt-btn", "More examples"),
            ),
        ),
        Div(:class => "min-w-0", Example("shapes")),
    ),
    Section(
        :class => "space-y-4",
        H2(:class => "wt-h2", "Where to go next"),
        points(
            (page("/getting-started/", "Getting started"), ": compile a function and put it in a page."),
            (page("/works/", "What works"), ": the parts of Julia you can use, each with the test that checks it."),
            (page("/examples/", "Examples"), ": tasks, dates, big numbers, matrices and Julia's own parser."),
            (page("/differences/", "Differences"), ": what is not the same as in native Julia."),
        ),
    ),
)
