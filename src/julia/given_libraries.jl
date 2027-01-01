# The C libraries a program is given to link (Config.libraries), as the interpreter and the linker read them: which functions each defines,
# and the wasm type of each, from the objects themselves.

"""
    CLibrary(name, files)

A C library a program links (`Config(libraries = ["libz" => "libz.a"])`): the name Julia's `ccall` has for it, its WebAssembly archives or
objects, and the functions they define with the wasm type of each, written as LINKED_FUNCTIONS writes it. The files say both themselves,
in the symbol table clang writes for the linker (WebAssembly's tool conventions, Linking.md), so a library needs no list beside it.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a library a foreign call names, which Julia's process loads and a module links" Core.String struct CLibrary
    name::String
    files::Vector{String}
    functions::Dict{Symbol,String}
    function CLibrary(name::AbstractString, files::Vector{String})
        local functions = Dict{Symbol,String}()
        for file in files
            isfile(file) || throw(ArgumentError("the library $name: no file $file"))
            object_functions!(functions, read(file), "the library $name, $(basename(file))")
        end
        isempty(functions) && throw(ArgumentError("the library $name: its files define no function"))
        return new(String(name), files, functions)
    end
end
# a library's name as Julia's loader finds it by: of `@rpath/libz.1.dylib`, `libz.so.1`, `libz-1.dll` and `libz`, the last
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a library of one name on every system, whose file has another" Base.basename library_stem(library::AbstractString)::String =
    String(something(match(r"^.*?(?=-\d|\.|$)", basename(library))).match)
# the functions an archive of wasm objects, or one object, defines for others to call, by the symbol table of each
@quarantine pin"julia/base/linking.jl:43 lld_path" "what the objects given to Julia's own lld define, as it reads them" Base.startswith function object_functions!(found::Dict{Symbol,String}, bytes::Vector{UInt8}, at::String)::Nothing
    local starts(s::String, k::Int = 1) = length(bytes) >= k + ncodeunits(s) - 1 && view(bytes, k:k+ncodeunits(s)-1) == codeunits(s)
    starts("!<thin>\n") && throw(ArgumentError("$at: a thin archive, which names its objects and does not hold them"))
    starts("!<arch>\n") || return wasm_functions!(found, bytes, at)
    local k = 9
    while k + 59 <= length(bytes)
        local name = rstrip(String(bytes[k:k+15]))
        local size = parse(Int, strip(String(bytes[k+48:k+57])))
        local member = bytes[k+60:min(end, k + 59 + size)]
        # (a name of more than 16 letters stands before the object, by the BSD form)
        if startswith(name, "#1/")
            local long = parse(Int, name[4:end])
            name = String(member[1:long])
            member = member[long+1:end]
        end
        name in ("/", "//", "/SYM64/") || startswith(name, "__.SYMDEF") || wasm_functions!(found, member, at)
        k += 60 + size + size % 2
    end
    return nothing
end
@quarantine pin"julia/base/linking.jl:43 lld_path" "what one wasm object defines, and what it asks of others" Base.seek function wasm_functions!(found::Dict{Symbol,String}, bytes::Vector{UInt8}, at::String, asked::Vector{String} = String[])::Nothing
    length(bytes) >= 8 && bytes[1:4] == UInt8[0x00, 0x61, 0x73, 0x6d] ||
        throw(ArgumentError("$at: " * (length(bytes) >= 4 && bytes[1:4] == UInt8[0x42, 0x43, 0xc0, 0xde] ? "an object left for optimization at link time (-flto)" : "an object that is not for WebAssembly")))
    local io = IOBuffer(bytes)
    seek(io, 8)
    local types, functions = String[], Int[]
    while !eof(io)
        local id = read(io, UInt8)
        local size = leb_u(io)
        local next = position(io) + size
        if id == 0x01
            for _ in 1:leb_u(io)
                read(io, UInt8) == 0x60 || throw(ArgumentError("$at: an object with types only WasmGC has"))
                push!(types, wasm_letters(io) * ">" * wasm_letters(io))
            end
        elseif id == 0x02
            for _ in 1:leb_u(io)
                local from = leb_name(io)
                local name = leb_name(io)
                local kind = read(io, UInt8)
                if kind == 0x00
                    push!(asked, "$from.$name")
                    push!(functions, leb_u(io))
                elseif kind == 0x02
                    local limits = read(io, UInt8)
                    limits & 0x04 == 0 || throw(ArgumentError("$at: built for wasm64, where a module links wasm32"))
                    leb_u(io)
                    limits & 0x01 == 0 || leb_u(io)
                elseif kind == 0x01
                    read(io, UInt8)
                    local limits = read(io, UInt8)
                    leb_u(io)
                    limits & 0x01 == 0 || leb_u(io)
                elseif kind == 0x03
                    read(io, UInt16)
                else
                    read(io, UInt8)
                    leb_u(io)
                end
            end
        elseif id == 0x03
            foreach(_ -> push!(functions, leb_u(io)), 1:leb_u(io))
        elseif id == 0x00 && leb_name(io) == "linking"
            leb_u(io) == 2 || throw(ArgumentError("$at: a symbol table of another version than 2"))
            while position(io) < next
                local part = read(io, UInt8)
                local stop = leb_u(io)
                stop += position(io)
                part == 0x08 && symbol_functions!(found, io, types, functions)
                seek(io, stop)
            end
        end
        seek(io, next)
    end
    return nothing
end
@quarantine pin"julia/base/linking.jl:43 lld_path" "the functions of an object's symbol table that other objects may call" Base.read function symbol_functions!(found::Dict{Symbol,String}, io::IOBuffer, types::Vector{String}, functions::Vector{Int})::Nothing
    for _ in 1:leb_u(io)
        local kind = read(io, UInt8)
        local flags = leb_u(io)
        local undefined, own = flags & 0x10 != 0, flags & 0x03 == 0x02
        if kind == 0x01      # data
            leb_name(io)
            undefined || (leb_u(io); leb_u(io); leb_u(io))
        elseif kind == 0x03  # a section
            leb_u(io)
        else                 # a function, a global, an exception's tag or a table
            local k = leb_u(io)
            local name = undefined && flags & 0x40 == 0 ? "" : leb_name(io)
            kind == 0x00 && !undefined && !own && (found[Symbol(name)] = types[functions[k+1]+1])
        end
    end
    return nothing
end
@quarantine pin"julia/base/linking.jl:43 lld_path" "a number of a wasm object" Base.read function leb_u(io::IOBuffer)::Int
    local n, k = 0, 0
    while true
        local b = read(io, UInt8)
        n |= Int(b & 0x7f) << k
        k += 7
        b < 0x80 && return n
    end
end
@quarantine pin"julia/base/linking.jl:43 lld_path" "a name of a wasm object" Base.read leb_name(io::IOBuffer)::String = String(read(io, leb_u(io)))
# the types of some values, a letter for each: `?` for one no C type is passed as
@quarantine pin"julia/base/linking.jl:43 lld_path" "the types a function of a wasm object takes or gives" Base.read wasm_letters(io::IOBuffer)::String =
    join((b = read(io, UInt8); b == 0x7f ? 'i' : b == 0x7e ? 'l' : b == 0x7d ? 'f' : b == 0x7c ? 'd' : '?') for _ in 1:leb_u(io))
# a function of a library the program was given (Config.libraries), and its wasm type; nothing for one of any other library
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "whether a foreign call is of a library the program was given" Base.haskey function given_function(name::Union{Symbol,String}, library::Union{Symbol,String,Nothing}, libraries::Vector{CLibrary})::Union{Nothing,Tuple{Symbol,Symbol}}
    library === nothing && return nothing
    for l in libraries
        library_stem(l.name) == library_stem(String(library)) && haskey(l.functions, Symbol(name)) && return (Symbol(name), Symbol(l.functions[Symbol(name)]))
    end
    return nothing
end
