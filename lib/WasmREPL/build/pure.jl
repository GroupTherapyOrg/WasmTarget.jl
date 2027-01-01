# The matrix routines and the bulk random numbers in Julia, which this session's Julia asks of OpenBLAS and of LLVM: WasmTarget's own
# (matrices.jl and eigenvalues.jl beside this file, src/patch/random.jl), here as ordinary methods in place of those they stand for.
for (home, file) in ((LinearAlgebra, joinpath(@__DIR__, "matrices.jl")), (Random, joinpath(@__DIR__, "..", "..", "..", "src", "patch", "random.jl")))
    local name = nameof(home)
    local own = Core.eval(home, Expr(:module, true, :InJulia, Expr(:block, LineNumberNode(1, Symbol(basename(file))),
        :(import ..$name), :(using ..$name), :(jl_rand()::UInt64 = ccall(:jl_rand, UInt64, ())), :(const METHOD_TABLE = nothing),
        :(macro quarantine(pin, necessity, api, def); esc(def); end),
        :(macro consistent_overlay(table, def); esc(def); end), :(macro overlay(table, def); esc(def); end))))
    Base.include(own, file)
    home === LinearAlgebra && Base.include(own, joinpath(@__DIR__, "eigenvalues.jl"))      # (after it: two of its routines are replaced)
end
# a value as the prompt shows it
@eval Base page_display(@nospecialize(x)) = sprint(show, MIME"text/plain"(), x; context = (:limit => true, :displaysize => (24, 80), :module => Main))
# a number for an object or a type is another in the page than in this session: the optimizer may not work it out here
# a page writes to one stream and has no descriptors of a process: to redirect is to say what `stdout` is
@eval Base begin
    const PAGE_STREAM = Ref{Union{Nothing,IOBuffer}}(nothing)
    _redirect_io_libc(stream, unix_fd::Int) = nothing
    _redirect_io_cglobal(handle::Union{LibuvStream,IOStream,Nothing}, unix_fd::Int) = nothing
    function _redirect_io_global(io, unix_fd::Int)
        stdout isa IOBuffer && (PAGE_STREAM[] = stdout)
        unix_fd == 0 && (global stdin = io)
        unix_fd == 1 && (global stdout = io)
        unix_fd == 2 && (global stderr = io)
        nothing
    end
    (f::RedirectStdStream)(io::IOBuffer) = io === stdout || io === PAGE_STREAM[] ? (_redirect_io_global(io, f.unix_fd); io) : throw(MethodError(f, (io,)))
end
@eval Base objectid(@nospecialize(x)) = ccall(:jl_object_id, UInt, (Any,), x)
@eval Base @noinline _jl_type_hash(T::Type) = ccall(:jl_type_hash, UInt, (Any,), T)
# what is inferred in a page is kept as it is, not packed into bytes
@eval Base.Compiler may_compress(::NativeInterpreter) = false
