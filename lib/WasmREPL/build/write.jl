# Writes the image: `julia +rc --startup-file=no lib/WasmREPL/build/write.jl <file>`. What is in it is what this session's Core and Base are, their
# parser and lowering among them, and what running the programs below asked its own inference and lowering for.
include("../src/kernel.jl"); include("../src/lift.jl")
"A second runtime, which runs the programs: what they leave behind (tasks, buffers, new types) is not the image's."
module Trainer; include("../src/kernel.jl"); include("../src/lift.jl"); end
# the standard packages a page can load, beside those Julia's own image holds (Random, LinearAlgebra, SHA, ...)
import Dates, Printf, Statistics, Test, Markdown, InteractiveUtils, Base64, UUIDs, Unicode, Logging, DelimitedFiles, TOML, LinearAlgebra, Random, Serialization, REPL, SparseArrays
include("packages.jl"); include("pure.jl"); include("optimize.jl")
# a page finds packages as Julia does, in its own files: the standard libraries by their projects, though their code is the image's, and any other
# from its source, as there is no precompiling. File names are told apart as on Linux, whose way this is in Base.
@eval Base isfile_casesensitive(path) = isaccessiblefile(path)
START_FILES[] = String[x for d in readdir(Sys.STDLIB; join = true) for f in ("Project.toml",) if isfile(joinpath(d, f))
    for x in (string("/usr/share/julia/stdlib/v", VERSION.major, ".", VERSION.minor, "/", basename(d), "/", f), read(joinpath(d, f), String))]
for d in readdir(Sys.STDLIB; join = true)                    # (of one that is in the image, a name for the lookup to find)
    local n = basename(d); local src = joinpath(d, "src")
    isfile(joinpath(src, "$n.jl")) || continue
    local held = any(k -> k.name == n, keys(Base.loaded_modules))
    for (r, _, fs) in walkdir(src), f in fs
        held && f != "$n.jl" && continue
        local file = joinpath(r, f)
        push!(START_FILES[], string("/usr/share/julia/stdlib/v", VERSION.major, ".", VERSION.minor, "/", n, "/src", file[ncodeunits(src)+1:end]), held ? "# in the image\n" : read(file, String))
    end
end
# (what tells Pkg that the registry's folder is the one it read before)
push!(START_FILES[], "/home/web_user/.julia/registries/General/.tree_info.toml", "git-tree-sha1 = \"$('0'^40)\"\n")
# (the trainer's constants are this session's, the library's folder among them; the image's are made placeless)
Trainer.START_FILES[] = [startswith(s, "/usr/share/julia/stdlib/") && isodd(i) ? string(dirname(Sys.STDLIB), s[length("/usr/share/julia/stdlib")+1:end]) : s for (i, s) in enumerate(START_FILES[])]
append!(empty!(LOAD_PATH), Base.DEFAULT_LOAD_PATH); append!(empty!(DEPOT_PATH), ["/home/web_user/.julia"])
Core.eval(Sys, :(global CPU_NAME = "webassembly"; global CPU_THREADS = 1; global EFFECTIVE_CPU_THREADS = 1))   # (not the builder's)
# the matrix library is part of the page, so nothing is to be done as another library that needs it is opened (its `dlopen` would start OpenBLAS)
@atomic :release LinearAlgebra.libblastrampoline_jll.libblastrampoline.handle = Ptr{Cvoid}(1)
filter!(m -> Base.moduleroot(m) !== Main, Base.Docs.modules)           # (the runtime's own help texts)
init_types!()
load_methods!()

const INDEX = IdDict{Any,Int}()                              # a record for each object,
const QUEUE = Any[]
const BYTES = Dict{Int,Vector{UInt8}}()
const PLAIN = Dict{Any,Int}()                                # one for each value of a plain kind
const SYMBOLS = Dict{Symbol,Int}(); const SYMBOL_LIST = Symbol[]
const NATIVE_MODULES = IdDict{PModule,Module}()
struct Blob; write::Function; end
mutable struct Count; n::Int; end
const RECORDS = Count(0)
const SEEN = IdDict{PModule,Int}()
new_record(@nospecialize(x))::Int = (push!(QUEUE, (RECORDS.n += 1) => x); RECORDS.n)

