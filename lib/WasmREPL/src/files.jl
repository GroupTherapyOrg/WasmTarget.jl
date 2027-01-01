# The page's files, in memory, as Emscripten's MEMFS keeps them: what libuv (`uv_fs_*`, `jl_fs_*`) and Julia's own streams (`ios_*`) ask of
# an operating system. A page starts with `/tmp` and an empty home, and what is written stays until it closes.

"A file, a folder or a link."
mutable struct PageFile; const bytes::Vector{UInt8}; const dir::Bool; const link::Union{Nothing,String}; mode::UInt32; changed::Float64; const id::Int; names::Int; end
"A file that is open: where it is read and written."
mutable struct OpenFile; const file::PageFile; at::Int; const reads::Bool; const writes::Bool; const appends::Bool; end
const FILES = Dict{String,PageFile}()                        # by whole path
const STREAMS = IdDict{Any,Int}()                            # of a stream's `ios` bytes, its descriptor
const OPEN_FILES = Dict{Int,OpenFile}()                      # by descriptor
const LISTS = Dict{Int,Vector{String}}()                     # the folders being listed one name at a time
"What the last request of libuv's came to: its number, a path, names not yet given; and the file last asked about."
mutable struct Request; number::Int; path::String; names::Vector{String}; about::PageFile; cwd::String; made::Int; end
const REQUEST = Request(0, "", String[], PageFile(UInt8[], true, nothing, UInt32(0), 0.0, 0, 1), "/home/web_user", 2)
next_number()::Int = (REQUEST.made += 1)
new_file(dir::Bool, link::Union{Nothing,String} = nothing, mode::Int = dir ? 493 : 420)::PageFile =
    PageFile(UInt8[], dir, link, (mode | (link !== nothing ? 0xa000 : dir ? 0x4000 : 0x8000)) % UInt32, time(), next_number(), 1)
"`/dev/null`: what is written there is gone."
const DEV_NULL = PageFile(UInt8[], false, nothing, 0x000021b6, 0.0, 0, 1)      # (a device, by its mode)
"What a page's files are as it starts, beside its empty folders: a path, then what is in it, and so on. The `Project.toml` of each standard library."
const START_FILES = Ref(String[])
function start_files!()::Nothing
    isempty(FILES) || return nothing
    for p in ("/", "/tmp", "/home", "/home/web_user", "/home/web_user/.julia", "/home/web_user/.julia/registries", REGISTRY); FILES[p] = new_file(true); end
    FILES["/dev"] = new_file(true); FILES["/dev/null"] = DEV_NULL
    local fs = START_FILES[]
    for k in 1:2:length(fs)
        local p = fs[k]
        local up = folder(p); local missing_ = String[]
        while !haskey(FILES, up); push!(missing_, up); up = folder(up); end
        for d in missing_; FILES[d] = new_file(true); end
        local f = FILES[p] = new_file(false)
        append!(f.bytes, codeunits(fs[k+1]))
    end
    for (p, f) in FILES; !f.dir && stays(p) && (KEPT[p] = (f.id, f.changed)); end
    return nothing
end
"The folder whose files come over the network as each is first read (Emscripten's lazy files): Julia's registry of packages, which Pkg then reads as its own."
const REGISTRY = "/home/web_user/.julia/registries/General"
const REGISTRY_FROM = "https://cdn.jsdelivr.net/gh/JuliaRegistries/General@master"
# (jsDelivr gives each file the registry has, but refuses one it has not, for the repository's size, instead of saying so: then GitHub is asked)
const REGISTRY_TOO = "https://raw.githubusercontent.com/JuliaRegistries/General/master"
const PACKAGE_FILES = ["Package", "Versions", "Deps", "WeakDeps", "Compat", "WeakCompat"]
const NOT_THERE = Set{String}()
"The file at a whole path, or nothing."
function file_at(p::String)::Union{Nothing,PageFile}
    local f = get(FILES, p, nothing)
    f === nothing && startswith(p, REGISTRY) && endswith(p, ".toml") && p != "/home/web_user/.julia/registries/General.toml" && !(p in NOT_THERE) || return f
    occursin("/.", SubString(p, ncodeunits(REGISTRY) + 1)) && return f      # (the registry has none)
    local name = p[ncodeunits(REGISTRY)+1:end]
    if endswith(name, "/Package.toml")                       # (Pkg reads the other five next)
        fetch_ahead(join([string(REGISTRY_FROM, name[1:end-12], f, ".toml ", REGISTRY_TOO, name[1:end-12], f, ".toml") for f in PACKAGE_FILES], '\n'))
    end
    local bytes = fetched(string(REGISTRY_FROM, name), string(REGISTRY_TOO, name))
    bytes === nothing && (push!(NOT_THERE, p); return nothing)
    f = FILES[p] = new_file(false)
    append!(f.bytes, bytes)
    return f
