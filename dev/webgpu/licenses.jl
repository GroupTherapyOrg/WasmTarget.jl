# the licenses of the packages a demo can have code of: julia --project=<env> licenses.jl <out>
using TOML; const PROJECT = dirname(Base.active_project()); seen = Dict{String,String}(); other = String[]
for env in ARGS[2:end], (name, es) in TOML.parsefile(joinpath(env, "Manifest.toml"))["deps"], e in es
    haskey(e, "git-tree-sha1") || continue; endswith(name, "_jll") && continue
    slug = Base.version_slug(Base.UUID(e["uuid"]), Base.SHA1(e["git-tree-sha1"])); d = joinpath(homedir(), ".julia/packages", name, slug); isdir(d) || continue
    f = filter(x -> occursin(r"^(licen[sc]e|copying)"i, x) && isfile(joinpath(d, x)), readdir(d)); isempty(f) && (push!(other, name * " (no file)"); continue)
    t = read(joinpath(d, f[1]), String); occursin(r"Permission is hereby granted, free of charge"i, t) || push!(other, name); seen["$name $(get(e, "version", ""))"] = t
end
open(ARGS[1], "w") do io
    println(io, "The demos are Julia programs compiled to WebAssembly and WGSL. They can hold code of these packages and of Julia itself, each under its license.\n")
    for k in sort(collect(keys(seen))); println(io, "="^80, "\n", k, "\n\n", strip(seen[k]), "\n"); end
    println(io, "="^80, "\nJulia\n\n", read(joinpath(Sys.BINDIR, "..", "LICENSE.md"), String))
end
println(length(seen), " packages; not MIT by text: ", other)
