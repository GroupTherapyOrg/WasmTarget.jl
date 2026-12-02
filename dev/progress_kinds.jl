# dev/progress_kinds.jl — the rejection kinds dev/src_progress.sh counts, read once for its line and for its
# `kinds` listing (A76E2: one read and write of the cache): WasmTarget.rejection_only_kinds over every
# @parity entry, then dev/skeleton.jl's dart_kinds, then no_counterpart_kinds (below), kept in the common dir at
# `cache` (dev/src_progress.sh's `key`: a file whose recorded inputs are unchanged, else a new one), recomputed
# when the file is new. The file
# records the inputs the kinds read (kinds_inputs), as Base records an image's includes in its header, and its
# rows. Returns the kinds, their lines (a DartThrow's or DartAbstract's dart line, a NoCounterpart's table row and
# reason), and "hit" or "miss".
function progress_kinds(S, cache::String)
    if isfile(cache)
        local R = Dict{String,Symbol}()
        local L = Dict{String,String}()
        for l in eachline(cache)
            startswith(l, "#input\t") && continue
            local f = split(l, '\t')
            R[f[1]] = Symbol(f[2]); length(f) > 2 && (L[f[1]] = f[3])
        end
        return R, L, "hit"
    end
    local es = [x for x in WasmTarget.REGISTRY if x isa WasmTarget.ParityEntry && WasmTarget._within(x.mod, WasmTarget)]
    local decls = Skeleton.anchored_decls(S)
    local R, L = no_counterpart_kinds(Skeleton.dart_kinds(WasmTarget.rejection_only_kinds(es), decls)..., es, decls,
                                      no_counterpart_tables(WasmTarget))
    local inputs = kinds_inputs()
    local tmp = cache * ".$(getpid())"
    open(tmp, "w") do io
        for (p, id) in inputs
            println(io, "#input\t", p, '\t', id)
        end
        for (a, k) in R
            println(io, a, '\t', k, haskey(L, a) ? "\t" * L[a] : "")
        end
    end
    mv(tmp, cache; force = true)
    # the newest sixteen kept
    local old = sort!(filter(f -> endswith(f, ".tsv"), readdir(dirname(cache); join = true)); by = mtime, rev = true)
    foreach(rm, old[17:end])
    return R, L, "miss"
end

# ---- NoCounterpart: unreachable by construction (the lead's ruling, 2026-11-26, a D22 default told to Dale) ----------
# A definition whose own signature holds a type no value inhabits, a type a NoCounterpart table registers, can never
# be called: Julia has no counterpart for what it takes (D6: the wrong call cannot be written). Its kind is
# NoCounterpart, reported beside DartAbstract and never counted ported; every other definition that never returns
# stays Internal, "to triage". The type is read from the method's own signature and the tables, never from a name.
#
# A NoCounterpart table: a const tuple of rows `key => (counterpart, why)` bound in WasmTarget or one of its modules
# (src/julia/kernel.jl's KERNEL_TYPES the first, `(library, name) => ("NoCounterpart", why)`), its counterpart a type
# or the spelling of one in the table's module, its why the reason (no_counterpart_rejection's one source, D5). A row
# registers its counterpart when that is a struct no value inhabits: one with a field of type Union{}, the type of no
# value (NoCounterpart's own construction, src/julia/kernel.jl:14, since Julia refuses Union{} as a parameter's type).
# A sibling table beside KERNEL_TYPES, rows of the same form, is read the same way with no edit here.
const NoCounterpartRow = NamedTuple{(:table, :type, :name, :why),Tuple{String,DataType,String,String}}

# a struct no value inhabits: a field whose type is Union{}
uninhabited_struct(@nospecialize(T))::Bool =
    T isa DataType && isstructtype(T) && !isabstracttype(T) && any(i -> fieldtype(T, i) === Union{}, 1:fieldcount(T))

