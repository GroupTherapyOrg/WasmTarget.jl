# the demos on a native Julia with the browser's GPU: julia native.jl galaxy 8192 60 1 0.7 1 → galaxy.ppm
include("live.jl"); draw(a) = (LASTIMAGE[] = a; nothing); const LASTIMAGE = Ref{Any}(); include("demos/common.jl")
if haskey(ENV, "CHECK")
    @eval function KI.launch(k::KI.Kernel{WebGPUBackend,Program{F,G,TT}}, groups::Dims{3}, items::Dims{3}, args::Tuple) where {F,G,TT}
        given = (Adapt.adapt(ToDevice(), k.kern.f), map(a -> no_type(Adapt.adapt(ToDevice(), a)), args)...); run_kernel(executor(), G, TT, argument_words(given, groups), items, groups)
        if read_heap(executor(), 0, 1)[1] != 0
            println("ERROR in ", k.kern.f, " ", items, groups); l = split(sprint(show, MIME"text/plain"(), structured(G, TT, Base.get_world_counter())[1]), '\n')
            println.(unique(first.(strip.(l[findall(x -> occursin("::Union{}", x), l)], Ref(collect(" │├└"))), 200))); exit(1)
        end; nothing
    end
end
name, n, frames, ps... = ARGS; include("demos/$name.jl")
t = @elapsed start(Int32(768), Int32(512), parse(Int32, n)); q = parse.(Float32, ps)
t1 = @elapsed frame(q...); for _ in 2:parse(Int, frames); frame(q...); end
touch_(300f0, 200f0, 12f0, 3f0); for _ in 1:5; frame(q...); end
m = Array(LASTIMAGE[]); open("$name.ppm", "w") do io; print(io, "P6\n768 512\n255\n"); for p in m; write(io, p % UInt8, (p >> 8) % UInt8, (p >> 16) % UInt8); end; end
println(name, " fine: start ", round(t, digits = 1), " s, first frame ", round(t1, digits = 1), " s, ", length(SHADERS), " shaders, colours ", length(unique(m)))