const Out = Vector{UInt8}
"A text without the folders of the machines this Julia was built and is run on."
const HERE = normpath(joinpath(@__DIR__, "..", "..", ".."))       # (the folder of WasmTarget and WasmREPL, wherever it is built)
const OUT_FOLDER = Ref(isempty(ARGS) ? homedir() : dirname(abspath(ARGS[1])))      # (what the writer was asked is among this session's strings)
"A file's name without the machine it was built on."
function placeless(s::String)::String
    occursin("/Users/", s) || occursin(homedir(), s) || occursin(HERE, s) || occursin(OUT_FOLDER[], s) || return s
    return replace(replace(s, HERE => "/usr/share/julia/", OUT_FOLDER[] => "/home/web_user", r"/Users/[^\n\"]*?/share/julia/" => "/usr/share/julia/"), dirname(Sys.BINDIR) => "/usr", homedir() => "/home/web_user")
end
function number!(o::Out, x::Integer)
    local u = x % UInt64
    while u >= 0x80; push!(o, (u % UInt8) | 0x80); u >>= 7; end
    push!(o, u % UInt8); nothing
end
int!(o::Out, x::Int) = number!(o, (x << 1) ⊻ (x >> 63))
word!(o::Out, x::UInt) = append!(o, reinterpret(UInt8, [x]))
symbol!(o::Out, s::Symbol) = number!(o, get!(() -> (push!(SYMBOL_LIST, s); length(SYMBOL_LIST)), SYMBOLS, s))
function value!(o::Out, @nospecialize(x))
    x === nothing && return number!(o, 3)
    x === true && return number!(o, 1 << 2 | 3)
    x === false && return number!(o, 2 << 2 | 3)
    x === UNDEF && return number!(o, 3 << 2 | 3)
    x === BOTTOM && return number!(o, 4 << 2 | 3)
    x === NOLENGTH && return number!(o, 5 << 2 | 3)
    x === GONE && return number!(o, 6 << 2 | 3)
    x isa Symbol && return number!(o, get!(() -> (push!(SYMBOL_LIST, x); length(SYMBOL_LIST)), SYMBOLS, x) << 2 | 1)
    x isa Int && -(1 << 40) < x < (1 << 40) && return number!(o, ((x << 1) ⊻ (x >> 63)) << 2 | 2)
    local i = x isa Union{Prim,String} ? get!(() -> new_record(x), PLAIN, (typeof(x), x isa AbstractFloat ? reinterpret(Unsigned, x) : x)) :
        x isa PBits || x isa PIntrinsic || x isa PPtr || x isa PRef || x isa PVararg || x isa PTypeOf || x isa PBuiltin ? new_record(x) : get!(() -> new_record(x), INDEX, x)
    number!(o, i << 2)
end
values!(o::Out, xs) = (number!(o, length(xs)); for x in xs; value!(o, x); end)
blob!(o::Out, f) = number!(o, new_record(Blob(f)))
"Of this session, and not of a program it was trained by."
own_method(m::PMethod)::Bool = (for x in values(MODULES); x === m.mod && return true; end; false)
own_methods(xs) = xs === nothing ? nothing : Any[m for m in xs if own_method(m::PMethod)]
blob_or_none!(o::Out, @nospecialize(xs)) = xs === nothing || isempty(xs) ? number!(o, 0) : blob!(o, q -> values!(q, xs))
own_id!(o::Out, @nospecialize(x)) = haskey(_object_ids, x) ? (push!(o, 0x01); word!(o, _object_ids[x])) : push!(o, 0x00)

function op!(o::Out, x::Op)
    number!(o, x.code); int!(o, x.a); int!(o, x.b); value!(o, x.x isa Site ? nothing : x.x); number!(o, length(x.args))
    for a in x.args; op!(o, a); end
