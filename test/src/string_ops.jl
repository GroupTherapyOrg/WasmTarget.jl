# String's operations against native Julia (the String ruling, src/julia/classes.jl
# _string_instance_fields; its operations by overlay over dart:_wasm's array operations,
# src/julia/wasm_array.jl): code unit reads, length against ncodeunits on non-ASCII text, == and
# concatenation. Every case compiles and answers as native Julia, both modules: a case that rejects
# or answers wrong fails, named.
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module StringOpCases
cu(i::Int64) = UInt32(codeunit("héllo", i))                          # the code unit at a byte index
lens(b::Bool) = (s = b ? "héllo" : "日本"; Int64(length(s)) * 100 + ncodeunits(s))   # characters against bytes
eq(b::Bool) = (b ? "abc" : "abd") == "abc"                            # ==, Julia's egal on two Strings
cat3(b::Bool) = UInt32(codeunit((b ? "hé" : "x") * "llo", 4))       # a code unit of a concatenation
# string(::Int): Base.dec's StringMemory over a fresh String (jl_string_to_genericmemory), its digits
# written, then taken as the String (jl_genericmemory_to_string); its length and its first and last bytes
dec(n::Int64) = (s = string(n); Int64(ncodeunits(s)) * 1_000_000 + Int64(codeunit(s, 1)) * 1000 + Int64(codeunit(s, ncodeunits(s))))
# string of a String, a SubString of one and an Int (Base.print_to_string): each String written into
# the IOBuffer (src/patch/io.jl), its length and a byte of each part
pts(n::Int64) = (s = string("hé", SubString("xyzw", 2, 3), n); Int64(ncodeunits(s)) * 1_000_000 + Int64(codeunit(s, 2)) * 1000 + Int64(codeunit(s, 5)))
# cmp and == of Strings and SubStrings of them (Base._memcmp over the data arrays, src/patch/string.jl),
# each sign and a prefix's, and the search of a byte (Base._search), found and missed
cmps(n::Int64) = cmp(n > 0 ? "abc" : "x", "abd") * 1000 + cmp("abd", SubString(n > 0 ? "zabc" : "zx", 2)) * 100 +
    cmp(n > 0 ? "ab" : "abc", "abc") * 10 + Int64(SubString("xabé", 2) == (n > 0 ? "abé" : "abe"))
fnd(n::Int64) = something(findfirst(==('l'), n > 0 ? "héllo" : "xyz"), 0) * 100 + something(findnext(==(','), SubString(n > 0 ? "a,b,c" : "abc", 2), 2), 0)
# Base._memcmp's own value, the first differing bytes' difference as memcmp's on this host, a SubString operand and a byte past ASCII
mc(n::Int64) = sign(Base._memcmp(n > 0 ? "abc" : "abd", SubString("xaxc", 2), 3)) * 1000 + sign(Base._memcmp("a\xff", n > 0 ? "a\x01" : "a\xff", 2))
# a String and a SubString{String} written into an IOBuffer (src/patch/io.jl), at its end and over a seeked
# position: each write's count, the buffer's size and position and a byte of its data
iow(n::Int64) = (io = IOBuffer(); w1 = write(io, n > 0 ? "hé" : "x"); w2 = write(io, SubString("xyzw", 2, 3)); seek(io, 1);
    w3 = write(io, "Q"); Int64(w1) * 10^7 + Int64(w2) * 10^6 + Int64(w3) * 10^5 + Int64(io.size) * 10^4 + Int64(position(io)) * 10^3 + Int64(io.data[2]))
# an append buffer over existing bytes: the write lands after them, its position unmoved
ioa(n::Int64) = (io = IOBuffer(UInt8[0x61, 0x62]; read = true, write = true, append = true); w = write(io, n > 0 ? SubString("xcd", 2) : "c");
    Int64(w) * 10^6 + Int64(io.size) * 10^4 + Int64(position(io)) * 10^3 + Int64(io.data[3]))
# String(::Vector{UInt8}): a Vector at its memory's start taken as the String (jl_genericmemory_to_string),
# one past it after popfirst! copied (jl_pchar_to_string); its length, its first byte, and the Vector left empty
vstr(n::Int64) = (v = UInt8[0x61, 0x62, 0x63, 0x64]; n > 1 && popfirst!(v); s = String(v); Int64(ncodeunits(s)) * 1000 + Int64(codeunit(s, 1)) * 10 + length(v))
# getindex of a String at a UnitRange (first, last, an empty range): the range's bytes copied into a fresh
# String (src/patch/string.jl); each length, the last byte of the first, and its equality with a literal
rng(n::Int64) = (s = n > 3 ? "héllo" : "abc"; a = first(s, n); b = last(s, n); c = s[2:1];
    Int64(ncodeunits(a)) * 10^5 + Int64(ncodeunits(b)) * 10^4 + ncodeunits(c) * 1000 + Int64(codeunit(a, ncodeunits(a))) + Int64(a == "hé") * 10^6)
