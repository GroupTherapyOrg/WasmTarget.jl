for f in ("types", "intersect", "values", "intrinsics", "modules", "interpreter", "builtins", "foreign", "toplevel", "clibs", "macros", "image", "page"); include(joinpath(@__DIR__, f * ".jl")); end
