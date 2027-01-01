# What is noted while a package is loaded from its source (src/package.jl writes it to a file).
"What a package being loaded makes, beside what its modules lead to."
mutable struct Recording
    const key::String              # empty for one whose file nobody wants
    const name::String
    const uuid::UInt128
    const ids::UInt                # what the page's own count of identities was
    const modules::Vector{PModule}
    const methods::Vector{PMethod}
    const ready::Vector{PModule}   # those whose `__init__` waits
    const restoring::Bool          # what `RESTORING` was
end
const RECORDINGS = Recording[]
"Whether another package is being read from its file meanwhile: what that adds is its own."
const RESTORING = Ref(false)
"Whether the page makes files for others: then a package's own workload runs as its file is made (PrecompileTools.jl), and all it calls is compiled."
const GENERATING = Ref(false)
"How many workloads are running."
const TAGGED = Ref(0)