end
@noinline host_fetch()::Int32 = ccall((:fetch, "julia_fast"), Int32, ())
@noinline host_word(at::Int32)::Int32 = ccall((:word, "julia_fast"), Int32, (Int32,), at)
@noinline host_ahead()::Nothing = ccall((:ahead, "julia_fast"), Cvoid, ())
"Tell the browser of files that will be asked for one after the other, for it to get side by side: each on a line, with where else it may be."
function fetch_ahead(urls::String)::Nothing
    FAST[] || return nothing
    for b in codeunits(urls); host_byte(Int32(b)); end
    return host_ahead()
end
"What a browser is given at an address, or nothing where there is no such file; a download that fails is an error. `other`: who is asked then."
function fetched(url::String, other::String = "")::Union{Nothing,Vector{UInt8}}
    FAST[] || return nothing
    for b in codeunits(url); host_byte(Int32(b)); end
    local n = Int(host_fetch())
    n == -1 && return nothing                                # (the server has no such file)
    n < 0 && startswith(url, "package:") && return nothing   # (then there is its source)
    n < 0 && (isempty(other) ? err(:ErrorException, string("could not download ", url)) : return fetched(other))
    local out = Vector{UInt8}(undef, n)
    for at in 0:4:n-1
        local w = host_word(Int32(at)) % UInt32
        for k in 0:3; at + k < n && (out[at+k+1] = (w >> (8k)) % UInt8); end
    end
    return out
end
# ---- files that stay ------------------------------------------------------------------------------------------------------------------------------

# What a program leaves in its home folder is there on the next visit, as Emscripten's IDBFS does it: the browser is given each file that changed
# after a run, and gives them all back before the next page's first. The registry is not among them: it comes over the network, always as new as it is.
const HOME = "/home/web_user/"
const KEPT = Dict{String,Tuple{Int,Float64}}()               # by path: which file the browser has, and from when
stays(p::String)::Bool = startswith(p, HOME) && !startswith(p, REGISTRY)
@noinline host_keep(what::Int32)::Nothing = ccall((:keep, "julia_fast"), Cvoid, (Int32,), what)
function keep_files!()::Nothing
    FAST[] && !isempty(FILES) || return nothing
    for (p, f) in FILES
        !f.dir && f.link === nothing && stays(p) && get(KEPT, p, (0, 0.0)) != (f.id, f.changed) || continue
        KEPT[p] = (f.id, f.changed)
        for b in codeunits(p); host_byte(Int32(b)); end
        host_keep(Int32(0))
        for b in f.bytes; host_byte(Int32(b)); end
        host_keep(Int32(1))
    end
    # a folder with nothing in it, by its path and a slash
    local empty_ = Set{String}()
    for (p, f) in FILES; f.dir && stays(p) && push!(empty_, p); end
    for p in keys(FILES); delete!(empty_, folder(p)); end
    for p in empty_
        local named = string(p, '/')
        haskey(KEPT, named) && continue
        KEPT[named] = (0, 0.0)
        for b in codeunits(named); host_byte(Int32(b)); end
        host_keep(Int32(0)); host_keep(Int32(1))
    end
    for p in collect(keys(KEPT))
        (endswith(p, '/') ? p[1:end-1] in empty_ : haskey(FILES, p)) && continue
        delete!(KEPT, p)
        for b in codeunits(p); host_byte(Int32(b)); end
        host_keep(Int32(0)); host_keep(Int32(2))
    end
    return nothing