# a Symbol's name (Symbol.getName, src/julia/wasm_array.jl wasm_symbol_name): String of a Symbol constant,
# its length and last byte and its equality with a literal, and the Symbol written into an IOBuffer
# (src/patch/io.jl), the write's count and the buffer's position
symn(n::Int64) = (s = String(n > 0 ? :héllo : :de); io = IOBuffer(); w = write(io, n > 0 ? :ab : :xyz);
    Int64(ncodeunits(s)) * 10^5 + Int64(codeunit(s, ncodeunits(s))) * 100 + Int64(s == "de") * 10 + Int64(w) + Int64(position(io)) * 10^7)
# a Symbol's byte count, Core.sizeof (jl_f_sizeof's Symbol arm, strlen of its name), alone and in string of
# a String, a Symbol, a Char and a SubString (Base._string, its Symbol's and SubString's bytes copied by src/patch/substring.jl): the
# concatenation's length and a byte of the Symbol's part
syms(n::Int64) = (y = n > 0 ? :héllo : :de; s = string("x", y, 'é', SubString("wab", 2)); Int64(sizeof(n > 1 ? :ab : :xyz)) * 10^6 +
    Int64(ncodeunits(s)) * 10^4 + Int64(codeunit(s, 3)) * 10 + Int64(s == "xdeéab"))
# endswith of Strings and SubStrings of them (Base's body, its _memcmp from pointer(a, astart) the walk of
# a's data array from astart, src/patch/string.jl): a match, a miss, a suffix longer than the string and the
# end of a suffix inside a character; and occursin and findfirst of a two-byte String, _searchindex of the two
# Strings' CodeUnits (search.jl:297, its byte loop; its one-byte arm, _search of CodeUnits, is run by cus
# below), found and missed, in a SubString and a String
ends(n::Int64) = Int64(endswith(n > 0 ? "vital é" : "x", " é")) * 10^5 + Int64(endswith(SubString("xabcd", 2), n > 0 ? "cd" : "bd")) * 10^4 +
    Int64(endswith("é", "\xa9")) * 1000 + Int64(occursin(",b", SubString(n > 0 ? " a,b " : "x", 2))) * 100 + something(findfirst("lo", n > 0 ? "héllo" : "xyz"), 0:0)[1]
# _search of a byte in CodeUnits (search.jl:81 by overlay, the bytes read from the place of the String or
# SubString{String} they wrap): findfirst of a zero byte in a String's, found and missed; findnext in a
# SubString's from a start past its first byte, found and missed, and from its first match; a byte past ASCII
cus(n::Int64) = something(findfirst(iszero, codeunits(n > 0 ? "ab\0c" : "abc")), 0) * 1000 +
    something(findnext(isequal(0x62), codeunits(SubString(n > 0 ? "xabcb" : "xaca", 2)), 3), 0) * 100 +
    something(findnext(isequal(0x62), codeunits(SubString("xabcb", 2)), 2), 0) * 10 + something(findfirst(isequal(0xc3), codeunits("aé")), 0)
# repeat of a String (substring.jl:273 by overlay): a one-byte String (memset's arm), a longer one
# (unsafe_copyto!'s arm), a count of 1 and of 0; repeat of a Char of one, two, three and four bytes
# (string.jl:573 by overlay); each answer's bytes summed by position, so a misplaced byte differs. A
# SubString's repeat compiles its count of 1's String(s), the SubString constructor, rejected as Base's
function _rsum(s::String)
    local t = Int64(0)
    for i in 1:ncodeunits(s)
        t += Int64(codeunit(s, i)) * i
    end
    return t
end
rep(n::Int64) = _rsum(repeat("a", n)) + _rsum(repeat("hé!", n)) * 3 + _rsum(repeat("xyz", n + 1)) * 7 +
    _rsum(repeat("ab", n - 1)) * 11 + _rsum(repeat("q", n - n)) * 13 +
    _rsum(repeat('c', n)) * 17 + _rsum(repeat('é', n)) * 19 + _rsum(repeat('€', n)) * 23 + _rsum(repeat('😀', n)) * 29