end
"A statement of optimized code, which no inference reads again: what only says something of the code is left out."
plain(x::Op)::Op = x.code == O_PHI ? x :                      # (its operands are marked with the statement each comes from)
    x.code == O_CONST && (x.a != 0 || x.b != 0) ? Op(O_CONST, 0, 0, x.b == 1 ? nothing : x.x, NO_OPS) : x.code == O_FOREIGN ? Op(O_FOREIGN, 0, 0, (outside((x.x::PSvec).v[2]) || (x.x::PSvec).v[1] === BY_POINTER ? PSvec(copy((x.x::PSvec).v)) : PSvec(Any[(x.x::PSvec).v[1]])), Op[plain(a) for a in x.args]) :
    Op(x.code, x.a, x.b, x.x, Op[plain(a) for a in x.args])
include("ahead.jl")
function code!(o::Out, c::PCode)
    number!(o, length(c.names)); for n in c.names; symbol!(o, n); end
    c.nslots == length(c.names) || error("slots without names")
    number!(o, length(c.ops)); for x in c.ops; op!(o, x); end
end
prim_code_of(@nospecialize(x)) = findfirst(==(typeof(x)), PRIMS)::Int
function write_record!(o::Out, @nospecialize(x))
    if x isa Blob; x.write(o)
    elseif x isa String; x = placeless(x); number!(o, R_STRING); number!(o, ncodeunits(x)); append!(o, codeunits(x))
    elseif x isa Prim; number!(o, R_PRIM); number!(o, prim_code_of(x)); append!(o, reinterpret(UInt8, [prim_bits(x)]))
    elseif x isa PBits; isempty(x.words) || error("an image holds no constant wider than 128 bits: ", show_type(x.type)); number!(o, R_BITS); value!(o, x.type); append!(o, reinterpret(UInt8, [x.bits]))
    elseif x isa PPtr; number!(o, R_PTR); value!(o, x.type); value!(o, x.base isa CMemory ? nothing : x.base); int!(o, x.at)      # (a C library starts anew)
    elseif x isa PVar; number!(o, R_VAR); symbol!(o, x.name); value!(o, x.lb); value!(o, x.ub)
    elseif x isa PData
        number!(o, R_DATA); value!(o, x.name); values!(o, x.params)
        x.instance isa PBuiltin ? (number!(o, x.instance.code + 1); symbol!(o, x.instance.name)) : number!(o, 0)
    elseif x isa PUnion; number!(o, R_UNION); value!(o, x.a); value!(o, x.b)
    elseif x isa PAll; number!(o, R_ALL); value!(o, x.var); value!(o, x.body)
    elseif x isa PVararg; number!(o, R_VARARG); value!(o, x.T); value!(o, x.N)
    elseif x isa PTypeOf; number!(o, R_TYPEOF); number!(o, x.egal ? 1 : 0); value!(o, x.T)
    elseif x isa PTuple; number!(o, R_TUPLE); values!(o, x.v)
    elseif x isa PSvec; number!(o, R_SVEC); values!(o, x.v)
    elseif x isa PObj
        if x.type.instance === x; number!(o, R_INSTANCE); value!(o, x.type)
        else
            number!(o, R_OBJ); value!(o, x.type); number!(o, length(x.f)); own_id!(o, x); for y in x.f; value!(o, y); end
        end
    elseif x isa PMem
        if x.kind > 3
            number!(o, R_NUMBERS); value!(o, x.type); number!(o, x.n); own_id!(o, x)
            for u in x.w, k in 0:mem_width(x)-1; push!(o, (u >> 8k) % UInt8); end
        elseif isempty(x.v) && x.n > 0
            number!(o, R_BYTES); value!(o, x.type); number!(o, x.n); own_id!(o, x); append!(o, x.b)
        elseif x.n > 0 && x.type.params[2] in T_.prims
            local w = elem_width(x.type.params[2])
            number!(o, R_NUMBERS); value!(o, x.type); number!(o, x.n); own_id!(o, x)
            for y in x.v, k in 0:w-1; push!(o, byte_of(y, k, x.type.params[2])); end
        else
            number!(o, R_MEM); value!(o, x.type); number!(o, x.n); own_id!(o, x)
            local k = 1
            while k <= x.n
                local n = 1; while k + n <= x.n && x.v[k+n] === x.v[k]; n += 1; end
                number!(o, n); value!(o, x.v[k]); k += n
            end
        end
    elseif x isa PRef; number!(o, R_REF); value!(o, x.type); value!(o, x.mem); int!(o, x.at)
    elseif x isa PModule; write_module!(o, x)
    elseif x isa PBinding; number!(o, R_BINDING); value!(o, x.mod); symbol!(o, x.name)
    elseif x isa PIntrinsic; number!(o, R_INTRINSIC); number!(o, x.code); symbol!(o, x.name)
    elseif x isa PBuiltin; number!(o, R_BUILTIN); value!(o, x.type)
    elseif x isa PMethod
        number!(o, R_METHOD); symbol!(o, x.name); value!(o, x.mod); value!(o, x.sig); number!(o, x.nargs); number!(o, x.isva); number!(o, x.nparams)
        symbol!(o, x.file); number!(o, max(x.line, 0))
        blob!(o, q -> code!(q, code_of_method(x)))
        value!(o, x.generator); value!(o, x.facts)
        number!(o, length(x.expanded))
        for (h, c) in x.expanded; word!(o, h); blob!(o, q -> code!(q, c)); end
        blob_or_none!(o, x.specs)
    elseif x isa PSpec
        number!(o, R_SPEC); value!(o, x.method); value!(o, x.types); values!(o, x.sparams)
        x.code === nothing ? number!(o, 0) : blob!(o, q -> (code!(q, PCode(Op[plain(s) for s in x.code.ops], x.code.nslots, x.code.names)); number!(q, get(AHEAD_OF, x, 0)); values!(q, get(SPEC_TYPES, x, Any[])))); blob_or_none!(o, x.callers)
        local w = x.answer
        w === nothing ? number!(o, 0) : blob!(o, function (q)
            values!(q, w.said)
            w.code === nothing && return number!(q, 0)
            number!(q, 1); code!(q, w.code); values!(q, w.types); values!(q, w.flags); values!(q, w.facts)
        end)
    elseif x isa PName
        filled(x)
        number!(o, R_NAME); symbol!(o, x.name); word!(o, x.id); value!(o, x.mod); number!(o, x.abstract | x.mutable << 1)
        blob_or_none!(o, own_methods(methods_of(x))); blob_or_none!(o, own_methods(constructors_of(x)))
        value!(o, x.singleton)
        blob!(o, function (q)
            values!(q, x.vars); value!(q, x.super); values!(q, x.names); values!(q, x.types); number!(q, x.primitive); number!(q, x.ninit)
            values!(q, x.consts); values!(q, x.atomics); number!(q, x.marks)
        end)
        value!(o, x.wrapper)
    else error("no record for a ", typeof(x)) end