end
"A file of an earlier visit."
function restore_file!(p::String, bytes::Vector{UInt8})::Nothing
    start_files!()
    stays(p) || return nothing
    local up = folder(p); local missing_ = String[]
    while !haskey(FILES, up); push!(missing_, up); up = folder(up); end
    for d in missing_; FILES[d] = new_file(true); end
    endswith(p, '/') && (KEPT[p] = (0, 0.0); return nothing)      # (a folder with nothing in it)
    local f = FILES[p] = new_file(false)
    append!(f.bytes, bytes)
    KEPT[p] = (f.id, f.changed)
    return nothing
end
"The checksum CRC-32C (`jl_crc32c`), a byte at a time by a table."
function crc32c(crc::UInt32, p::PPtr, n::Int)::UInt32
    if isempty(CRC_TABLE)
        for i in 0:255
            local c = UInt32(i)
            for _ in 1:8; c = c & 1 == 1 ? (c >> 1) ⊻ 0x82f63b78 : c >> 1; end
            push!(CRC_TABLE, c)
        end
    end
    local c = ~crc
    for i in 0:n-1; c = CRC_TABLE[((c ⊻ get_byte(p.base, p.at + i)) & 0xff) + 1] ⊻ (c >> 8); end
    return ~c
end
const CRC_TABLE = UInt32[]

"A path from the root, with no `.`, `..` or link left in it; the last name's own link is kept unless `follow`."
function whole_path(p::String, follow::Bool = true, deep::Int = 0)::String
    start_files!()
    local parts = split(startswith(p, '/') ? p : string(REQUEST.cwd, '/', p), '/'; keepempty = false)
    local out = String[]
    for (i, x) in enumerate(parts)
        x == "." && continue
        x == ".." && (isempty(out) || pop!(out); continue)
        push!(out, String(x))
        local here = string('/', join(out, '/'))
        local f = get(FILES, here, nothing)
        (f === nothing || f.link === nothing || i == length(parts) && !follow || deep > 8) && continue
        local to = f.link::String
        pop!(out)
        out = String[String(y) for y in split(whole_path(startswith(to, '/') ? to : string('/', join(out, '/'), '/', to), true, deep + 1), '/'; keepempty = false)]
    end
    return string('/', join(out, '/'))
end
folder(p::String)::String = (local i = findlast('/', p)::Int; i == 1 ? "/" : p[1:prevind(p, i)])
is_folder(p::String)::Bool = (local f = file_at(p); f !== nothing && f.dir)
"The names in a folder."
function names_in(p::String)::Vector{String}
    local head = p == "/" ? "/" : string(p, '/')
    return sort!(String[k[ncodeunits(head)+1:end] for k in keys(FILES) if k != "/" && startswith(k, head) && !occursin('/', SubString(k, ncodeunits(head) + 1))])
end
"Open a file: its descriptor, or an error's number, below 0."
function open_file(path::String, reads::Bool, writes::Bool, makes::Bool, empties::Bool, appends::Bool = false, only_new::Bool = false, mode::Int = 420)::Int
    isempty(path) && return Base.UV_ENOENT
    local p = whole_path(path)
    local f = file_at(p)
    if f === nothing
        makes || return Base.UV_ENOENT
        is_folder(folder(p)) || return haskey(FILES, folder(p)) ? Base.UV_ENOTDIR : Base.UV_ENOENT
        endswith(path, '/') && return Base.UV_EISDIR
        f = FILES[p] = new_file(false, nothing, mode)
    else
        only_new && return Base.UV_EEXIST
        f.dir && writes && return Base.UV_EISDIR
        empties && (empty!(f.bytes); f.changed = time())
    end
    local n = next_number()
    OPEN_FILES[n] = OpenFile(f, 0, reads, writes, appends)
    return n
end
"Up to `n` bytes from where the file is read, put at `to`; how many."
function read_file!(o::OpenFile, to::PPtr, n::Int)::Int
    local k = max(0, min(n, length(o.file.bytes) - o.at))
    for i in 1:k; set_byte!(to.base, to.at + i - 1, o.file.bytes[o.at+i]); end
    o.at += k
    return k
