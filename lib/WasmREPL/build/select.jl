# Picks, of the functions build/write.jl wrote, those a page is to have: `julia build/select.jl <all.jl> <out.jl> <numbers.txt>`, the numbers one to a
# line, or `all`. A call of one left out goes to the interpreter.
function select_ahead(from::String, to::String, wanted)
    local text = read(from, String)
    local parts = split(text, r"^#= "m)
    local head = parts[1]
    local bodies = Dict{Int,SubString{String}}(); local calls = String[]; local build = ""
    for p in parts[2:end]
        if startswith(p, "calls =#")
            calls = String.(split(p, '\n'; keepempty = false)[2:end])
        elseif startswith(p, "build ")
            build = match(r"^build (\d+)", p)[1]
        else
            bodies[parse(Int, match(r"^\d+", p).match)] = p
        end
    end
    local ids = wanted === nothing ? sort!(collect(keys(bodies))) : sort!(Int[i for i in wanted if haskey(bodies, i)])
    local has = BitSet(ids)
    local pick(m) = (local x = split(chop(m; head = 1, tail = 1), '\x02'); parse(Int, x[1]) in has ? String(x[3]) : String(x[2]))
    open(to, "w") do io
        print(io, head)
        for i in ids
            println(io, "#= ", replace(bodies[i], r"\x01[^\x03]*\x03" => pick))
        end
        local at = Dict(i => n for (n, i) in enumerate(ids))
        local function choice(lo::Int, hi::Int, leaf::Function)
            lo == hi && return leaf(lo)
            local mid = (lo + hi) >> 1
            println(io, "if n <= ", mid); choice(lo, mid, leaf); println(io, "else"); choice(mid + 1, hi, leaf); println(io, "end")
        end
        local groups = collect(Iterators.partition(eachindex(ids), 64))
        for (g, r) in enumerate(groups)
            println(io, "@noinline function ahead_group", g, "(n::Int, k::Vector{Any}, sp::Vector{Any}, a::Vector{Any})"); choice(first(r), last(r), n -> println(io, calls[ids[n]])); println(io, "end")
        end
        println(io, "const AHEAD_PLACES = Dict{Int,Int}()\nconst AHEAD_NUMBERS = Int32[", join(ids, ","), "]")
        println(io, "ahead_place(id::Int)::Int = (isempty(AHEAD_PLACES) && for (n, i) in enumerate(AHEAD_NUMBERS); AHEAD_PLACES[Int(i)] = n; end; get(AHEAD_PLACES, id, 0))")
        println(io, "has_ahead(id::Int)::Bool = ahead_place(id) > 0")
        println(io, "function run_ahead(id::Int, k::Vector{Any}, sp::Vector{Any}, a::Vector{Any})\nlocal at = ahead_place(id); local n = (at - 1) >> 6 + 1")
        choice(1, length(groups), g -> println(io, "return ahead_group", g, "(at, k, sp, a)")); println(io, "end")
        println(io, "ahead_build()::UInt = UInt(", build, ")")
    end
    println(length(ids), " of ", length(bodies), " functions, ", filesize(to), " bytes of text")
end
if abspath(PROGRAM_FILE) == @__FILE__
    select_ahead(ARGS[1], ARGS[2], ARGS[3] == "all" ? nothing : Int[parse(Int, first(split(l))) for l in eachline(ARGS[3])])
end