end
type_name(@nospecialize(t)) = t isa PData ? isempty(t.params) ? string(t.name.name) : string(t.name.name, "{", join(type_name.(t.params), ","), "}") : string(typeof(t))
const BINDING_BLOBS = IdDict{PModule,Dict{Symbol,Int}}()       # the record of each name written
const MODULE_RECORDS = Pair{Int,PModule}[]
"A module's record: its names, and those its `using`s give that some code read so far asks for."
function write_module!(o::Out, m::PModule)
    number!(o, R_MODULE); symbol!(o, m.name); word!(o, m.id); number!(o, m.edition); number!(o, m.counter); word!(o, (m.uuid >> 64) % UInt64); word!(o, m.uuid % UInt64); symbol!(o, m.file); value!(o, m.parent)
    local main = m === ROOT.Main
    local native = get(NATIVE_MODULES, m, nothing)
    native === nothing && !main && println("a module of no session: ", m.name)
    local names_ = main ? [:Base, :Core, :Main, :include, :eval] : native === nothing ? collect(keys(m.bindings)) : collect(union(names(native; all = true, imported = true, usings = true), keys(m.bindings)))
    local using_ = main ? Any[ROOT.Base, ROOT.Core] : native === nothing ? m.usings : Any[lift_module(u) for u in ccall(:jl_module_usings, Any, (Any,), native) if u isa Module && u !== native]
    values!(o, using_)
    local bs = Pair{Symbol,PBinding}[]
    for n in names_
        if main && (n === :include || n === :eval)
            local b = PBinding(m, n, CONST, PObj(n === :eval ? global_value(ROOT.Core, :EvalInto) : global_value(ROOT.Base, :IncludeInto), Any[m]), NAMES.any, nothing, false, false, -1)
            push!(bs, n => b); continue
        end
        local b = binding(m, n)
        b.kind == GUARD && !b.exported && !b.public || push!(bs, n => b)
    end
    number!(o, length(bs))
    local had = get!(() -> Dict{Symbol,Int}(), BINDING_BLOBS, m)
    for (n, b) in bs
        symbol!(o, n)
        number!(o, get!(had, n) do; new_record(Blob(function (q)
            number!(q, b.kind | b.exported << 3 | b.public << 4); int!(q, b.how)
            b.kind == IMPORT ? (value!(q, b.target.mod); symbol!(q, b.target.name)) : (value!(q, b.type); value!(q, b.value))
        end)); end)
    end