end
write_byte!(o::OpenFile, u::UInt8)::Nothing = (o.file === DEV_NULL && return nothing; local b = o.file.bytes; while length(b) < o.at; push!(b, 0x00); end; o.at == length(b) ? push!(b, u) : (b[o.at+1] = u); o.at += 1; nothing)
function write_file!(o::OpenFile, from::PPtr, n::Int)::Int
    o.appends && (o.at = length(o.file.bytes))
    for i in 1:n; write_byte!(o, get_byte(from.base, from.at + i - 1)); end
    o.file.changed = time()
    return n
end
function resize_file!(f::PageFile, n::Int)::Nothing
    local had = length(f.bytes)
    resize!(f.bytes, n)
    for i in had+1:n; f.bytes[i] = 0x00; end
    f.changed = time()
    return nothing
end
"The bytes up to and with the next `delim`, or all that are left."
function read_until!(o::OpenFile, delim::UInt8, most::Int = typemax(Int))::Vector{UInt8}
    local out = UInt8[]; local b = o.file.bytes
    while o.at < length(b) && length(out) < most
        local u = b[o.at += 1]
        push!(out, u)
        u == delim && break
    end
    return out
end
function byte_vector(T::PData, b::Vector{UInt8})::PObj
    local m = new_mem(T_.MemoryUInt8, length(b))
    copyto!(m.b, 1, b, 1, length(b))
    return PObj(T, Any[ref_to(m), PTuple(Any[length(b)])])
end
"""The packages of a registry's index from the byte after `at`: for each its UUID, name and path. Nothing where a line is not of the form
`uuid = { name = "Name", path = "N/Name" }`."""
function registry_index(text::String, at::Int)::Union{Nothing,PSvec}
    local out = Any[]; local n = ncodeunits(text); local i = at + 1
    while i <= n
        local j = i
        while j <= n && codeunit(text, j) != 0x0a; j += 1; end
        if j > i
            local u = UInt128(0); local digits = 0
            j - i > 60 || return nothing
            for k in i:i+35
                local b = codeunit(text, k)
                b == 0x2d && continue
                local h = 0x30 <= b <= 0x39 ? b - 0x30 : 0x61 <= b <= 0x66 ? b - 0x57 : 0xff
                h == 0xff && return nothing
                u = u << 4 | h; digits += 1
            end
            digits == 32 && SubString(text, i + 36, i + 48) == " = { name = \"" || return nothing
            local e = i + 49
            while e < j && codeunit(text, e) != 0x22; e += 1; end
            e + 10 < j && SubString(text, e, e + 10) == "\", path = \"" && SubString(text, j - 3, j - 1) == "\" }" || return nothing
            push!(out, u); push!(out, String(SubString(text, i + 49, e - 1))); push!(out, String(SubString(text, e + 11, j - 4)))
        end
        i = j + 1
    end
    return PSvec(out)
end
failed(code::Int)::Int32 = (ERRNO[] = Int32(-code); Int32(-1))
"Write a C string and its end where a program made room for it, as libuv does: the room it needs where there is too little."
function put_text(text::String, out::PPtr, size::PPtr)::Int32
    local room = count_of(load(size, T_.prims[9]::PData, 0)); local n = ncodeunits(text)
    store!(size, T_.prims[9]::PData, UInt64(n + (room <= n)), 0)
    room <= n && return Int32(Base.UV_ENOBUFS)
    for i in 1:n; set_byte!(out.base, out.at + i - 1, codeunit(text, i)); end
    return Int32(0)
end