# a table's row `key => (counterpart, why)`
_no_counterpart_row(@nospecialize(r))::Bool =
    r isa Pair && r.second isa Tuple && length(r.second) == 2 && (r.second[1] isa AbstractString || r.second[1] isa Type) &&
    r.second[2] isa AbstractString

# the type a row's counterpart names in the table's module `m`: a type, or a (dotted) name bound there; any other
# spelling (`planned: <row>`, a Union's text) names no struct, so no row of this kind
function _no_counterpart_type(m::Module, @nospecialize(c))
    c isa Type && return c
    occursin(r"^[A-Za-z_]\w*(\.[A-Za-z_]\w*)*$", c) || return nothing
    local v = m
    for p in split(c, '.')
        (v isa Module && isdefined(v, Symbol(p))) || return nothing
        v = getglobal(v, Symbol(p))
    end
    return v isa Type ? v : nothing
end

# a row's name: a key's last string (KERNEL_TYPES' dart type name), else the key itself
_no_counterpart_name(@nospecialize(k))::String =
    k isa AbstractString ? String(k) : k isa Tuple && !isempty(k) && last(k) isa AbstractString ? String(last(k)) : string(k)

# every row of every NoCounterpart table bound in `root` or a module it declares, each with the uninhabited type it
# registers
function no_counterpart_tables(root::Module)::Vector{NoCounterpartRow}
    local rows = NoCounterpartRow[]
    local seen = Set{Module}()
    local walk(m::Module) = begin
        m in seen && return
        push!(seen, m)
        for s in names(m; all = true)
            (isdefined(m, s) && isconst(m, s)) || continue
            local v = getglobal(m, s)
            if v isa Module
                v !== m && parentmodule(v) === m && walk(v)
                continue
            end
            (v isa Tuple && !isempty(v) && all(_no_counterpart_row, v)) || continue
            for r in v
                local T = _no_counterpart_type(m, r.second[1])
                (T !== nothing && uninhabited_struct(T)) || continue
                push!(rows, (table = "$m.$s", type = T, name = _no_counterpart_name(r.first), why = String(r.second[2])))
            end
        end
    end
    walk(root)
    return rows
end

# the kinds `kinds` (and their lines `lines`) with each Internal anchor whose every method's own signature holds a
# parameter of a type `tables` registers made NoCounterpart, its line the row's reason: the one row registering the
# type, or, where several rows register it (KERNEL_TYPES' NoCounterpart, one struct for each Kernel node Julia has no
# counterpart for), the rows its dart declaration's parameters name (`decls`, the dart reader's). `entries` are the
# @parity entries rejection_only_kinds read (each with `anchor`, `ported` and `methods`)
function no_counterpart_kinds(kinds::Dict{String,Symbol}, lines::Dict{String,String}, entries::AbstractVector,
                              decls::AbstractDict, tables::AbstractVector)::Tuple{Dict{String,Symbol},Dict{String,String}}
    local out, ls = copy(kinds), copy(lines)
    local types = Set{DataType}(r.type for r in tables)
    local ms = Dict{String,Vector{Method}}()
    for e in entries
        e.ported && append!(get!(ms, e.anchor, Method[]), e.methods)
    end
    # the registered types a method's own signature holds, as a parameter's type
    local held(m::Method) = DataType[p for p in Base.unwrap_unionall(m.sig).parameters[2:end] if p isa DataType && p in types]
    for (a, k) in kinds
        k === :Internal || continue
        local mm = get(ms, a, Method[])
        isempty(mm) && continue
        local hs = map(held, mm)
        all(!isempty, hs) || continue
        out[a] = :NoCounterpart
        local d = get(decls, a, nothing)
        local named = d === nothing ? Set{String}() : Set{String}(t.text for t in d.params)
        local why = String[]
        for T in unique(reduce(vcat, hs))
            local rs = [r for r in tables if r.type === T]
            length(rs) > 1 && (rs = [r for r in rs if r.name in named])
            isempty(rs) && push!(why, "$T: no row of the tables registering it is a type its dart declaration names")
            append!(why, ("$(r.table) $(r.name): $(r.why)" for r in rs))
        end
        ls[a] = replace(join(why, " | "), r"[\t\n]" => " ")
    end
    return out, ls
