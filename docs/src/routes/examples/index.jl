# routes/examples/index.jl: every program of docs/programs that the build compiles, with a Run button.

() -> begin
    sections = Tuple{String,String}[(e.file, e.title) for e in EXAMPLES]
    body = Div(
        :class => "space-y-12",
        heading(
            "Examples", "Each program below is an ordinary Julia file. Choose a number and press Run: it is passed to ", code("main"), ".",
        ),
        [
            Section(
                :class => "space-y-4",
                H2(:id => e.file, :class => "wt-h2", e.title),
                prose(e.about),
                Example(e.file),
            ) for e in EXAMPLES
        ]...,
        prose(
            "The files are in ", ext("https://github.com/GroupTherapyOrg/WasmTarget.jl/tree/main/docs/programs", "docs/programs"),
            ". When this site is built, ", repo_file("docs/checks/run.jl", "a check"),
            " runs each one with several inputs and compares what it prints with native Julia.",
        ),
    )
    return PageWithTOC(sections, body)
end
