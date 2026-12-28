# Page.jl: the few pieces every page is written with.

code(text) = Code(:class => "wt-code", text)
prose(parts...) = P(:class => "wt-prose", parts...)
page(path, label) = A(:href => docs_href(path), :class => "wt-link", label)
ext(href, label) = A(:href => href, :target => "_blank", :rel => "noopener noreferrer", :class => "wt-link", label)
points(items...) = Ul(:class => "wt-prose list-disc pl-5 space-y-2", [item isa AbstractString ? Li(item) : Li(item...) for item in items]...)
section(id, title, parts...) = Section(:class => "space-y-4", H2(:id => id, :class => "wt-h2", title), parts...)
heading(title, lede...) = Div(
    :class => "space-y-3",
    H1(:class => "wt-display text-3xl sm:text-4xl", title),
    P(:class => "wt-lede", lede...),
)

# A file of the repository, linked. The build stops if it is not there.
function repo_file(path::AbstractString, label::AbstractString = basename(path))
    isfile(joinpath("..", first(split(path, '#')))) || error("the page links $path, which is not in the repository")
    return ext("https://github.com/GroupTherapyOrg/WasmTarget.jl/blob/main/$path", label)
end