end

@eval Trainer begin
const MADE = Dict{UInt,Vector{Cached}}()                     # every call the programs made: a method added forgets them
keep_calls!() = for (h, cs) in CALLS; append!(get!(() -> Cached[], MADE, h), cs); end
forget_calls!() = (keep_calls!(); empty!(CALLS); WORLD[] += 1; nothing)
function train!(programs::Vector{String})
    for src in programs
        local m = new_module(:Main, nothing, true); m.edition = ROOT.Main.edition
        for (n, T) in ((:include, global_value(ROOT.Base, :IncludeInto)), (:eval, global_value(ROOT.Core, :EvalInto))); declare_const!(m, n, PObj(T, Any[m])); end
        try
            local v = call(Any[lift_object(Base.include_string), m, src, "p"])
            call(Any[lift_object(repr), v])
            call(Any[lift_object(Base.page_display), v])
        catch e
            e isa PageThrow || rethrow()
            try; local s = call(Any[lift_object(sprint), lift_object(showerror), e.value]); haskey(ENV, "TRAIN_TRACE") && println(first(src, 60), ": ", first(text_of(s), 400)); catch e; e isa PageThrow || rethrow(); end
        end
        empty!(EXCEPTIONS); empty!(STACK); printed()
    end
end
end
"Take over what the programs asked of this session: answers of inference, and the bodies of generated functions."
function trained!()
    page_display!()
    for (n, tt) in Trainer.EXPANDED
        of_session(tt) && haskey(LIFTED_METHODS, n) || continue
        local h = UInt(length(tt.parameters))
        for t in tt.parameters; local x = lift(t); h = mix(x isa PTypeOf ? mix(hash_type(x.T), UInt(1)) : (x::PData).id, h); end
        LIFTED_METHODS[n].expanded[h] = native_expansion(n, tt)
    end
    return Any[hash_type(lift(tt)) => lift(t) for (tt, t) in Trainer.INFERRED if of_session(tt) && of_session(t)]
