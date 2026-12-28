# Example.jl: a program of docs/programs with its source, its input and a Run button (docs/assets/run.mjs).

# file, title, what it shows, the name of its input, the input it starts with, the smallest and the largest
const EXAMPLES = (
    (file = "shapes", title = "Multiple dispatch", about = "The list holds circles and rectangles, and Julia picks the right method for each one as the program runs.",
        input = "Number of shapes", start = 3, least = 1, most = 50),
    (file = "tasks", title = "Tasks and channels", about = "Two tasks send text through a channel and a third one collects it. Each sleep is a real wait.",
        input = "Items from each task", start = 3, least = 1, most = 50),
    (file = "dates", title = "Dates", about = "Add months to a date, write it in a format and subtract two times.",
        input = "Months", start = 3, least = 0, most = 48),
    (file = "regex", title = "Regular expressions", about = "Named groups, search and replace. The matching is done by PCRE2, the library Julia uses.",
        input = "From year", start = 2025, least = 2000, most = 2030),
    (file = "bignum", title = "Big numbers", about = "Whole numbers of any size and as many digits of pi as you ask for, by GMP and MPFR, the libraries Julia uses.",
        input = "n", start = 25, least = 1, most = 200),
    (file = "matrix", title = "Linear algebra", about = "Solve a system, find eigenvalues and invert a matrix with OpenBLAS, the library Julia uses.",
        input = "Rows and columns", start = 3, least = 1, most = 12),
    (file = "parser", title = "Julia's parser", about = "Julia's own parser turns a line of code into an expression. The last line has a mistake in it.",
        input = "Line, 1 to 5", start = 3, least = 1, most = 5),
    (file = "lorenz", title = "Differential equations", about = "The Lorenz equations, solved by Tsit5 from OrdinaryDiffEq. The solution can be read at any time between the steps.",
        input = "rho", start = 28, least = 1, most = 60),
    (file = "table", title = "Tables", about = "CSV reads text into a table from DataFrames. One number is missing.",
        input = "Year", start = 2025, least = 2024, most = 2025),
)

# the size of a compiled program, which a build knows (docs/app.jl)
function program_size(name::AbstractString)::String
    bytes = get(Main.PROGRAM_BYTES, String(name), 0)
    bytes == 0 && return "the program"
    return bytes < 1_000_000 ? string(round(Int, bytes / 1000), " KB") : string(round(bytes / 1_000_000; digits = 1), " MB")
end

function Example(name::AbstractString)
    e = only(filter(e -> e.file == name, collect(EXAMPLES)))
    source = strip(read(joinpath("programs", name * ".jl"), String))
    return Div(
        :class => "wt-example",
        Symbol("data-example") => name,
        Symbol("data-size") => program_size(name),
        CodePanel(name * ".jl", "", source; lang = "julia"),
        Div(
            :class => "wt-example-bar",
            Label(
                :class => "wt-example-input",
                Span(e.input),
                Input(
                    :type => "number", :name => "n", :value => string(e.start), :min => string(e.least), :max => string(e.most),
                    :step => "1", :required => "required", Symbol("data-n") => "",
                ),
            ),
            Button(:type => "button", :class => "wt-btn wt-btn-accent", Symbol("data-run") => "", "Run"),
            Span(
                :class => "text-sm wt-muted", Symbol("data-status") => "", Symbol("aria-live") => "polite",
                string("Downloads ", program_size(name)),
            ),
        ),
        Pre(:class => "wt-output", Symbol("data-output") => "", Symbol("aria-label") => "Output", :tabindex => "0"),
    )
end