"A call on one of Julia's own streams (support/ios.c)."
function stream_call(n::Symbol, a::Vector{Any})
    if n === :ios_file
        local fd = open_file(c_string(as_ptr(a[3])), flag(a[4]), flag(a[5]), flag(a[6]), flag(a[7]))
        fd < 0 && (failed(fd); return PPtr(a[1]::PData, nothing, 0))
        STREAMS[as_ptr(a[2]).base] = fd
        return as_ptr(a[2])
    elseif n === :ios_fd
        STREAMS[as_ptr(a[2]).base] = count_of(a[3])
        return as_ptr(a[2])
    elseif n === :ios_putc
        local to = stream(a[3])
        to === nothing && return Int32(-1)
        to.appends && (to.at = length(to.file.bytes))
        write_byte!(to, prim_bits(a[2]) % UInt8)
        return Int32(1)
    end
    if n === :ios_copyuntil
        local to, from = stream(a[2]), stream(a[3]); local delim = prim_bits(a[4]) % UInt8
        (to === nothing || from === nothing) && return UInt64(0)
        local b = read_until!(from, delim); local all = length(b)
        !flag(a[5]) && !isempty(b) && last(b) == delim && pop!(b)
        for u in b; write_byte!(to, u); end
        return UInt64(all)
    end
    local key = as_ptr(a[2]).base
    local o = stream(a[2])
    if n === :ios_isopen
        return Int32(o !== nothing)
    elseif n === :ios_close
        o === nothing || (delete!(OPEN_FILES, STREAMS[key]); delete!(STREAMS, key))
        return Int32(0)
    elseif n === :jl_ios_fd
        return o === nothing ? -1 : STREAMS[key]
    end
    o === nothing && return n === :ios_get_writable || n === :ios_get_readable ? Int32(0) : n === :ios_eof_blocking ? Int32(1) : err(:ErrorException, "the file is closed")
    local left = max(0, length(o.file.bytes) - o.at)
    n === :ios_flush && return Int32(0)
    n === :ios_get_writable && return Int32(o.writes)
    n === :ios_get_readable && return Int32(o.reads)
    n === :ios_pos && return o.at
    n === :ios_filesize && return length(o.file.bytes)
    n === :ios_eof_blocking && return Int32(left == 0)
    n === :jl_nb_available && return Int32(left)
    n === :ios_fillbuf && return left
    if n === :ios_seek
        count_of(a[3]) < 0 && return -1
        o.at = count_of(a[3]); return 0
    elseif n === :ios_seek_end
        o.at = length(o.file.bytes); return 0
    elseif n === :ios_skip
        o.at + count_of(a[3]) < 0 && return -1
        o.at += count_of(a[3]); return 0
    elseif n === :ios_trunc
        o.writes || return Int32(1)
        resize_file!(o.file, count_of(a[3])); return Int32(0)
    elseif n === :ios_write
        return UInt64(o.writes ? write_file!(o, as_ptr(a[3]), count_of(a[4])) : 0)
    elseif n === :ios_read || n === :ios_readall
        return UInt64(read_file!(o, as_ptr(a[3]), count_of(a[4])))
    elseif n === :ios_getc || n === :ios_peekc
        left == 0 && return Int32(-1)
        n === :ios_getc && (o.at += 1)
        return Int32(o.file.bytes[n === :ios_getc ? o.at : o.at + 1])
    elseif n === :jl_ios_buffer_n
        return Int32(left < count_of(a[3]))
    elseif n === :jl_ios_get_nbyte_int
        local u = UInt64(0)
        for i in 1:count_of(a[3]); u |= UInt64(o.file.bytes[o.at+i]) << (8(i - 1)); end
        o.at += count_of(a[3])
        return u
    elseif n === :jl_take_buffer
        return byte_vector(a[1]::PData, copy(o.file.bytes))
    elseif n === :jl_readuntil
        local b = read_until!(o, prim_bits(a[3]) % UInt8); local cut = count_of(a[5])
        if cut > 0 && !isempty(b) && last(b) == prim_bits(a[3]) % UInt8
            pop!(b)
            cut == 2 && !isempty(b) && last(b) == 0x0d && pop!(b)
        end
        return flag(a[4]) ? String(b) : byte_vector(a[1]::PData, b)
    elseif n === :jl_readuntil_buf
        local b = read_until!(o, prim_bits(a[3]) % UInt8, count_of(a[5])); local to = as_ptr(a[4])
        for i in eachindex(b); set_byte!(to.base, to.at + i - 1, b[i]); end
        return UInt64(length(b))
    end
    err(:ErrorException, string("the page has no C function `", n, "`"))
