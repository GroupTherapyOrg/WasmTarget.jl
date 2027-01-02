# routes/gpu/index.jl: kernels of Julia on the GPU of the page's visitor: where the work is, a race with the processor, and the demos.

() -> begin
    lily = isfile(joinpath(GPU_FILES, "waterlily.wasm"))     # (left out of the page until its module is made)
    path = GpuPath(
        ("Works now", "Your own GPU functions", ("You write them with KernelAbstractions.jl, and WasmTarget compiles them. Every demo here is made this way.",)),
        ("In progress", "GPU arrays", ("Things like ", code("a .+ b"), ", ", code("sum(a)"), " and ", code("sort(a)"), " without writing a GPU function yourself.",)),
        ("Next", "The first release", ("It comes with WasmTarget 0.9.7. The playground gets the GPU too, so you can write a GPU function in the page and run it.",)),
        ("After that", "More of Julia's GPU packages", (lily ? "WaterLily.jl already runs, above. Oceananigans.jl, which simulates oceans, is the next one to try." : "WaterLily.jl, which simulates fluids, comes first. Oceananigans.jl, which simulates oceans, is next.",)),
    )
    sections = Tuple{String,String}[(lily ? [("waterlily", "WaterLily.jl")] : [])..., ("path", "Where it is going"), ("two-ways", "Ahead of time or in the playground"), ("race", "CPU and GPU, side by side"), ("galaxy", "Two galaxies"), ("fluid", "A fluid"), ("swarm", "A million particles"), ("light", "Glass, metal and light"), ("use", "In your own code")]
    body = Div(
        :class => "space-y-12", Symbol("data-gpu-files") => docs_href("/gpu-files/"),
        Div(
            :class => "space-y-3",
            Div(:class => "flex flex-wrap items-center gap-3", H1(:class => "wt-display text-3xl sm:text-4xl", "GPU"), Span(:class => "wt-dev", "In development")),
            P(:class => "wt-lede", "Write Julia, and it runs on the GPU of whoever opens your page. They install nothing."),
        ),
        (lily ? (
        section(
            "waterlily", "WaterLily.jl",
            prose(ext("https://github.com/WaterLily-jl/WaterLily.jl", "WaterLily.jl"), " is a Julia package that simulates fluids. Here its solver runs on your GPU. Water flows past a circle and breaks into swirls: blue ones turn one way, orange ones the other. Drag to move the circle."),
            GpuExample("waterlily"; size = 250, reads = true, about = "WaterLily.jl on the GPU", controls = (("Speed", "1", "10", "1", "4", false), ("Color", "1", "20", "1", "8", false)), code = gpu_code("waterlily", "using WaterLily", "WaterLily.workgroup(")),
            prose("We also compiled the same simulation for the CPU. The more cells it has, the more the GPU helps:"),
            Div(
                :class => "wt-table-wrap",
                Table(
                    :class => "wt-table",
                    Thead(Tr(Th("Cells"), Th("Browser"), Th("One step on the CPU"), Th("One step on the GPU"), Th(""))),
                    Tbody(
                        Tr(Td("25,000"), Td("Chromium"), Td("4.4 ms"), Td("1.2 ms"), Td("GPU 3.8 times faster")),
                        Tr(Td(""), Td("Firefox"), Td("7.6 ms"), Td("1.6 ms"), Td("GPU 4.6 times faster")),
                        Tr(Td("98,000 (shown above)"), Td("Chromium"), Td("18 ms"), Td("2.6 ms"), Td("GPU 6.8 times faster")),
                        Tr(Td(""), Td("Firefox"), Td("28 ms"), Td("3.0 ms"), Td("GPU 9.4 times faster")),
                        Tr(Td("393,000"), Td("Chromium"), Td("73 ms"), Td("9.1 ms"), Td("GPU 8 times faster")),
                        Tr(Td(""), Td("Firefox"), Td("113 ms"), Td("8.8 ms"), Td("GPU 13 times faster")),
                    ),
                ),
            ),
            P(:class => "wt-race-about", "Timed on an Apple M4, with the circle still. The CPU side uses one thread, and both sides use the same solver settings. Three functions of WaterLily are rewritten for the page: one so that it can be compiled ahead of time, and two so that the page rarely has to wait for a number from the GPU. The length of a time step is set once per picture."),
        ),) : ())...,
        section(
            "path", "Where it is going",
            prose("WasmTarget compiles Julia to run in a browser. Until now that meant the CPU. Now it can use the GPU as well, straight from Julia, with no server. Your data stays on the GPU until you ask for it."),
            path,
        ),
        section(
            "two-ways", "Ahead of time or in the playground",
            prose("There are two ways to run Julia in a page. Your GPU code is the same in both."),
            Div(
                :class => "wt-table-wrap",
                Table(
                    :class => "wt-table",
                    Thead(Tr(Th(""), Th("Ahead of time"), Th("In the playground"))),
                    Tbody(
                        Tr(Td("What you do"), Td("Compile a program on your computer and publish the file"), Td("Type Julia in the page")),
                        Tr(Td("What a visitor downloads"), Td("Your program. The demos here take 0.1 to 0.9 MB, compressed"), Td("Julia itself, and the packages you load")),
                        Tr(Td("When your code is compiled"), Td("Before you publish"), Td("In the page, the first time it runs")),
                        Tr(Td("Speed on the GPU"), Td("Full speed"), Td("Meant to be the same: the GPU gets the same code")),
                        Tr(Td("Good for"), Td("An app or a figure for readers"), Td("Trying things, teaching")),
                        Tr(Td("Today"), Td("Works: every demo on this page"), Td("Not yet. It is the next step")),
                    ),
                ),
            ),
        ),
        section(
            "race", "CPU and GPU, side by side",
            prose("The same simulation twice: two chemicals spread and react, and patterns grow. Both sides start together and run as fast as they can. Draw on either picture to add more."),
            GpuRace(),
        ),
        section(
            "galaxy", "Two galaxies",
            prose("Every star pulls on every other star. With 8,192 stars, that is 67 million pulls in every step. Drag to turn the view."),
            GpuExample("galaxy"; size = 8192, controls = (("Steps", "0", "4", "1", "1", false), ("Speed", "0.1", "1.5", "0.1", "0.5", false), ("Zoom", "0.4", "3", "0.1", "1", false)), buttons = (("Start again", "1,0.5,1"),), code = gpu_code("galaxy", "@kernel function pull!", "@kernel function move!")),
        ),
        section(
            "fluid", "A fluid",
            prose("Stir it with the mouse. The colors are carried along by the flow."),
            GpuExample("fluid"; controls = (("Accuracy", "2", "60", "2", "30", false), ("Swirl", "0", "1", "0.05", "0.25", false), ("Color stays", "0.97", "1", "0.001", "0.992", false)), buttons = (("Start again", "30,0.25,0.992"),), code = gpu_code("fluid", "@kernel function carry!", "@kernel function swirl!")),
        ),
        section(
            "swarm", "A million particles",
            prose("One million particles drift in a flow, and each one adds a little light to the picture. Press and hold to pull them in."),
            GpuExample("swarm"; size = 1000000, controls = (("Speed", "0.1", "3", "0.1", "1", false), ("Detail", "2", "16", "0.5", "7", false), ("Light", "0.2", "3", "0.1", "1", false)), buttons = (("Start again", "1,7,1"),), code = gpu_code("swarm", "@kernel function drift!", "@kernel function glow!")),
        ),
        section(
            "light", "Glass, metal and light",
            prose("The GPU follows rays of light as they bounce off walls and metal and bend through glass. The picture starts grainy and gets cleaner as more rays arrive. Drag to look around."),
            GpuExample("tracer"; size = 24, fixed = ("2",), controls = (("Bounces", "1", "8", "1", "6", true), ("Distance", "3", "14", "0.5", "7", true)), code = gpu_code("tracer", "@kernel function trace!", "@kernel function print!")),
        ),
        section(
            "use", "In your own code",
            prose("A function that runs on the GPU is called a kernel. It is written once per element, and the GPU runs it for many elements at once. The same kernel works on a desktop GPU with CUDA.jl, AMDGPU.jl or Metal.jl. In a page, use ", code("WebGPUBackend()"), " and ", code("WebGPUArray"), "."),
            CodeBlock("using KernelAbstractions\n\n@kernel function saxpy!(y, a, @Const(x))\n    i = @index(Global)\n    @inbounds y[i] = a * x[i] + y[i]\nend\n\nfunction main(n)\n    x = WebGPUArray(rand(Float32, n))     # lives on the GPU\n    y = WebGPUArray(ones(Float32, n))\n    saxpy!(WebGPUBackend())(y, 2f0, x; ndrange = n)\n    return sum(y)                         # one number comes back\nend"),
            points(
                "Use Float32. Browsers have no Float64 on the GPU, so a kernel that needs it is refused when you compile, and the message names the line.",
                "Keep your data on the GPU. Copying an array back is slow, so copy only what you need.",
                "Use the GPU for big jobs. For a few thousand numbers the CPU is usually just as fast.",
            ),
        ),
        RawHtml(GPU_SCRIPT),
    )
    return PageWithTOC(sections, body)
end