end
const LIVE_LIMIT = Ref(typemax(Int))                          # live bytes from which the collector may run again while an image is written
function write_image(path::String, inferred::Vector{Any})
    foreach(empty!, (INDEX, QUEUE, BYTES, PLAIN, SYMBOLS, SYMBOL_LIST, NATIVE_MODULES, SEEN, BINDING_BLOBS, MODULE_RECORDS)); RECORDS.n = 0      # (it may be asked again)
    local o = UInt8[]
    for (n, m) in MODULES; NATIVE_MODULES[m] = n; end
    value!(o, NAMES.any.name); value!(o, NAMES.Tuple)
    for x in roots_of(Names); value!(o, x); end
    for x in roots_of(Kinds); value!(o, x); end
    values!(o, T_.prims)
    for x in roots_of(Wellknown); value!(o, x); end
    for x in roots_of(Root); value!(o, x); end
    value!(o, TYPE[]); value!(o, OPTIONS[]); value!(o, PAGE_OUT[])
    values!(o, Any[START_FILES[]...])
    number!(o, length(KNOWN)); for (n, t) in KNOWN; symbol!(o, n); value!(o, t); end
    values!(o, own_methods(OPEN_METHODS))
    number!(o, length(inferred)); for (h, t) in inferred; word!(o, h); number!(o, new_record(Blob(q -> value!(q, t)))); end
    number!(o, length(WATCH)); for (n, w) in WATCH; word!(o, n.id); number!(o, new_record(Blob(q -> values!(q, w)))); end
    local sizes = Dict{String,Int}()
    local at = 1
    while true
        if at > length(QUEUE)
            # the modules last, and again while what they hold has led to more of their names
            local before = length(QUEUE)
            for (i, m) in copy(MODULE_RECORDS)
                haskey(BINDING_BLOBS, m) && length(m.bindings) == SEEN[m] && continue
                local q = UInt8[]; write_module!(q, m); BYTES[i] = q; SEEN[m] = length(m.bindings)
            end
            length(QUEUE) == before && break
            continue
        end
        local (i, x) = QUEUE[at]; QUEUE[at] = nothing; at += 1
        local q = UInt8[]
        for (n, m) in MODULES; haskey(NATIVE_MODULES, m) || (NATIVE_MODULES[m] = n); end
        x isa PModule && (push!(MODULE_RECORDS, i => x); continue)
        local t0 = time()
        write_record!(q, x)
        haskey(ENV, "IMAGE_TRACE") && time() - t0 > 1 && println("slow ", round(time() - t0; digits = 1), " s ", typeof(x), " ", x isa PMethod || x isa PName || x isa PModule ? x.name : x isa PObj ? x.type.name.name : "", " ", length(q))
        BYTES[i] = q
        at % 100_000 == 0 && (println(at, " of ", length(QUEUE), ", ", Base.gc_live_bytes() >> 20, " MB"); flush(stdout); Base.gc_live_bytes() > LIVE_LIMIT[] && GC.enable(true))
        if haskey(ENV, "IMAGE_TRACE") && at % 200_000 == 0
            local k = Dict{String,Int}(); for e in QUEUE[at:end]; local y = last(e); local n = y isa PObj ? string("PObj ", y.type.name.name) : string(typeof(y)); k[n] = get(k, n, 0) + 1; end
            println(at, " of ", length(QUEUE), " ", first(sort!(collect(k); by = p -> -last(p)), 6)); flush(stdout)
            at > 3_000_000 && exit(1)
        end
        local k = x isa Blob ? "Blob" : string(nameof(typeof(x))); sizes[k] = get(sizes, k, 0) + length(q)
    end
    local file = UInt8[]; append!(file, codeunits("JLPG")); number!(file, IMAGE_FORMAT - 1); word!(file, _ids[]); word!(file, AHEAD_BUILD[])
    local header = length(file)
    local u32(x) = append!(file, reinterpret(UInt8, [UInt32(x)]))
    for _ in 1:5; u32(0); end
    local put(k, x) = copyto!(file, header + 4(k - 1) + 1, reinterpret(UInt8, [UInt32(x)]))
    local places = UInt32[]
    for s in SYMBOL_LIST; local text = placeless(String(s)); push!(places, length(file)); number!(file, ncodeunits(text)); append!(file, codeunits(text)); end
    put(1, length(file)); foreach(u32, places)
    empty!(places)
    for i in 1:RECORDS.n; push!(places, length(file)); append!(file, BYTES[i]); end
    put(2, length(file)); foreach(u32, places)
    put(3, length(SYMBOL_LIST)); put(4, RECORDS.n)
    put(5, length(file)); append!(file, o)
    for p in (HERE, homedir(), tempdir(), OUT_FOLDER[], "/private/tmp/")
        local r = findfirst(Vector{UInt8}(codeunits(p)), file)
        r === nothing || error("a path of this machine is in the image: ", String(file[max(1, first(r) - 40):min(end, last(r) + 80)]))
    end
    # packed by a Julia of its own: this one holds many gigabytes that the packer has no use for
    local raw = path * ".raw"; write(raw, file)
    Base.run(`$(Base.julia_cmd()) -O2 --startup-file=no $(joinpath(@__DIR__, "pack.jl")) $raw $path`); Base.rm(raw)
    println(length(file), " bytes, ", RECORDS.n, " records, ", length(SYMBOL_LIST), " symbols; ", join(["$k $(v ÷ 1000)k" for (k, v) in sort!(collect(sizes); by = p -> -last(p))], ", "))