# replace of a String (util.jl:977 _replace_finish by overlay): each preserved portion written as a
# SubString of it into the IOBuffer, a match at the start, in the middle and at the end, two patterns over
# non-ASCII text, a count, and replace into an IO after its first bytes; each answer's bytes summed by
# position, so a misplaced byte differs. A SubString's replace compiles String(s), rejected as Base's
function _rpl_io(n::Int64)
    local io = IOBuffer()
    write(io, "zz")
    replace(io, "ab" * string(n) * "abq", "ab" => "é", count = 2)
    return String(take!(io))
end
rpl(n::Int64) = _rsum(replace("abcabc" * string(n), "b" => "xyz")) + _rsum(replace("bab" * string(n) * "b", "b" => "")) * 3 +
    _rsum(replace("héllo wörld" * string(n), "ö" => "o", "l" => "LL")) * 7 + _rsum(replace("aXaXa" * string(n), "a" => "ü", count = n)) * 11 +
    _rsum(_rpl_io(n)) * 13
# print of a String, an Int and a SubString{String} into an IOContext over an IOBuffer, and a write of a
# String into it (base/io.jl:454's forward of the bytes to its pipe_writer, by overlay in src/patch/io.jl):
# the write's count, the buffer's size and a byte of the first part and of the last
ctx(n::Int64) = (b = IOBuffer(); io = IOContext(b, :compact => true); print(io, n > 0 ? "hé" : "x", n, SubString("xyzw", 2, 3));
    w = write(io, "Q"); Int64(w) * 10^8 + Int64(b.size) * 10^6 + Int64(b.data[2]) * 1000 + Int64(b.data[b.size - 1]))
# an IOContext over a program's own AbstractPipe whose write of a String is not its unsafe_write (it writes
# the string twice, where Base's write into the IOContext reaches the pipe's unsafe_write and writes it once):
# the IOContext overlay covers a buffer writer alone, so this one stays Base's pointer write, its pointer(s)
# jl_string_ptr's managed pointer (src/intrinsics.jl), copied into the buffer by memcpy's port
struct TwicePipe <: Base.AbstractPipe
    io::IOBuffer
end
Base.pipe_writer(p::TwicePipe) = p.io
Base.write(p::TwicePipe, s::String) = write(p.io, s) + write(p.io, s)
twc(n::Int64) = (b = IOBuffer(); io = IOContext(TwicePipe(b)); w = write(io, n > 0 ? "hé" : "x"); Int64(w) * 100 + Int64(b.size))
end

const STRING_OP_CASES = (
    ("cu", StringOpCases.cu, (Int64(3),)), ("cu", StringOpCases.cu, (Int64(1),)),
    ("lens", StringOpCases.lens, (true,)), ("lens", StringOpCases.lens, (false,)),
    ("eq", StringOpCases.eq, (true,)), ("eq", StringOpCases.eq, (false,)),
    ("cat3", StringOpCases.cat3, (true,)), ("cat3", StringOpCases.cat3, (false,)),
    ("pts", StringOpCases.pts, (Int64(7),)), ("pts", StringOpCases.pts, (Int64(-12345),)),
    ("cmps", StringOpCases.cmps, (Int64(1),)), ("cmps", StringOpCases.cmps, (Int64(0),)),
    ("fnd", StringOpCases.fnd, (Int64(1),)), ("fnd", StringOpCases.fnd, (Int64(0),)),
    ("mc", StringOpCases.mc, (Int64(1),)), ("mc", StringOpCases.mc, (Int64(0),)),
    ("iow", StringOpCases.iow, (Int64(1),)), ("iow", StringOpCases.iow, (Int64(0),)),
    ("ioa", StringOpCases.ioa, (Int64(1),)), ("ioa", StringOpCases.ioa, (Int64(0),)),
    ("vstr", StringOpCases.vstr, (Int64(1),)), ("vstr", StringOpCases.vstr, (Int64(2),)),
    ("rng", StringOpCases.rng, (Int64(2),)), ("rng", StringOpCases.rng, (Int64(4),)), ("rng", StringOpCases.rng, (Int64(10),)),
    ("symn", StringOpCases.symn, (Int64(1),)), ("symn", StringOpCases.symn, (Int64(0),)),
    ("syms", StringOpCases.syms, (Int64(2),)), ("syms", StringOpCases.syms, (Int64(0),)),
    ("ends", StringOpCases.ends, (Int64(1),)), ("ends", StringOpCases.ends, (Int64(0),)),
    ("cus", StringOpCases.cus, (Int64(1),)), ("cus", StringOpCases.cus, (Int64(0),)),
    ("rep", StringOpCases.rep, (Int64(3),)), ("rep", StringOpCases.rep, (Int64(2),)), ("rep", StringOpCases.rep, (Int64(1),)),
    ("rpl", StringOpCases.rpl, (Int64(2),)), ("rpl", StringOpCases.rpl, (Int64(1),)), ("rpl", StringOpCases.rpl, (Int64(0),)),
    ("ctx", StringOpCases.ctx, (Int64(7),)), ("ctx", StringOpCases.ctx, (Int64(-12),)),
    ("twc", StringOpCases.twc, (Int64(1),)), ("twc", StringOpCases.twc, (Int64(0),)))

