# A value made when a program is compiled, built again as the program starts: for a library whose setup decides types as it runs, which a compiled
# program cannot. `rebuild(x, host)` is the code for it. What is one object in `x` is one object again, and an array on the GPU gets what the array in its
# place in `host` holds, the same value made on the CPU.
struct NoGPU <: Executor; end                                # for the value that is only looked at
resize_heap(::NoGPU, n::Int) = nothing; write_heap(::NoGPU, at::Int, w::Vector{UInt32}) = nothing; read_heap(::NoGPU, at::Int, n::Int) = zeros(UInt32, n)
run_kernel(::NoGPU, @nospecialize(G), @nospecialize(TT), args, items, groups) = nothing
function rebuild(x, host)
    code = Any[]; made = IdDict{Any,Any}()
    function go(x, h)
        T = typeof(x)
        (x isa Union{Type,Function,Module,Symbol,String} && Base.issingletontype(T) || x isa Union{Type,Module,Symbol,String} || isbitstype(T)) && return QuoteNode(x)
        haskey(made, x) && return made[x]
        v = gensym()
        if x isa WebGPUArray
            a = Array(h); size(a) == size(x) || error("an array of $(size(x)) has one of $(size(a)) in its place")
            same = isempty(a) ? nothing : first(a)
            e = all(==(same), a) ? :(fill!($T(undef, $(size(x))), $(QuoteNode(eltype(x)(same))))) : :($T(undef, $(size(x))))
            push!(code, :($v = $e)); isempty(a) || all(==(same), a) || push!(code, :(copyto!($v, $(QuoteNode(convert(Array{eltype(x)}, a))))))
        elseif x isa Array; push!(code, :($v = copy($(QuoteNode(x)))))
        else
            fieldcount(T) == fieldcount(typeof(h)) || error("a $(nameof(T)) has a $(nameof(typeof(h))) in its place")
            parts = Any[go(getfield(x, k), getfield(h, k)) for k in 1:fieldcount(T)]
            push!(code, :($v = $(Expr(:new, T, parts...))))
        end
        ismutabletype(T) && (made[x] = v)
        return v
    end
    last = go(x, host); return Expr(:block, code..., last)
end