end
if abspath(PROGRAM_FILE) == @__FILE__
    const GIVEN = copy(ARGS); empty!(ARGS)                    # (a page's Julia is started with none)
    programs = [String(strip(s)) for s in split(read(joinpath(@__DIR__, "..", "test", "programs.txt"), String), r"^-- .*\n"m; keepempty = false)]
    @eval Trainer function fetched(url::String, other::String = "")::Union{Nothing,Vector{UInt8}}      # (a page asks its browser)
        for _ in 1:3
            local o, e = IOBuffer(), IOBuffer()
            success(pipeline(`curl -sL --proto =https -m 60 -w '%{stderr}%{http_code}' --url $url`; stdout = o, stderr = e)) || continue
            local code = String(take!(e))
            code == "200" && return take!(o)
            code == "404" && return nothing
            code == "403" && other != "" && return fetched(other)
        end
        error("could not download ", url)
    end
    append!(programs, readlines(joinpath(@__DIR__, "training.txt")))      # what people type at a prompt, so that its first use is quick
    append!(programs, ["using Pkg; Pkg.add(\"Example\"); Pkg.status()", "using Example; Example.hello(\"page\")", "Pkg.add([\"Primes\", \"OrderedCollections\"])",
        "using Primes, OrderedCollections; factor(2026), OrderedDict(:b => 1)", "import Pkg; Pkg.REPLMode.pkgstr(\"rm Example Primes OrderedCollections\"); Pkg.REPLMode.pkgstr(\"st\"); Pkg.add(\"NoSuchPackageAtAll\")"])
    println("trained in ", round(@elapsed((Trainer.init_types!(); Trainer.load_methods!(); Trainer.train!(programs))); digits = 1), " s: ", length(Trainer.EXPANDED), " expansions, ", length(Trainer.INFERRED), " answers of inference")
    inferred = trained!()
    println("optimized in ", round(@elapsed(optimize!()); digits = 1), " s"); flush(stdout)
    length(GIVEN) > 1 && (println("written ahead in ", round(@elapsed(write_ahead(GIVEN[2])); digits = 1), " s"); flush(stdout))
    # Nearly all there is stays in use while it is written, so a collection would walk gigabytes, on a small machine from the disk, and free little.
    # One before, and none until what was made since comes to 6 GB.
    println("collected in ", round(@elapsed(GC.gc()); digits = 1), " s, ", Base.gc_live_bytes() >> 20, " MB in use"); flush(stdout)
    LIVE_LIMIT[] = Base.gc_live_bytes() + 6 << 30; GC.enable(false)
    t = @elapsed try; write_image(GIVEN[1], inferred)
    catch e                                                  # (an error of the page's Julia, whose value leads to all of it)
        e isa PageThrow || rethrow()
        println("the page's Julia threw a ", e.value.type.name.name, ": ", [y isa PTuple ? [type_name(type_of(z)) for z in y.v] : type_name(type_of(y)) for y in e.value.f], " in ", map(frame_name, e.places))
        exit(1)
    end; println(round(t; digits = 1), " s")
end
