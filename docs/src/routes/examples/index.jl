# routes/examples/index.jl: every program of docs/programs that the build compiles, with a Run button.

() -> begin
    sections = Tuple{String,String}[("pendulum", "Train a neural network"); ("pictures", "Images"); [(e.file, e.title) for e in EXAMPLES]]
    body = Div(
        :class => "space-y-12",
        heading(
            "Examples", "Each program below is an ordinary Julia file. The first two draw. For the others choose a number and press Run: it is passed to ", code("main"), ".",
        ),
        Section(
            :class => "space-y-4",
            H2(:id => "pendulum", :class => "wt-h2", "Train a neural network"),
            prose(
                "Press Train and the network learns the force on a pendulum, here in the page. ", code("train_step"),
                " is compiled by Reactant: a Lux network inside a differential equation, with gradients by Enzyme. WasmMakie draws the plot.",
            ),
            PendulumExample(),
        ),
        Section(
            :class => "space-y-4",
            H2(:id => "pictures", :class => "wt-h2", "Images"),
            prose("ImageFiltering and ImageBinarization, from Images.jl, change the picture each time you press a button or move the slider."),
            PicturesExample(),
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
            " runs each one with several inputs and compares what it prints with native Julia. ", repo_file("docs/lower_pendulum.jl", "Another"),
            " compares 320 steps of the training with Reactant.",
        ),
    )
    return PageWithTOC(sections, body)
end