end
function stream(@nospecialize(x))::Union{Nothing,OpenFile}
    local fd = get(STREAMS, as_ptr(x).base, 0)
    return fd == 0 ? nothing : get(OPEN_FILES, fd, nothing)
end
"What `stat` found, read a field at a time from the file last asked about."
function stat_field(n::Symbol)
    local f = REQUEST.about
    n === :jl_stat_dev ? UInt32(1) : n === :jl_stat_ino ? f.id % UInt32 : n === :jl_stat_mode ? f.mode : n === :jl_stat_nlink ? f.names % UInt32 :
    n === :jl_stat_uid || n === :jl_stat_gid || n === :jl_stat_rdev ? UInt32(0) : n === :jl_stat_size ? UInt64(f.link === nothing ? length(f.bytes) : ncodeunits(f.link::String)) :
    n === :jl_stat_blksize ? UInt64(4096) : n === :jl_stat_blocks ? UInt64(cld(length(f.bytes), 512)) : f.changed
end
free_name(like::String)::String = (while true; local p = string(like[1:prevind(like, ncodeunits(like) - 5)], join(rand(['a':'z'; 'A':'Z'; '0':'9'], 6))); haskey(FILES, whole_path(p)) || return p; end)

"A call on files by path or descriptor: libuv's, and Julia's over it (jl_uv.c, sys.c)."
function file_call(n::Symbol, a::Vector{Any})
    start_files!()
    if startswith(String(n), "jl_stat_")
        return stat_field(n)
    elseif n === :jl_stat || n === :jl_lstat || n === :jl_fstat
        local o = n === :jl_fstat ? get(OPEN_FILES, count_of(a[2]), nothing) : nothing
        local p = n === :jl_fstat ? "" : c_string(as_ptr(a[2]))
        local f = o !== nothing ? o.file : isempty(p) ? nothing : file_at(whole_path(p, n === :jl_stat))
        f === nothing && return Int32(n === :jl_fstat ? Base.UV_EBADF : Base.UV_ENOENT)
        REQUEST.about = f
        return Int32(0)
    elseif n === :jl_fs_access
        return Int32(file_at(whole_path(c_string(as_ptr(a[2])))) !== nothing ? 0 : Base.UV_ENOENT)
    elseif n === :uv_cwd || n === :uv_os_tmpdir || n === :uv_os_homedir
        return put_text(n === :uv_cwd ? REQUEST.cwd : n === :uv_os_tmpdir ? "/tmp" : "/home/web_user", as_ptr(a[2]), as_ptr(a[3]))
    elseif n === :uv_chdir
        local p = whole_path(c_string(as_ptr(a[2])))
        is_folder(p) || return Int32(haskey(FILES, p) ? Base.UV_ENOTDIR : Base.UV_ENOENT)
        REQUEST.cwd = p
        return Int32(0)
    elseif n === :uv_fs_get_result
        return REQUEST.number
    elseif n === :jl_uv_fs_t_path || n === :jl_uv_fs_t_ptr
        return PPtr(a[1]::PData, REQUEST.path, 0)
    elseif n === :uv_fs_req_cleanup
        return nothing
    elseif n === :uv_fs_open
        local w = count_of(a[5]); local F = Base.Filesystem; local way = w & 3
        local fd = open_file(c_string(as_ptr(a[4])), way != F.JL_O_WRONLY, way != F.JL_O_RDONLY, w & F.JL_O_CREAT != 0, w & F.JL_O_TRUNC != 0, w & F.JL_O_APPEND != 0, w & F.JL_O_EXCL != 0, count_of(a[6]))
        REQUEST.number = fd
        return Int32(min(fd, 0))
    elseif n === :uv_fs_mkdir
        local p = whole_path(c_string(as_ptr(a[4])))
        haskey(FILES, p) && return Int32(Base.UV_EEXIST)
        is_folder(folder(p)) || return Int32(Base.UV_ENOENT)
        FILES[p] = new_file(true)
        return Int32(0)
    elseif n === :uv_fs_mkdtemp
        local p = free_name(c_string(as_ptr(a[4])))
        is_folder(folder(whole_path(p))) || return Int32(Base.UV_ENOENT)
        FILES[whole_path(p)] = new_file(true, nothing, 448)
        REQUEST.path = p
        return Int32(0)
    elseif n === :mkstemp
        local at = as_ptr(a[2]); local p = free_name(c_string(at))
        local fd = open_file(p, true, true, true, false, false, true, 384)
        fd < 0 && return failed(fd)
        for i in 1:ncodeunits(p); set_byte!(at.base, at.at + i - 1, codeunit(p, i)); end
        return Int32(fd)
    elseif n === :uv_fs_rmdir
        local p = whole_path(c_string(as_ptr(a[4])))
        is_folder(p) || return Int32(haskey(FILES, p) ? Base.UV_ENOTDIR : Base.UV_ENOENT)
        isempty(names_in(p)) || return Int32(Base.UV_ENOTEMPTY)
        delete!(FILES, p)
        return Int32(0)
    elseif n === :uv_fs_scandir || n === :jl_uv_fs_opendir
        local p = whole_path(c_string(as_ptr(a[n === :uv_fs_scandir ? 4 : 2])))
        is_folder(p) || return Int32(haskey(FILES, p) ? Base.UV_ENOTDIR : Base.UV_ENOENT)
        local names = names_in(p)
        if n === :jl_uv_fs_opendir
            local k = next_number()
            LISTS[k] = names
            store!(as_ptr(a[3]), T_.PtrNothing, PPtr(T_.PtrNothing, nothing, k), 0)
            return Int32(0)
        end
        REQUEST.path = p; REQUEST.names = names
        return Int32(length(names))
    elseif n === :uv_fs_scandir_next
        isempty(REQUEST.names) && return Int32(Base.UV_EOF)
        local name = popfirst!(REQUEST.names); local into = as_ptr(a[3])
        local f = FILES[REQUEST.path == "/" ? string('/', name) : string(REQUEST.path, '/', name)]
        local T = pointee(into); local ts = field_types(T)
        store!(into, T, PObj(T, Any[PPtr(ts[1]::PData, name, 0), Int32(f.link !== nothing ? 3 : f.dir ? 2 : 1)]), 0)
        return Int32(0)
    elseif n === :jl_uv_fs_readdir1
        local names = LISTS[as_ptr(a[2]).at]
        return isempty(names) ? nothing : popfirst!(names)
    elseif n === :jl_uv_fs_closedir
        delete!(LISTS, as_ptr(a[2]).at)
        return Int32(0)
    elseif n === :uv_fs_realpath || n === :uv_fs_readlink
        local p = whole_path(c_string(as_ptr(a[4])), n === :uv_fs_realpath); local f = file_at(p)
        f === nothing && return Int32(Base.UV_ENOENT)
        n === :uv_fs_readlink && f.link === nothing && return Int32(Base.UV_EINVAL)
        REQUEST.path = n === :uv_fs_realpath ? p : f.link::String
        return Int32(0)
    elseif n === :jl_fs_unlink
        local p = whole_path(c_string(as_ptr(a[2])), false); local f = file_at(p)
        f === nothing && return Int32(Base.UV_ENOENT)
        f.dir && return Int32(Base.UV_EPERM)
        f.names -= 1
        delete!(FILES, p)
        return Int32(0)
    elseif n === :jl_fs_rename
        return move_file(whole_path(c_string(as_ptr(a[2])), false), whole_path(c_string(as_ptr(a[3])), false))
    elseif n === :jl_fs_copyfile || n === :jl_fs_hardlink
        local f = file_at(whole_path(c_string(as_ptr(a[2])))); local q = whole_path(c_string(as_ptr(a[3])))
        f === nothing && return Int32(Base.UV_ENOENT)
        is_folder(folder(q)) || return Int32(Base.UV_ENOENT)
        f.dir && return Int32(n === :jl_fs_hardlink ? Base.UV_EPERM : Base.UV_EISDIR)
        if n === :jl_fs_hardlink
            haskey(FILES, q) && return Int32(Base.UV_EEXIST)
            f.names += 1; FILES[q] = f
            return Int32(0)
        end
        local g = get!(() -> new_file(false), FILES, q)
        append!(empty!(g.bytes), copy(f.bytes)); g.mode = f.mode; g.changed = time()
        return Int32(0)
    elseif n === :jl_fs_symlink
        local q = whole_path(c_string(as_ptr(a[3])), false)
        haskey(FILES, q) && return Int32(Base.UV_EEXIST)
        FILES[q] = new_file(false, c_string(as_ptr(a[2])))
        return Int32(0)
    elseif n === :jl_fs_chmod
        local f = file_at(whole_path(c_string(as_ptr(a[2]))))
        f === nothing && return Int32(Base.UV_ENOENT)
        f.mode = (f.mode & ~UInt32(0o7777)) | (count_of(a[3]) & 0o7777) % UInt32
        return Int32(0)
    elseif n === :jl_fs_chown
        return Int32(file_at(whole_path(c_string(as_ptr(a[2])))) !== nothing ? 0 : Base.UV_ENOENT)
    end
    # the rest are about a file that is open
    local at = n === :uv_fs_ftruncate || n === :uv_fs_futime ? 4 : 2
    local fd = count_of(a[at]); local o = get(OPEN_FILES, fd, nothing)
    o === nothing && return n === :jl_lseek ? -1 : Int32(Base.UV_EBADF)
    if n === :jl_fs_close
        delete!(OPEN_FILES, fd)
        return Int32(0)
    elseif n === :jl_fs_read
        return Int32(o.reads ? read_file!(o, as_ptr(a[3]), count_of(a[4])) : Base.UV_EBADF)
    elseif n === :jl_fs_write
        o.writes || return Int32(Base.UV_EBADF)
        local to, back = count_of(a[5]), o.at
        to >= 0 && (o.at = to)
        local k = write_file!(o, as_ptr(a[3]), count_of(a[4]))
        to >= 0 && (o.at = back)
        return Int32(k)
    elseif n === :jl_fs_sendfile
        local into = get(OPEN_FILES, count_of(a[3]), nothing)
        into === nothing && return Int32(Base.UV_EBADF)
        local from = count_of(a[4]); local k = max(0, min(count_of(a[5]), length(o.file.bytes) - from))
        for i in 1:k; write_byte!(into, o.file.bytes[from+i]); end
        return Int32(k)
    elseif n === :jl_lseek
        local way = count_of(a[4]); local to = count_of(a[3]) + (way == 0 ? 0 : way == 1 ? o.at : length(o.file.bytes))
        to < 0 && return -1
        return o.at = to
    elseif n === :uv_fs_ftruncate
        resize_file!(o.file, count_of(a[5]))
        return Int32(0)
    end
    return Int32(0)                                          # (times, locks)
end
function move_file(p::String, q::String)::Int32
    haskey(FILES, p) || return Int32(Base.UV_ENOENT)
    is_folder(folder(q)) || return Int32(Base.UV_ENOENT)
    p == q && return Int32(0)
    if is_folder(q)
        FILES[p].dir || return Int32(Base.UV_EISDIR)
        isempty(names_in(q)) || return Int32(Base.UV_ENOTEMPTY)
    end
    startswith(q, string(p, '/')) && return Int32(Base.UV_EINVAL)
    for k in collect(keys(FILES))
        k == p || startswith(k, string(p, '/')) || continue
        FILES[string(q, k[ncodeunits(p)+1:end])] = FILES[k]
        delete!(FILES, k)
    end
    return Int32(0)
end
const STREAM_CALLS = Symbol[:jl_ios_fd, :jl_ios_buffer_n, :jl_ios_get_nbyte_int, :jl_nb_available, :jl_take_buffer, :jl_readuntil, :jl_readuntil_buf]
const FILE_CALLS = Symbol[:uv_cwd, :uv_chdir, :uv_os_tmpdir, :uv_os_homedir, :mkstemp, :flock, :futimes, :jl_stat, :jl_lstat, :jl_fstat, :jl_lseek]
