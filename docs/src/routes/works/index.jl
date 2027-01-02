# routes/works/index.jl: one table of what works (src/components/Works.jl).

() -> PageWithTOC(works_sections(), Div(
    :class => "space-y-8",
    heading("What works", "Each row links to the file that checks it, or to the plan where the work is still to do."),
    points(
        (status_tag(NATIVE), " Julia's own code, compiled."),
        (status_tag(BRIDGED), " The work is done by the browser, or by the C library that Julia itself uses, compiled to WebAssembly."),
        (status_tag(NOT_YET), " Does not work today. It could be added."),
        (status_tag(NEVER), " A web page has no way to do it today."),
    ),
    WorksTable(),
    prose(page("/c-libraries/", "C libraries"), " says which ones come with WasmTarget and how to use your own."),
    prose("Most of these files run the same function in native Julia and in WebAssembly and compare the two answers."),
    prose(
        "Packages are compiled the same way as your own code, so one that is not listed may work too. In place of ", code("combine"), ", loop over the groups that ", code("groupby"), " gives.",
    ),
))