@testset "String's operations against native Julia" begin
    local runs = Main.WTChild.RunCase[]
    for (name, f, args) in STRING_OP_CASES
        local label = "string_ops/$name$args"
        # every case compiles, both modules: a rejection is this case's located error, never a pass
        @testset "$label compiles" begin
            append!(runs, first(Main.WTChild.answer_cases(label, WasmTarget.compile, f, args)))
        end
    end
    for r in Main.WTChild.run_cases(runs)
        @test (r.label => r.why) == (r.label => "")
    end
end

# each String operation reaches dart:_wasm's array operations through src/patch/string.jl's overlays,
# never Base's pointer forms: its closed world calls the operation on the String's data, an operation the
# code generator lowers at its call, so a body's invoke of it, never a body of its own (src/julia/lowered.jl)
@testset "String's operations reach its data through the overlays" begin
    local reached(f, T) = (local w = WasmTarget.check_subset(f, T, "string_ops", Base.get_world_counter());
        Set{Symbol}(Iterators.flatten(((Core.Compiler.get_ci_mi(x).def.name for x in w.codeinfos if x isa Core.CodeInstance),
            (Core.Compiler.get_ci_mi(e.args[1]).def.name for x in w.codeinfos if x isa Core.CodeInfo
             for e in (Meta.isexpr(st, :(=)) ? st.args[2] : st for st in x.code) if Meta.isexpr(e, :invoke) && e.args[1] isa Core.CodeInstance)))))
    @test :wasm_string_codeunit in reached(StringOpCases.cu, (Int64,))
    @test :wasm_string_length in reached(StringOpCases.lens, (Bool,))
    @test [:wasm_string_alloc, :wasm_string_copy!] ⊆ reached(StringOpCases.cat3, (Bool,))
    @test [:wasm_string_memory, :wasm_memory_string] ⊆ reached(StringOpCases.dec, (Int64,))
    @test :wasm_string_memory in reached(StringOpCases.pts, (Int64,))
    @test :wasm_string_codeunit in reached(StringOpCases.cmps, (Int64,))
    @test :wasm_string_codeunit in reached(StringOpCases.fnd, (Int64,))
    @test [:wasm_memory_string, :wasm_string_alloc, :wasm_string_memory, :wasm_memory_copy!] ⊆ reached(StringOpCases.vstr, (Int64,))
    @test [:wasm_string_alloc, :wasm_string_copy!] ⊆ reached(StringOpCases.rng, (Int64,))
    @test [:wasm_symbol_name, :wasm_string_memory] ⊆ reached(StringOpCases.symn, (Int64,))
    @test [:wasm_symbol_name, :wasm_string_copy!] ⊆ reached(StringOpCases.syms, (Int64,))
    # endswith and _search of CodeUnits reach their overlays, WasmTarget's methods of Base's names (Base's own
    # are Base's); wasm_string_memcmp inlines into its callers, so its overlay's method is the one named
    # (an operation lowered at its call, src/julia/lowered.jl, named by a body's invoke of it)
    local overlaid(f, T) = (local w = WasmTarget.check_subset(f, T, "string_ops", Base.get_world_counter());
        Set{Symbol}(Core.Compiler.get_ci_mi(c).def.name for c in Iterators.flatten(((x for x in w.codeinfos if x isa Core.CodeInstance),
            (e.args[1] for x in w.codeinfos if x isa Core.CodeInfo
             for e in (Meta.isexpr(st, :(=)) ? st.args[2] : st for st in x.code) if Meta.isexpr(e, :invoke) && e.args[1] isa Core.CodeInstance)))
            if Core.Compiler.get_ci_mi(c).def.module === WasmTarget))
    @test [:endswith, :wasm_string_codeunit] ⊆ overlaid(StringOpCases.ends, (Int64,))
    @test [:repeat, :wasm_string_write!, :wasm_string_copy!] ⊆ overlaid(StringOpCases.rep, (Int64,))
    @test [:_search, :wasm_string_place, :wasm_string_codeunit] ⊆ overlaid(StringOpCases.cus, (Int64,))
    @test [:_replace_finish, :write] ⊆ overlaid(StringOpCases.rpl, (Int64,))
    # print into an IOContext reaches its write by overlay, which forwards to the buffer's; it
    # inlines into print, so it is read from the inlined callees each CodeInfo's edges record
    local inlined_writes(f, T) = Set{Any}(e.def.sig for x in WasmTarget.check_subset(f, T, "string_ops", Base.get_world_counter()).codeinfos
                                          if x isa Core.CodeInfo for e in (y isa Core.CodeInstance ? Core.Compiler.get_ci_mi(y) : y for y in x.edges)
                                          if e isa Core.MethodInstance && e.def isa Method && e.def.module === WasmTarget && e.def.name === :write)
    @test Tuple{typeof(write), Base.IOContext{<:Base.GenericIOBuffer}, Union{String,SubString{String}}} in inlined_writes(StringOpCases.ctx, (Int64,))