end

# the files of the tree the kinds read, each by its path and its id (dev/cache_key.sh --ids, the one definition:
# a file's blob id, a directory's listing's, as Base reads a directory include): every include and
# include_dependency of each image loaded here whose package lies in the tree (WasmTarget, its interpreter),
# read from the image's header as Base records them (julia/base/loading.jl:3657 parse_cache_header), and every
# file the reader read (Skeleton.INPUTS, read_input). dev/cache_key.sh's `--fresh` compares them again, as
# Base's any_includes_stale (loading.jl:3994) compares an image's includes. An image of the tree loaded from
# no cache file, an include outside the tree, or no input at all is refused, located: a record missing a file
# would serve kinds that file changed (D9).
function kinds_inputs()::Vector{Tuple{String,String}}
    local root = Skeleton.ROOT
    local under(f) = startswith(normpath(f), root)
    local files = Set{String}()
    for (id, o) in Base.pkgorigins
        local m = get(Base.loaded_modules, id, nothing)
        (m === nothing || pkgdir(m) === nothing || !under(pkgdir(m) * "/")) && continue
        o.cachepath === nothing && error("progress_kinds: $(id.name) was loaded from no image, so the files it read are not recorded")
        local incs = Base.parse_cache_header(o.cachepath)[2][1]
        for chi in incs
            local f = normpath(chi.filename)
            under(f) || error("progress_kinds: $(id.name)'s image records $(chi.filename), outside the tree $root")
            push!(files, relpath(f, root))
        end
    end
    for f in Skeleton.INPUTS
        under(f) || continue          # a pinned checkout's file: keyed by the checkout's head
        push!(files, relpath(normpath(f), root))
    end
    isempty(files) && error("progress_kinds: the kinds read no recorded input")
    local paths = sort!(collect(files))
    local rows = readlines(pipeline(Cmd(`bash dev/cache_key.sh --ids`; dir = root); stdin = IOBuffer(join(paths, '\n') * '\n')))
    length(rows) == length(paths) || error("progress_kinds: $(length(paths)) inputs gave $(length(rows)) ids")
    return [(String(a), String(b)) for (a, b) in (split(r, '\t') for r in rows)]
end

# the src progress line's counts, read once (dev/src_progress.sh's julia, and the ratchet's L208 in its own
# process, which has WasmTarget and the generator loaded): the anchored total (each definition the generator
# counts in scope), the ported (a counted anchor src fills, no @unported entry left at it), and of the ported
# those whose kind (progress_kinds) is Internal (inference finds no return), Guard (it returns nothing past a
# guard that rejects, A91S1), a gap (Unported, Unquarantined), DartAbstract, DartThrow and NoCounterpart (a parameter
# typed by a NoCounterpart table's uninhabited type: unreachable by construction), and whether the kinds were the cache's
function progress_counts(S, cache::String)
    local counted = Set(Skeleton.anchor(f, d) for f in Skeleton.scope() for d in S.decls[f] if Skeleton.counted(d))
    local e = [x for x in WasmTarget.REGISTRY if x isa WasmTarget.ParityEntry && WasmTarget._within(x.mod, WasmTarget) && x.anchor in counted]
    local stubbed = Set(x.anchor for x in e if !x.ported)
    local ported = setdiff(Set(x.anchor for x in e), stubbed)
    local R, _, hit = progress_kinds(S, cache)
    local k(a) = get(R, a, :body)
    return (length(counted), length(ported), count(a -> k(a) === :Internal, ported), count(a -> k(a) === :Guard, ported),
            count(a -> k(a) in (:Unported, :Unquarantined), ported), count(a -> k(a) === :DartAbstract, ported),
            count(a -> k(a) === :DartThrow, ported), count(a -> k(a) === :NoCounterpart, ported), hit)
end
