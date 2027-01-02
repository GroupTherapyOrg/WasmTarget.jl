using KernelAbstractions, IRStructurizer, Atomix, Adapt
import KernelInterface as KI; const KA = KernelAbstractions; const I = IRStructurizer
include("prelude.jl"); include("device.jl"); include("writer.jl"); include("compile.jl")
mutable struct FakeArray{T,N} <: AbstractArray{T,N}; at::Int; dims::Dims{N}; end; Base.size(a::FakeArray) = a.dims
struct Fake <: KI.Backend end
const LOG = Any[]; const HEAP = Ref(UInt32[0]); const SHADERS = Dict{Any,String}()
bytes(x) = (r = Ref(x); GC.@preserve r copy(reinterpret(UInt32, unsafe_wrap(Array, Ptr{UInt8}(pointer_from_objref(r)), cld(sizeof(x), 4) * 4))))
upload(x::Array{T,N}) where {T,N} = (at = length(HEAP[]); append!(HEAP[], reinterpret(UInt32, vec(x))); FakeArray{T,N}(at, size(x)))
KI.get_backend(::FakeArray) = Fake()
KI.max_work_group_size(::Fake) = 256; KI.max_work_group_dims(::Fake) = (256, 256, 64); KI.max_num_groups(::Fake) = (65535, 65535, 65535)
KI.max_work_group_size(::KI.Kernel{Fake}) = 256
KI.launch_configuration(::KI.Kernel{Fake}; nitems = nothing, max_work_group_size = typemax(Int)) = (; workgroupsize = min(64, max_work_group_size))
struct ToDevice end; Adapt.adapt_storage(::ToDevice, x::FakeArray{T,N}) where {T,N} = DeviceArray{T,N}(x.at, map(UInt32, x.dims)); KI.argconvert(::Fake, x) = adapt(ToDevice(), x)
KI.kernel_function(b::Fake, f::F, tt::TT; kw...) where {F,TT} = KI.Kernel{Fake,Tuple{F,TT}}(b, (f, tt))
function KI.launch(k::KI.Kernel{Fake}, groups::Dims{3}, items::Dims{3}, args::Tuple)
    f, tt = k.kern; code = get!(() -> shader(typeof(f), tt), SHADERS, (f, tt)); all_ = (f, map(a -> KI.argconvert(Fake(), a), args)...)
    isbits(all_) || error("not plain data: $(typeof(all_))"); push!(LOG, (string(f), code, bytes(all_), groups, items)); nothing
end
include("kernels.jl")