end

# a String written into an IOContext over a writer other than a buffer is Base's write through pointer(s),
# jl_string_ptr's managed pointer, never the overlay's forward to the writer's own write: natively twc(1) is
# 303, Base's one write through the pipe's unsafe_write, where the forward would answer 606; its module
# answers as native among the cases above ("twc")
@testset "a String written into an IOContext over a program's own pipe is Base's one pointer write" begin
    @test StringOpCases.twc(1) == 303 && StringOpCases.twc(0) == 101
end

# under minify a symbol constant keeps its name (src/symbols.jl get_mangled_symbol_name), so a Symbol's name read,
# written and compared, a run-time Symbol of the same bytes the constant itself, and its objectid (the hash of its
# name) answer as native Julia, both modules
module MinifiedSymbolCases
symi(n::Int64) = (y = Symbol(n > 0 ? "héllo" : "de"); Int64(y === :héllo) * 10^4 + Int64(y === :de) * 1000 +
    Int64(objectid(y) == objectid(n > 0 ? :héllo : :de)) * 100 + Int64(objectid(:ab) % 97))
end
@testset "a Symbol under minify answers as native Julia" begin
    local DI = WasmTarget.Dart2Wasm
    # WasmTarget's compile (src/julia/entry.jl compile_world), its translator's minify overridden
    local minified(f, argtypes::Tuple; optimize::Bool = true) = begin
        local options = DI.WasmCompilerOptions(; main_uri = "", output_file = "main.wasm")
        options.translator_options.standalone = true
        options.translator_options.generate_source_maps = false
        options.translator_options.minify_override = true
        optimize && push!(options.phases, DI.CompilerPhase_opt)
        local result = DI.compile(options, WasmTarget.check_subset(f, argtypes, "string_ops", Base.get_world_counter()))
        result.wasm_files[basename(result.main_wasm_file)].bytes
    end
    local runs = Main.WTChild.RunCase[]
    for (name, f, args) in (("symn", StringOpCases.symn, (Int64(1),)), ("symn", StringOpCases.symn, (Int64(0),)),
                            ("symi", MinifiedSymbolCases.symi, (Int64(1),)), ("symi", MinifiedSymbolCases.symi, (Int64(0),)))
        local label = "string_ops/minified/$name$args"
        @testset "$label compiles" begin
            append!(runs, first(Main.WTChild.answer_cases(label, minified, f, args)))
        end
    end
    @test length(runs) >= 4
    for r in Main.WTChild.run_cases(runs)
        @test (r.label => r.why) == (r.label => "")
    end
end

# string(::Int) answers as native Julia, every sign and width: Base's own dec over the overlays of
# unsafe_wrap(Memory{UInt8}, ::String) and unsafe_takestring, its DomainError path's throw_methoderror
# raised through the runtime
@testset "string(::Int) against native Julia" begin
    local bytes = WasmTarget.compile(StringOpCases.dec, (Int64,))
    local args = Int64[0, 7, -42, 1000, typemax(Int64), typemin(Int64)]
    local results = Main.WTChild.run_cases([Main.WTChild.RunCase("dec($n)", bytes, (n,), Main.WTChild.native_answer(StringOpCases.dec, (n,))) for n in args])
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(args) && all(r -> r.ok, results)
end
