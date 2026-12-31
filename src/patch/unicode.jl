# Base's Unicode category by overlay (julia/base/strings/unicode.jl:366 category_code): Base asks utf8proc, the C
# library libjulia links, for a code point's category by a foreigncall of utf8proc_category, and a wasm module has
# no libjulia to call. utf8proc is Julia's own C, its commit the one julia/deps/utf8proc.version names at the julia
# pin (precedent(utf8proc: ...)), so the overlay ports its lookup: utf8proc_category reads the category of
# utf8proc_get_property's entry (utf8proc.c:439), which is the two-stage table lookup of unsafe_get_property
# (utf8proc.c:233). Its tables (src/patch/utf8proc_data.jl) are copied from the pinned utf8proc_data.c, never
# regenerated: utf8proc_stage1table and utf8proc_stage2table entry for entry, their C lines as they stand, and of
# utf8proc_properties the category column alone, each entry's first field, its utf8proc_category_t name read as its
# value in utf8proc.h's enum (the values Base.Unicode's UTF8PROC_CATEGORY_* constants hold). A table is pinned by
# the function that reads it. test/src/unicode.jl re-reads the pinned file and compares every entry, and compares
# the overlay with Base's category_code at every code point. The overlay is consistent: natively it computes Base's
# answer. precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

# utf8proc.c:233 unsafe_get_property: `utf8proc_properties + utf8proc_stage2table[utf8proc_stage1table[uc
# >> 8] + (uc & 0xFF)]`, the entry's index into utf8proc_properties for the pointer C adds it to; uc is
# in 0:0x10ffff, as C asserts
@quarantine pin"precedent(utf8proc: utf8proc.c:233 unsafe_get_property)" "utf8proc's two-stage lookup of a code point's property, the pointer into utf8proc_properties its index there, since a wasm module has no libjulia to call" Base.getindex function utf8proc_unsafe_get_property(uc::Int32)::Int32
    return Int32(getindex(UTF8PROC_STAGE2TABLE, Int(getindex(UTF8PROC_STAGE1TABLE, (uc >> 8) + 1)) + (uc & 0xFF) + 1))
end

# utf8proc.c:242 utf8proc_get_property: utf8proc_properties' first entry for a code point out of range
@quarantine pin"precedent(utf8proc: utf8proc.c:242 utf8proc_get_property)" "utf8proc's property of a code point, utf8proc_properties' first entry out of range, its index there, since a wasm module has no libjulia to call" Base.:< function utf8proc_get_property(uc::Int32)::Int32
    return uc < Int32(0) || uc >= Int32(0x110000) ? Int32(0) : utf8proc_unsafe_get_property(uc)
end

# utf8proc.c:439 utf8proc_category: the category of utf8proc_get_property's entry
@quarantine pin"precedent(utf8proc: utf8proc.c:439 utf8proc_category)" "utf8proc's category of a code point, read from the category column of its property, since a wasm module has no libjulia to call" Base.getindex function utf8proc_category(c::Int32)::Int32
    return Int32(getindex(UTF8PROC_PROPERTIES_CATEGORY, utf8proc_get_property(c) + 1))
end

# Base's own body (julia/base/strings/unicode.jl:366), its foreigncall of utf8proc_category the port
# above: Base passes UInt32(x) where C takes a utf8proc_int32_t, so the same bits as Int32; Base's
# @assume_effects :foldable is not carried over, so no call of it folds
@quarantine pin"julia/base/strings/unicode.jl:366 category_code" "Base's category_code of an Integer is a utf8proc_category foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's lookup over its pinned tables" Base.Unicode.category_code @consistent_overlay METHOD_TABLE function Base.Unicode.category_code(x::Integer)::Int32
    return x ≤ 0x10ffff ? utf8proc_category(reinterpret(Int32, UInt32(x))) : Cint(30)
end

# Base's case mappings, its character width and its case predicates by overlay (julia/base/strings/unicode.jl:267
# textwidth, :308 lowercase, :329 uppercase, :354 titlecase, :403 islowercase, :428 isuppercase): Base asks utf8proc
# for each by a foreigncall (utf8proc_charwidth, utf8proc_tolower, utf8proc_toupper, utf8proc_totitle,
# utf8proc_islower, utf8proc_isupper), and a wasm module has no libjulia to call. The ports read the same property
# entry utf8proc_category reads (utf8proc_get_property, above): utf8proc.c's own definitions, each a field of that
# entry, a case mapping's field an index into utf8proc_sequences decoded by seqindex_decode_index (utf8proc.c:374).
# Each further column of utf8proc_properties is a table of its own, read by its one function, so a module holds the
# columns its calls read; the tables (src/patch/utf8proc_data.jl) are copied from the pinned utf8proc_data.c, never
# regenerated. test/src/unicode_case.jl re-reads the pinned file and compares every entry, and compares each overlay
# with Base's at every code point, natively.

# utf8proc.c:363 seqindex_decode_entry: the code point at a sequence entry, a high surrogate's entry and the
# next decoded as one code point past U+FFFF. Julia differs: C advances the entry pointer it is handed past
# what it read; the port takes the entry's index into utf8proc_sequences and returns the index it ends at
# beside the code point
@quarantine pin"precedent(utf8proc: utf8proc.c:363 seqindex_decode_entry)" "utf8proc's decoding of a sequence entry, since a wasm module has no libjulia to call; Julia differs: the entry pointer C advances is an index into utf8proc_sequences, returned beside the code point" Base.getindex function utf8proc_seqindex_decode_entry(entry::Int)::Tuple{Int32,Int}
    local entry_cp = Int32(getindex(UTF8PROC_SEQUENCES, entry + 1))
    if (entry_cp & Int32(0xF800)) == Int32(0xD800)
        entry = entry + 1
        entry_cp = ((entry_cp & Int32(0x03FF)) << 10) | (Int32(getindex(UTF8PROC_SEQUENCES, entry + 1)) & Int32(0x03FF))
        entry_cp += Int32(0x10000)
    end
    return (entry_cp, entry)
end

# utf8proc.c:374 seqindex_decode_index: the first code point of the sequence at seqindex
@quarantine pin"precedent(utf8proc: utf8proc.c:374 seqindex_decode_index)" "utf8proc's first code point of a sequence, since a wasm module has no libjulia to call" Base.getindex function utf8proc_seqindex_decode_index(seqindex::UInt32)::Int32
    local entry = Int(seqindex)
    return getindex(utf8proc_seqindex_decode_entry(entry), 1)
end

# utf8proc.c:399 utf8proc_tolower: the lowercase mapping's code point, or c where its entry has none
@quarantine pin"precedent(utf8proc: utf8proc.c:399 utf8proc_tolower)" "utf8proc's lowercase of a code point, read from the lowercase_seqindex column of its property, since a wasm module has no libjulia to call" Base.getindex function utf8proc_tolower(c::Int32)::Int32
    local cl = Int32(getindex(UTF8PROC_PROPERTIES_LOWERCASE_SEQINDEX, utf8proc_get_property(c) + 1))
    return cl != Int32(typemax(UInt16)) ? utf8proc_seqindex_decode_index(reinterpret(UInt32, cl)) : c
end

# utf8proc.c:405 utf8proc_toupper: the uppercase mapping's code point, or c where its entry has none
@quarantine pin"precedent(utf8proc: utf8proc.c:405 utf8proc_toupper)" "utf8proc's uppercase of a code point, read from the uppercase_seqindex column of its property, since a wasm module has no libjulia to call" Base.getindex function utf8proc_toupper(c::Int32)::Int32
    local cu = Int32(getindex(UTF8PROC_PROPERTIES_UPPERCASE_SEQINDEX, utf8proc_get_property(c) + 1))
    return cu != Int32(typemax(UInt16)) ? utf8proc_seqindex_decode_index(reinterpret(UInt32, cu)) : c
end

# utf8proc.c:411 utf8proc_totitle: the titlecase mapping's code point, or c where its entry has none
@quarantine pin"precedent(utf8proc: utf8proc.c:411 utf8proc_totitle)" "utf8proc's titlecase of a code point, read from the titlecase_seqindex column of its property, since a wasm module has no libjulia to call" Base.getindex function utf8proc_totitle(c::Int32)::Int32
    local cu = Int32(getindex(UTF8PROC_PROPERTIES_TITLECASE_SEQINDEX, utf8proc_get_property(c) + 1))
    return cu != Int32(typemax(UInt16)) ? utf8proc_seqindex_decode_index(reinterpret(UInt32, cu)) : c
end

# utf8proc.c:417 utf8proc_islower: a code point with a mapping that differs between its cases and no
# lowercase mapping; C's int is a Cint
@quarantine pin"precedent(utf8proc: utf8proc.c:417 utf8proc_islower)" "utf8proc's lowercase predicate, read from its property's case columns, since a wasm module has no libjulia to call" Base.getindex function utf8proc_islower(c::Int32)::Cint
    local p = utf8proc_get_property(c) + 1
    local lowercase_seqindex = getindex(UTF8PROC_PROPERTIES_LOWERCASE_SEQINDEX, p)
    local uppercase_seqindex = getindex(UTF8PROC_PROPERTIES_UPPERCASE_SEQINDEX, p)
    return Cint(lowercase_seqindex != uppercase_seqindex && lowercase_seqindex == typemax(UInt16))
end

# utf8proc.c:423 utf8proc_isupper: a code point with a mapping that differs between its cases, no uppercase
# mapping and a category other than Lt; C's int is a Cint
@quarantine pin"precedent(utf8proc: utf8proc.c:423 utf8proc_isupper)" "utf8proc's uppercase predicate, read from its property's case and category columns, since a wasm module has no libjulia to call" Base.getindex function utf8proc_isupper(c::Int32)::Cint
    local p = utf8proc_get_property(c) + 1
    local lowercase_seqindex = getindex(UTF8PROC_PROPERTIES_LOWERCASE_SEQINDEX, p)
    local uppercase_seqindex = getindex(UTF8PROC_PROPERTIES_UPPERCASE_SEQINDEX, p)
    return Cint(lowercase_seqindex != uppercase_seqindex && uppercase_seqindex == typemax(UInt16) &&
                getindex(UTF8PROC_PROPERTIES_CATEGORY, p) != Base.Unicode.UTF8PROC_CATEGORY_LT)
end

# utf8proc.c:431 utf8proc_charwidth: the charwidth of utf8proc_get_property's entry; C's int is a Cint
@quarantine pin"precedent(utf8proc: utf8proc.c:431 utf8proc_charwidth)" "utf8proc's width of a code point, read from the charwidth column of its property, since a wasm module has no libjulia to call" Base.getindex function utf8proc_charwidth(c::Int32)::Cint
    return Cint(getindex(UTF8PROC_PROPERTIES_CHARWIDTH, utf8proc_get_property(c) + 1))
end

# Base's own body of textwidth (julia/base/strings/unicode.jl:267), and of the case mappings below, each
# foreigncall the port above: ccall converts the character to the UInt32 C takes by
# Base.cconvert (its code point; a malformed Char throws Base's error there, as natively), whose bits C reads
# as a utf8proc_int32_t, and reads C's utf8proc_int32_t result as a UInt32, the same bits
@quarantine pin"julia/base/strings/unicode.jl:267 textwidth" "Base's textwidth of a Char is a utf8proc_charwidth foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so the sets of characters of each width, by utf8proc's tables" Base.Unicode.textwidth @consistent_overlay METHOD_TABLE function Base.Unicode.textwidth(c::Char)::Int
    u = reinterpret(UInt32, c)
    b = bswap(u) # from isascii(c)
    b < 0x7f && return Int(b >= 0x20) # ASCII fast path
    # We can't know a priori how terminals will render invalid UTF8 chars,
    # so we conservatively decide a width of 1.
    (Base.ismalformed(c) || Base.is_overlong_enc(u)) && return 1
    local wc = Base.cconvert(UInt32, c)
    return in_runs(wc, WIDE_RUNS) ? 2 : in_runs(wc, ZERO_WIDTH_RUNS) ? 0 : 1
end

# Base's bodies of lowercase, uppercase and titlecase (julia/base/strings/unicode.jl:308, :329, :354) are
# overlaid for a Char, Base's T at the call every String's case mapping makes: an overlay of AbstractChar would
# cover the more specific methods of an AnnotatedChar (Base's, unicode.jl:311, :332, :357) and of LinearAlgebra's
# WrapperChar (an unpinned stdlib), which stay theirs and call these with a Char; another AbstractChar keeps
# Base's foreigncall, a located rejection (precedent: src/patch/string.jl's repeat of a Char)
@quarantine pin"julia/base/strings/unicode.jl:308 lowercase" "Base's lowercase of a non-ASCII character is a utf8proc_tolower foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's lookup over its pinned tables; Julia differs: overlaid for a Char, so Base's more specific methods of other characters stay theirs" Base.Unicode.lowercase @consistent_overlay METHOD_TABLE Base.Unicode.lowercase(c::Char)::Char = isascii(c) ? ('A' <= c <= 'Z' ? c + 0x20 : c) :
    Char(reinterpret(UInt32, utf8proc_tolower(reinterpret(Int32, Base.cconvert(UInt32, c)))))

@quarantine pin"julia/base/strings/unicode.jl:329 uppercase" "Base's uppercase of a non-ASCII character is a utf8proc_toupper foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's lookup over its pinned tables; Julia differs: overlaid for a Char, so Base's more specific methods of other characters stay theirs" Base.Unicode.uppercase @consistent_overlay METHOD_TABLE Base.Unicode.uppercase(c::Char)::Char = isascii(c) ? ('a' <= c <= 'z' ? c - 0x20 : c) :
    Char(reinterpret(UInt32, utf8proc_toupper(reinterpret(Int32, Base.cconvert(UInt32, c)))))

@quarantine pin"julia/base/strings/unicode.jl:354 titlecase" "Base's titlecase of a non-ASCII character is a utf8proc_totitle foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's lookup over its pinned tables; Julia differs: overlaid for a Char, so Base's more specific methods of other characters stay theirs" Base.Unicode.titlecase @consistent_overlay METHOD_TABLE Base.Unicode.titlecase(c::Char)::Char = isascii(c) ? ('a' <= c <= 'z' ? c - 0x20 : c) :
    Char(reinterpret(UInt32, utf8proc_totitle(reinterpret(Int32, Base.cconvert(UInt32, c)))))

# Base's own bodies (julia/base/strings/unicode.jl:403 islowercase, :428 isuppercase), each @ccall the port
# above: Base passes UInt32(c), whose bits C reads as a utf8proc_int32_t; Base's @assume_effects :foldable on
# the call is not carried over (a call-site claim no overlay writes), so no call of it folds
@quarantine pin"julia/base/strings/unicode.jl:403 islowercase" "Base's islowercase is a utf8proc_islower foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's predicate over its pinned tables" Base.Unicode.islowercase @consistent_overlay METHOD_TABLE Base.Unicode.islowercase(c::AbstractChar)::Bool = Base.ismalformed(c) ? false :
    Bool(utf8proc_islower(reinterpret(Int32, UInt32(c))))

@quarantine pin"julia/base/strings/unicode.jl:428 isuppercase" "Base's isuppercase is a utf8proc_isupper foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's predicate over its pinned tables" Base.Unicode.isuppercase @consistent_overlay METHOD_TABLE Base.Unicode.isuppercase(c::AbstractChar)::Bool = Base.ismalformed(c) ? false :
    Bool(utf8proc_isupper(reinterpret(Int32, UInt32(c))))

# Base's grapheme breaks by overlay (julia/base/strings/unicode.jl:794 isgraphemebreak, :801 isgraphemebreak!): Base
# asks utf8proc by a foreigncall of utf8proc_grapheme_break and of utf8proc_grapheme_break_stateful, the stateful
# one passing its Ref{Int32} as the pointer C reads and writes (the foreigncall's argument is pointer_from_objref's
# jl_value_ptr), and a wasm module has no libjulia to call. The overlays port utf8proc's C (utf8proc.c:261
# grapheme_break_simple, :291 grapheme_break_extended, :345 utf8proc_grapheme_break_stateful, :358
# utf8proc_grapheme_break) over two more columns of utf8proc_properties, each entry's boundclass and
# indic_conjunct_break, copied from the pinned utf8proc_data.c as the category column is
# (src/patch/utf8proc_data.jl), each name read as its value in utf8proc.h's enum. C's state pointer is the Ref: C's
# *state is state[], read and written where C reads and writes it, and C's NULL state is `nothing`.
# test/src/unicode_grapheme.jl re-reads the pinned file's columns and compares every entry, and compares the
# overlays with Base's at every pair of boundclasses and over stateful sequences, natively and compiled.

# utf8proc.h:401-427 utf8proc_boundclass_t's values, which grapheme_break_simple and grapheme_break_extended compare.
# Each is pinned at the enum's declaration, the line that closes it (`} utf8proc_boundclass_t;`, utf8proc.h:428, and
# `} utf8proc_indic_conjunct_break_t;`, :436): in C an enumerator is no declaration of its own but a constant the
# enum specifier's enumerator list declares (C11 6.7.2.2p3), and that `typedef enum { ... } T;` is one declaration
# whose declarator the closing line holds. The pin check reads a C declaration at column 0 (src/julia/parity.jl
# _cpp_declares), where the closing line stands; an enumerator stands at column 2 inside the body. Each reason
# names its enumerator's own line and value; test/src/unicode_grapheme.jl reads every enumerator of both enums from
# the pinned utf8proc.h and compares each constant's value.
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_START = 0, utf8proc.h:401; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_START = Int32(0)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_OTHER = 1, utf8proc.h:402; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_OTHER = Int32(1)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_CR = 2, utf8proc.h:403; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_CR = Int32(2)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_LF = 3, utf8proc.h:404; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_LF = Int32(3)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_CONTROL = 4, utf8proc.h:405; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_CONTROL = Int32(4)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_EXTEND = 5, utf8proc.h:406; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_EXTEND = Int32(5)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_L = 6, utf8proc.h:407; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_L = Int32(6)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_V = 7, utf8proc.h:408; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_V = Int32(7)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_T = 8, utf8proc.h:409; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_T = Int32(8)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_LV = 9, utf8proc.h:410; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_LV = Int32(9)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_LVT = 10, utf8proc.h:411; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_LVT = Int32(10)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_REGIONAL_INDICATOR = 11, utf8proc.h:412; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_REGIONAL_INDICATOR = Int32(11)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_SPACINGMARK = 12, utf8proc.h:413; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_SPACINGMARK = Int32(12)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_PREPEND = 13, utf8proc.h:414; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_PREPEND = Int32(13)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_ZWJ = 14, utf8proc.h:415; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_ZWJ = Int32(14)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_EXTENDED_PICTOGRAPHIC = 19, utf8proc.h:426; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_EXTENDED_PICTOGRAPHIC = Int32(19)
@quarantine pin"precedent(utf8proc: utf8proc.h:428 utf8proc_boundclass_t)" "utf8proc_boundclass_t's enumerator UTF8PROC_BOUNDCLASS_E_ZWG = 20, utf8proc.h:427; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_BOUNDCLASS_E_ZWG = Int32(20)

# utf8proc.h:431-435 utf8proc_indic_conjunct_break_t's values, which grapheme_break_extended compares
@quarantine pin"precedent(utf8proc: utf8proc.h:436 utf8proc_indic_conjunct_break_t)" "utf8proc_indic_conjunct_break_t's enumerator UTF8PROC_INDIC_CONJUNCT_BREAK_NONE = 0, utf8proc.h:432; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_INDIC_CONJUNCT_BREAK_NONE = Int32(0)
@quarantine pin"precedent(utf8proc: utf8proc.h:436 utf8proc_indic_conjunct_break_t)" "utf8proc_indic_conjunct_break_t's enumerator UTF8PROC_INDIC_CONJUNCT_BREAK_LINKER = 1, utf8proc.h:433; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_INDIC_CONJUNCT_BREAK_LINKER = Int32(1)
@quarantine pin"precedent(utf8proc: utf8proc.h:436 utf8proc_indic_conjunct_break_t)" "utf8proc_indic_conjunct_break_t's enumerator UTF8PROC_INDIC_CONJUNCT_BREAK_CONSONANT = 2, utf8proc.h:434; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_INDIC_CONJUNCT_BREAK_CONSONANT = Int32(2)
@quarantine pin"precedent(utf8proc: utf8proc.h:436 utf8proc_indic_conjunct_break_t)" "utf8proc_indic_conjunct_break_t's enumerator UTF8PROC_INDIC_CONJUNCT_BREAK_EXTEND = 3, utf8proc.h:435; a wasm module has no libjulia whose utf8proc.h holds it" Core.Int32 const UTF8PROC_INDIC_CONJUNCT_BREAK_EXTEND = Int32(3)

# utf8proc.c:261 grapheme_break_simple: TR29's rules between a boundclass and the next, GB1 to GB999, C's chain of
# conditionals as it stands, each rule's comment beside its test
@quarantine pin"precedent(utf8proc: utf8proc.c:261 grapheme_break_simple)" "utf8proc's grapheme break between two boundclasses without state, since a wasm module has no libjulia to call" Base.:(==) function grapheme_break_simple(lbc::Int32, tbc::Int32)::Bool
    return (lbc == UTF8PROC_BOUNDCLASS_START) ? true :                                  # GB1
        (lbc == UTF8PROC_BOUNDCLASS_CR &&                                               # GB3
         tbc == UTF8PROC_BOUNDCLASS_LF) ? false :                                       # ---
        (lbc >= UTF8PROC_BOUNDCLASS_CR && lbc <= UTF8PROC_BOUNDCLASS_CONTROL) ? true :  # GB4
        (tbc >= UTF8PROC_BOUNDCLASS_CR && tbc <= UTF8PROC_BOUNDCLASS_CONTROL) ? true :  # GB5
        (lbc == UTF8PROC_BOUNDCLASS_L &&                                                # GB6
         (tbc == UTF8PROC_BOUNDCLASS_L ||                                               # ---
          tbc == UTF8PROC_BOUNDCLASS_V ||                                               # ---
          tbc == UTF8PROC_BOUNDCLASS_LV ||                                              # ---
          tbc == UTF8PROC_BOUNDCLASS_LVT)) ? false :                                    # ---
        ((lbc == UTF8PROC_BOUNDCLASS_LV ||                                              # GB7
          lbc == UTF8PROC_BOUNDCLASS_V) &&                                              # ---
         (tbc == UTF8PROC_BOUNDCLASS_V ||                                               # ---
          tbc == UTF8PROC_BOUNDCLASS_T)) ? false :                                      # ---
        ((lbc == UTF8PROC_BOUNDCLASS_LVT ||                                             # GB8
          lbc == UTF8PROC_BOUNDCLASS_T) &&                                              # ---
         tbc == UTF8PROC_BOUNDCLASS_T) ? false :                                        # ---
        (tbc == UTF8PROC_BOUNDCLASS_EXTEND ||                                           # GB9
         tbc == UTF8PROC_BOUNDCLASS_ZWJ ||                                              # ---
         tbc == UTF8PROC_BOUNDCLASS_SPACINGMARK ||                                      # GB9a
         lbc == UTF8PROC_BOUNDCLASS_PREPEND) ? false :                                  # GB9b
        (lbc == UTF8PROC_BOUNDCLASS_E_ZWG &&                                            # GB11 (requires additional handling below)
         tbc == UTF8PROC_BOUNDCLASS_EXTENDED_PICTOGRAPHIC) ? false :                    # ----
        (lbc == UTF8PROC_BOUNDCLASS_REGIONAL_INDICATOR &&                               # GB12/13 (requires additional handling below)
         tbc == UTF8PROC_BOUNDCLASS_REGIONAL_INDICATOR) ? false :                       # ----
        true                                                                            # GB999
end

# utf8proc.c:291 grapheme_break_extended: with a state, the boundclass and Indic_Conjunct_Break it carries stand
# for the last code point's (GB9c, GB11, GB12/13), its first byte the boundclass and its second the
# indic_conjunct_break, and it is updated with the next's; without one (C's NULL), grapheme_break_simple
@quarantine pin"precedent(utf8proc: utf8proc.c:291 grapheme_break_extended)" "utf8proc's grapheme break between two code points' boundclasses and Indic_Conjunct_Break values, reading and updating the state when there is one, since a wasm module has no libjulia to call; Julia differs: C's state pointer is a Ref, *state its [], and NULL is nothing" Base.:(==) function grapheme_break_extended(lbc::Int32, tbc::Int32, licb::Int32, ticb::Int32, state::Union{Nothing,Ref{Int32}})::Bool
    if state !== nothing
        local state_bc::Int32, state_icb::Int32  # boundclass and indic_conjunct_break state
        if state[] == Int32(0)  # state initialization
            state_bc = lbc
            state_icb = licb == UTF8PROC_INDIC_CONJUNCT_BREAK_CONSONANT ? licb : UTF8PROC_INDIC_CONJUNCT_BREAK_NONE
        else  # lbc and licb are already encoded in *state
            state_bc = state[] & Int32(0xff)  # 1st byte of state is bound class
            state_icb = state[] >> 8          # 2nd byte of state is indic conjunct break
        end

        local break_permitted::Bool = grapheme_break_simple(state_bc, tbc) &&
            !(state_icb == UTF8PROC_INDIC_CONJUNCT_BREAK_LINKER &&
              ticb == UTF8PROC_INDIC_CONJUNCT_BREAK_CONSONANT)  # GB9c

        # Special support for GB9c.  Don't break between two consonants
        # separated 1+ linker characters and 0+ extend characters in any order.
        # After a consonant, we enter LINKER state after at least one linker.
        if ticb == UTF8PROC_INDIC_CONJUNCT_BREAK_CONSONANT ||
           state_icb == UTF8PROC_INDIC_CONJUNCT_BREAK_CONSONANT ||
           state_icb == UTF8PROC_INDIC_CONJUNCT_BREAK_EXTEND
            state_icb = ticb
        elseif state_icb == UTF8PROC_INDIC_CONJUNCT_BREAK_LINKER
            state_icb = ticb == UTF8PROC_INDIC_CONJUNCT_BREAK_EXTEND ?
                        UTF8PROC_INDIC_CONJUNCT_BREAK_LINKER : ticb
        end

        # Special support for GB 12/13 made possible by GB999. After two RI
        # class codepoints we want to force a break. Do this by resetting the
        # second RI's bound class to UTF8PROC_BOUNDCLASS_OTHER, to force a break
        # after that character according to GB999 (unless of course such a break is
        # forbidden by a different rule such as GB9).
        if state_bc == tbc && tbc == UTF8PROC_BOUNDCLASS_REGIONAL_INDICATOR
            state_bc = UTF8PROC_BOUNDCLASS_OTHER
        # Special support for GB11 (emoji extend* zwj / emoji)
        elseif state_bc == UTF8PROC_BOUNDCLASS_EXTENDED_PICTOGRAPHIC
            if tbc == UTF8PROC_BOUNDCLASS_EXTEND  # fold EXTEND codepoints into emoji
                state_bc = UTF8PROC_BOUNDCLASS_EXTENDED_PICTOGRAPHIC
            elseif tbc == UTF8PROC_BOUNDCLASS_ZWJ
                state_bc = UTF8PROC_BOUNDCLASS_E_ZWG  # state to record emoji+zwg combo
            else
                state_bc = tbc
            end
        else
            state_bc = tbc
        end

        state[] = state_bc + (state_icb << 8)
        return break_permitted
    else
        return grapheme_break_simple(lbc, tbc)
    end
end

# utf8proc.c:345 utf8proc_grapheme_break_stateful: the boundclasses and Indic_Conjunct_Break values of the two code
# points' properties, each read from its column of utf8proc_get_property's entry
@quarantine pin"precedent(utf8proc: utf8proc.c:345 utf8proc_grapheme_break_stateful)" "utf8proc's grapheme break between two code points, reading and updating the state when there is one, since a wasm module has no libjulia to call; Julia differs: C's state pointer is a Ref, and NULL is nothing" Base.getindex function utf8proc_grapheme_break_stateful(c1::Int32, c2::Int32, state::Union{Nothing,Ref{Int32}})::Bool
    local p1 = utf8proc_get_property(c1)
    local p2 = utf8proc_get_property(c2)
    return grapheme_break_extended(Int32(getindex(UTF8PROC_PROPERTIES_BOUNDCLASS, p1 + 1)),
                                   Int32(getindex(UTF8PROC_PROPERTIES_BOUNDCLASS, p2 + 1)),
                                   Int32(getindex(UTF8PROC_PROPERTIES_INDIC_CONJUNCT_BREAK, p1 + 1)),
                                   Int32(getindex(UTF8PROC_PROPERTIES_INDIC_CONJUNCT_BREAK, p2 + 1)),
                                   state)
end

# utf8proc.c:358 utf8proc_grapheme_break: the stateful break with no state, C's NULL
@quarantine pin"precedent(utf8proc: utf8proc.c:358 utf8proc_grapheme_break)" "utf8proc's grapheme break between two code points without state, since a wasm module has no libjulia to call; Julia differs: C's NULL state is nothing" Core.nothing function utf8proc_grapheme_break(c1::Int32, c2::Int32)::Bool
    return utf8proc_grapheme_break_stateful(c1, c2, nothing)
end

# Base's own bodies (julia/base/strings/unicode.jl:794, :801), each foreigncall the port above: the foreigncall
# converts each AbstractChar argument by cconvert(UInt32, c), convert, to the bits C takes as a utf8proc_int32_t,
# and passes the Ref{Int32} as the pointer to its value, which the port reads and writes as state[]
@quarantine pin"julia/base/strings/unicode.jl:794 isgraphemebreak" "Base's isgraphemebreak is a utf8proc_grapheme_break foreigncall into libjulia's utf8proc; a wasm module has no libjulia, so utf8proc's C over its pinned tables" Base.Unicode.isgraphemebreak @consistent_overlay METHOD_TABLE Base.Unicode.isgraphemebreak(c1::AbstractChar, c2::AbstractChar)::Bool =
    Base.ismalformed(c1) || Base.ismalformed(c2) ||
    utf8proc_grapheme_break(reinterpret(Int32, convert(UInt32, c1)), reinterpret(Int32, convert(UInt32, c2)))

@quarantine pin"julia/base/strings/unicode.jl:801 isgraphemebreak!" "Base's isgraphemebreak! is a utf8proc_grapheme_break_stateful foreigncall into libjulia's utf8proc, its Ref{Int32} passed as a pointer (pointer_from_objref's jl_value_ptr); a wasm module has no libjulia, so utf8proc's C over its pinned tables, the Ref read and written as C reads and writes the pointer" Base.Unicode.isgraphemebreak! @consistent_overlay METHOD_TABLE @inline function Base.Unicode.isgraphemebreak!(state::Ref{Int32}, c1::AbstractChar, c2::AbstractChar)::Bool
    if Base.ismalformed(c1) || Base.ismalformed(c2)
        state[] = 0
        return true
    end
    return utf8proc_grapheme_break_stateful(reinterpret(Int32, convert(UInt32, c1)), reinterpret(Int32, convert(UInt32, c2)), state)
end

# Base's _isoperator by overlay (julia/base/show.jl:1577): Base passes the name as a Cstring to libjulia's
# jl_is_operator (julia/src/ast.c:992), which interns it as a flisp symbol and applies the flisp parser's
# operator? to it, and a wasm module has no libjulia and no flisp to call. The port follows the C and the
# parser's own definitions: operator? (julia-parser.scm line 142) is a SuffSet of the parser's operator
# list, membership after maybe-strip-op-suffix (line 66), whose strip-op-suffix is the C builtin
# fl_julia_strip_op_suffix (julia/src/flisp/julia_extensions.c:245), walking the name's characters by
# u8_nextchar (julia/src/support/utf8.c:269) to the first jl_op_suffix_char (julia_extensions.c:163). The
# operator lists are julia-parser.scm's definitions at the julia pin, their symbols copied as written and
# built as the parser builds them, when WasmTarget loads. The overlay is consistent: natively it computes
# Base's answer, which test/src/julia_parser_ops.jl compares at every operator the pinned julia-parser.scm's
# defines name, its dotted and suffixed forms and every character to U+FFFF, and test/src/unicode.jl
# re-reads the C tables copied here from their pinned files.

# julia-parser.scm's operator lists at the julia pin, each definition copied from its own define and pinned at
# that line (julia/src/julia-parser.scm, a unit of JULIA_FILES), a |...| symbol read as femtolisp reads it; the
# derived lists (prec-names, no-suffix?, operators) built from them by the parser's own rules when WasmTarget loads

# femtolisp's add-dots: each operator, then each with a `.` before it (its elementwise form)
@quarantine pin"julia/src/julia-parser.scm:4 add-dots" "the femtolisp parser makes each operator's dotted form by add-dots; its tables are built by it" Base.vcat add_dots(ops::Vector{String})::Vector{String} =
    vcat(ops, String["." * op for op in ops])

# julia/src/julia-parser.scm:6 prec-assignment
@quarantine pin"julia/src/julia-parser.scm:6 prec-assignment" "the femtolisp parser's assignment operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_ASSIGNMENT::Vector{String} =
    vcat(add_dots(String["=", "+=", "-=", "−=", "*=", "/=", "//=", "\\=", "^=", "÷=", "%=", "<<=", ">>=", ">>>=", "|=", "&=", "⊻=", "≔", "⩴", "≕"]),
         add_dots(String["~"]),
         String[":=", "\$="])

# julia/src/julia-parser.scm:11 prec-pair
@quarantine pin"julia/src/julia-parser.scm:11 prec-pair" "the femtolisp parser's pair operator, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_PAIR::Vector{String} =
    vcat(add_dots(String["=>"]))

# julia/src/julia-parser.scm:12 prec-conditional
@quarantine pin"julia/src/julia-parser.scm:12 prec-conditional" "the femtolisp parser's conditional operator, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_CONDITIONAL::Vector{String} =
    vcat(String["?"])

# julia/src/julia-parser.scm:13 prec-arrow
@quarantine pin"julia/src/julia-parser.scm:13 prec-arrow" "the femtolisp parser's arrow operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_ARROW::Vector{String} =
    vcat(add_dots(String["←", "→", "↔", "↚", "↛", "↞", "↠", "↢", "↣", "↦", "↤", "↮", "⇎", "⇍", "⇏", "⇐", "⇒", "⇔", "⇴", "⇶", "⇷", "⇸", "⇹", "⇺", "⇻", "⇼", "⇽", "⇾", "⇿", "⟵", "⟶", "⟷", "⟹", "⟺", "⟻", "⟼", "⟽", "⟾", "⟿", "⤀", "⤁", "⤂", "⤃", "⤄", "⤅", "⤆", "⤇", "⤌", "⤍", "⤎", "⤏", "⤐", "⤑", "⤔", "⤕", "⤖", "⤗", "⤘", "⤝", "⤞", "⤟", "⤠", "⥄", "⥅", "⥆", "⥇", "⥈", "⥊", "⥋", "⥎", "⥐", "⥒", "⥓", "⥖", "⥗", "⥚", "⥛", "⥞", "⥟", "⥢", "⥤", "⥦", "⥧", "⥨", "⥩", "⥪", "⥫", "⥬", "⥭", "⥰", "⧴", "⬱", "⬰", "⬲", "⬳", "⬴", "⬵", "⬶", "⬷", "⬸", "⬹", "⬺", "⬻", "⬼", "⬽", "⬾", "⬿", "⭀", "⭁", "⭂", "⭃", "⥷", "⭄", "⥺", "⭇", "⭈", "⭉", "⭊", "⭋", "⭌", "￩", "￫", "⇜", "⇝", "↜", "↝", "↩", "↪", "↫", "↬", "↼", "↽", "⇀", "⇁", "⇄", "⇆", "⇇", "⇉", "⇋", "⇌", "⇚", "⇛", "⇠", "⇢", "↷", "↶", "↺", "↻", "-->", "<--", "<-->", "🢲"]))

# julia/src/julia-parser.scm:14 prec-lazy-or
@quarantine pin"julia/src/julia-parser.scm:14 prec-lazy-or" "the femtolisp parser's lazy or, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_LAZY_OR::Vector{String} =
    vcat(add_dots(String["||"]))

# julia/src/julia-parser.scm:15 prec-lazy-and
@quarantine pin"julia/src/julia-parser.scm:15 prec-lazy-and" "the femtolisp parser's lazy and, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_LAZY_AND::Vector{String} =
    vcat(add_dots(String["&&"]))

# julia/src/julia-parser.scm:16 prec-comparison
@quarantine pin"julia/src/julia-parser.scm:16 prec-comparison" "the femtolisp parser's comparison operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_COMPARISON::Vector{String} =
    vcat(String["in", "isa"],
         add_dots(String[">", "<", ">=", "≥", "<=", "≤", "==", "===", "≡", "!=", "≠", "!==", "≢", "∈", "∉", "∋", "∌", "⊆", "⊈", "⊂", "⊄", "⊊", "∝", "∊", "∍", "∥", "∦", "∷", "∺", "∻", "∽", "∾", "≁", "≃", "≂", "≄", "≅", "≆", "≇", "≈", "≉", "≊", "≋", "≌", "≍", "≎", "≐", "≑", "≒", "≓", "≖", "≗", "≘", "≙", "≚", "≛", "≜", "≝", "≞", "≟", "≣", "≦", "≧", "≨", "≩", "≪", "≫", "≬", "≭", "≮", "≯", "≰", "≱", "≲", "≳", "≴", "≵", "≶", "≷", "≸", "≹", "≺", "≻", "≼", "≽", "≾", "≿", "⊀", "⊁", "⊃", "⊅", "⊇", "⊉", "⊋", "⊏", "⊐", "⊑", "⊒", "⊜", "⊩", "⊬", "⊮", "⊰", "⊱", "⊲", "⊳", "⊴", "⊵", "⊶", "⊷", "⋍", "⋐", "⋑", "⋕", "⋖", "⋗", "⋘", "⋙", "⋚", "⋛", "⋜", "⋝", "⋞", "⋟", "⋠", "⋡", "⋢", "⋣", "⋤", "⋥", "⋦", "⋧", "⋨", "⋩", "⋪", "⋫", "⋬", "⋭", "⋲", "⋳", "⋴", "⋵", "⋶", "⋷", "⋸", "⋹", "⋺", "⋻", "⋼", "⋽", "⋾", "⋿", "⟈", "⟉", "⟒", "⦷", "⧀", "⧁", "⧡", "⧣", "⧤", "⧥", "⩦", "⩧", "⩪", "⩫", "⩬", "⩭", "⩮", "⩯", "⩰", "⩱", "⩲", "⩳", "⩵", "⩶", "⩷", "⩸", "⩹", "⩺", "⩻", "⩼", "⩽", "⩾", "⩿", "⪀", "⪁", "⪂", "⪃", "⪄", "⪅", "⪆", "⪇", "⪈", "⪉", "⪊", "⪋", "⪌", "⪍", "⪎", "⪏", "⪐", "⪑", "⪒", "⪓", "⪔", "⪕", "⪖", "⪗", "⪘", "⪙", "⪚", "⪛", "⪜", "⪝", "⪞", "⪟", "⪠", "⪡", "⪢", "⪣", "⪤", "⪥", "⪦", "⪧", "⪨", "⪩", "⪪", "⪫", "⪬", "⪭", "⪮", "⪯", "⪰", "⪱", "⪲", "⪳", "⪴", "⪵", "⪶", "⪷", "⪸", "⪹", "⪺", "⪻", "⪼", "⪽", "⪾", "⪿", "⫀", "⫁", "⫂", "⫃", "⫄", "⫅", "⫆", "⫇", "⫈", "⫉", "⫊", "⫋", "⫌", "⫍", "⫎", "⫏", "⫐", "⫑", "⫒", "⫓", "⫔", "⫕", "⫖", "⫗", "⫘", "⫙", "⫷", "⫸", "⫹", "⫺", "⊢", "⊣", "⟂", "⫪", "⫫", "<:", ">:"]))

# julia/src/julia-parser.scm:19 prec-pipe<
@quarantine pin"julia/src/julia-parser.scm:19 prec-pipe<" "the femtolisp parser's left pipes, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_PIPE_LT::Vector{String} =
    vcat(String[".<|", "<|"])

# julia/src/julia-parser.scm:20 prec-pipe>
@quarantine pin"julia/src/julia-parser.scm:20 prec-pipe>" "the femtolisp parser's right pipes, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_PIPE_GT::Vector{String} =
    vcat(String[".|>", "|>"])

# julia/src/julia-parser.scm:21 prec-colon
@quarantine pin"julia/src/julia-parser.scm:21 prec-colon" "the femtolisp parser's colon operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_COLON::Vector{String} =
    vcat(String[":", ".."], add_dots(String["…", "⁝", "⋮", "⋱", "⋰", "⋯"]))

# julia/src/julia-parser.scm:22 prec-plus
@quarantine pin"julia/src/julia-parser.scm:22 prec-plus" "the femtolisp parser's plus operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_PLUS::Vector{String} =
    vcat(String["\$"],
         add_dots(String["+", "-", "−", "¦", "|", "⊕", "⊖", "⊞", "⊟", "++", "∪", "∨", "⊔", "±", "∓", "∔", "∸", "≏", "⊎", "⊻", "⊽", "⋎", "⋓", "⟇", "⧺", "⧻", "⨈", "⨢", "⨣", "⨤", "⨥", "⨦", "⨧", "⨨", "⨩", "⨪", "⨫", "⨬", "⨭", "⨮", "⨹", "⨺", "⩁", "⩂", "⩅", "⩊", "⩌", "⩏", "⩐", "⩒", "⩔", "⩖", "⩗", "⩛", "⩝", "⩡", "⩢", "⩣"]))

# julia/src/julia-parser.scm:24 prec-times
@quarantine pin"julia/src/julia-parser.scm:24 prec-times" "the femtolisp parser's times operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_TIMES::Vector{String} =
    vcat(add_dots(String["*", "/", "⌿", "÷", "%", "&", "·", "·", "⋅", "∘", "×", "\\", "∩", "∧", "⊗", "⊘", "⊙", "⊚", "⊛", "⊠", "⊡", "⊓", "∗", "∙", "∤", "⅋", "≀", "⊼", "⋄", "⋆", "⋇", "⋉", "⋊", "⋋", "⋌", "⋏", "⋒", "⟑", "⦸", "⦼", "⦾", "⦿", "⧶", "⧷", "⨇", "⨰", "⨱", "⨲", "⨳", "⨴", "⨵", "⨶", "⨷", "⨸", "⨻", "⨼", "⨽", "⩀", "⩃", "⩄", "⩋", "⩍", "⩎", "⩑", "⩓", "⩕", "⩘", "⩚", "⩜", "⩞", "⩟", "⩠", "⫛", "⊍", "▷", "⨝", "⟕", "⟖", "⟗", "⨟"]))

# julia/src/julia-parser.scm:25 prec-rational
@quarantine pin"julia/src/julia-parser.scm:25 prec-rational" "the femtolisp parser's rational operator, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_RATIONAL::Vector{String} =
    vcat(add_dots(String["//"]))

# julia/src/julia-parser.scm:26 prec-bitshift
@quarantine pin"julia/src/julia-parser.scm:26 prec-bitshift" "the femtolisp parser's bit shifts, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_BITSHIFT::Vector{String} =
    vcat(add_dots(String["<<", ">>", ">>>"]))

# julia/src/julia-parser.scm:30 prec-power
@quarantine pin"julia/src/julia-parser.scm:30 prec-power" "the femtolisp parser's power operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_POWER::Vector{String} =
    vcat(add_dots(String["^", "↑", "↓", "⇵", "⟰", "⟱", "⤈", "⤉", "⤊", "⤋", "⤒", "⤓", "⥉", "⥌", "⥍", "⥏", "⥑", "⥔", "⥕", "⥘", "⥙", "⥜", "⥝", "⥠", "⥡", "⥣", "⥥", "⥮", "⥯", "￪", "￬"]))

# julia/src/julia-parser.scm:31 prec-decl
@quarantine pin"julia/src/julia-parser.scm:31 prec-decl" "the femtolisp parser's declaration operator, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_DECL::Vector{String} =
    vcat(String["::"])

# julia/src/julia-parser.scm:33 prec-dot
@quarantine pin"julia/src/julia-parser.scm:33 prec-dot" "the femtolisp parser's dot, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const PREC_DOT::Vector{String} =
    vcat(String["."])

# julia/src/julia-parser.scm:99 unary-ops
@quarantine pin"julia/src/julia-parser.scm:99 unary-ops" "the femtolisp parser's unary operators, copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const UNARY_OPS::Vector{String} =
    vcat(String["<:", ">:"], add_dots(String["+", "-", "!", "~", "¬", "√", "∛", "∜", "⋆", "±", "∓"]))

# the parser's precedence tables in their order (prec-names), each a table above
@quarantine pin"julia/src/julia-parser.scm:35 prec-names" "the femtolisp parser lists its precedence tables in order; operators is built from all of them" Base.Vector const PREC_NAMES::Vector{Vector{String}} =
    Vector{String}[PREC_ASSIGNMENT, PREC_PAIR, PREC_CONDITIONAL, PREC_ARROW, PREC_LAZY_OR, PREC_LAZY_AND, PREC_COMPARISON,
     PREC_PIPE_LT, PREC_PIPE_GT, PREC_COLON, PREC_PLUS, PREC_TIMES, PREC_RATIONAL, PREC_BITSHIFT,
     PREC_POWER, PREC_DECL, PREC_DOT]

@quarantine pin"julia/src/julia-parser.scm:40 trans-op" "the femtolisp parser's transpose operator" Core.String const TRANS_OP::Core.String = ".'"
@quarantine pin"julia/src/julia-parser.scm:41 ctrans-op" "the femtolisp parser's adjoint operator" Core.String const CTRANS_OP::Core.String = "'"
@quarantine pin"julia/src/julia-parser.scm:42 vararg-op" "the femtolisp parser's splat operator" Core.String const VARARG_OP::Core.String = "..."

# the list no-suffix? is a Set of: the operators whose suffix maybe-strip-op-suffix (line 66) never strips
@quarantine pin"julia/src/julia-parser.scm:62 no-suffix?" "the femtolisp parser strips no suffix of these operators (maybe-strip-op-suffix)" Base.vcat const FL_NO_SUFFIX::Vector{String} =
    vcat(PREC_ASSIGNMENT, PREC_CONDITIONAL, PREC_LAZY_OR, PREC_LAZY_AND, PREC_COLON, PREC_DECL, PREC_DOT,
         String["->", "<:", ">:", "in", "isa", "\$"], String[CTRANS_OP, TRANS_OP, VARARG_OP])

# is-word-operator?: an operator every character of which may start an identifier (`in`, `isa`), read when WasmTarget
# loads by Base's is_id_start_char, natively flisp's identifier-start-char? builtin (jl_id_start_char)
@quarantine pin"julia/src/julia-parser.scm:126 is-word-operator?" "the parser's word operators are those spelled with identifier-start characters alone" Base.is_id_start_char is_word_operator(op::String)::Bool =
    all(Base.is_id_start_char, op)

# operators, the list operator? (line 142) is a SuffSet of: -> and the adjoint, transpose and splat operators, the unary
# operators and every precedence table's, without duplicates, less the word operators
@quarantine pin"julia/src/julia-parser.scm:129 operators" "the parser's operators, built from its tables: every symbol but a word operator" Base.filter const FL_OPERATORS::Vector{String} =
    filter(op -> !is_word_operator(op), unique(vcat(String["->", CTRANS_OP, TRANS_OP, VARARG_OP], UNARY_OPS, PREC_NAMES...)))

# julia/src/julia-parser.scm:113 syntactic-operators
@quarantine pin"julia/src/julia-parser.scm:113 syntactic-operators" "the femtolisp parser's syntactic operators (special forms), copied from its define; jl_is_operator reads it (julia/src/ast.c:992), and a wasm module has no libjulia whose parser holds it" Base.vcat const SYNTACTIC_OPERATORS::Vector{String} =
    vcat(add_dots(String["&&", "||", "=", "+=", "-=", "*=", "/=", "//=", "\\=", "^=", "÷=", "%=", "<<=", ">>=", ">>>=", "|=", "&=", "⊻="]),
         String[":=", "\$=", ".", "...", "->"])


# utf8.c:43 offsetsFromUTF8, its lines 44-45, C's UL suffixes dropped: what u8_nextchar subtracts from a
# sequence of each length's shifted bytes
@quarantine pin"julia/src/support/utf8.c:43 offsetsFromUTF8" "the table u8_nextchar subtracts by a sequence's length; a wasm module has no libjulia whose utf8.c holds it, so its entries are copied from the pinned file" Core.UInt32 const U8_OFFSETS_FROM_UTF8 = UInt32[
    0x00000000, 0x00003080, 0x000E2080,
    0x03C82080, 0xFA082080, 0x82082080
]

# utf8.c:48 trailingBytesForUTF8, its lines 49-56: the bytes after a sequence's first, by that byte
@quarantine pin"julia/src/support/utf8.c:48 trailingBytesForUTF8" "the table u8_seqlen reads a sequence's length from by its first byte; a wasm module has no libjulia whose utf8.c holds it, so its entries are copied from the pinned file" Core.UInt8 const U8_TRAILING_BYTES = UInt8[
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
    0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
    1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,
    2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2, 3,3,3,3,3,3,3,3,4,4,4,4,5,5,5,5
]

# utf8.c:269 u8_nextchar: the character whose sequence starts at byte offset i (from 0) of s, and the offset
# after it: u8_seqlen's bytes (utf8.c:60, trailingBytesForUTF8 of the first byte, plus one) shifted in six
# bits at a time, offsetsFromUTF8 of the length subtracted, uint32_t's arithmetic, UInt32's. C reads the
# name's bytes and then the NUL flisp's strcpy stores after them (julia/src/flisp/flisp.c:217 mk_symbol), a
# defined read: the byte at offset ncodeunits(s) is that NUL, 0x00, so a sequence cut off by the name's end
# decodes with it as C decodes it ("+\xce" is '+' and U+0300). Julia differs: past the NUL C reads bytes it
# leaves undefined (flisp's malloc padding or beyond), which the port reads as zeros. A walk that passes the
# NUL interns the name itself whatever those bytes are (strncpy stops at the NUL), so the zeros change only
# a decode that depends on them, a three- or four-byte lead at the name's end ("+\xe3" decodes 0xe3, NUL, 0
# as U+0F80, a suffix, as the port's zeros give, and as libjulia answers where those bytes are zero, as on
# macOS; on linux x86_64 libjulia reads bytes C never wrote, so its answer there is not fixed);
# formal(dev/formal/StripWalk.tla) PortAgreesWhereDefined, PortIsZeroGarbage models the walk
@quarantine pin"julia/src/support/utf8.c:269 u8_nextchar" "the next character of a symbol's name, read from its bytes and the NUL after them as libjulia's UTF-8 support reads it; a wasm module has no libjulia to call; Julia differs: the bytes past that NUL, undefined in C, read as zeros" Base.codeunit function u8_nextchar(s::String, i::Int)::Tuple{UInt32,Int}
    local n = ncodeunits(s)
    local byte(k::Int) = k >= n ? 0x00 : codeunit(s, k + 1)
    local ch = UInt32(0)
    local sz = Int(getindex(U8_TRAILING_BYTES, Int(byte(i)) + 1)) + 1
    for _ in 1:sz
        ch <<= 6
        ch += byte(i)
        i += 1
    end
    ch -= getindex(U8_OFFSETS_FROM_UTF8, sz)
    return ch, i
end

# julia_opsuffs.h:11 opsuffs, its lines 12-128, each C comment a Julia one: the code points other than
# combining marks allowed as an operator's suffix, primes and sub- and superscripts
@quarantine pin"julia/src/flisp/julia_opsuffs.h:11 opsuffs" "the operator suffixes jl_op_suffix_char hashes; a wasm module has no libjulia whose julia_opsuffs.h holds them, so its entries are copied from the pinned file" Core.UInt32 const JL_OPSUFFS = UInt32[
   0x000000b2, # ²
   0x000000b3, # ³
   0x000000b9, # ¹
   0x000002b0, # ʰ
   0x000002b2, # ʲ
   0x000002b3, # ʳ
   0x000002b7, # ʷ
   0x000002b8, # ʸ
   0x000002e1, # ˡ
   0x000002e2, # ˢ
   0x000002e3, # ˣ
   0x00001d2c, # ᴬ
   0x00001d2e, # ᴮ
   0x00001d30, # ᴰ
   0x00001d31, # ᴱ
   0x00001d33, # ᴳ
   0x00001d34, # ᴴ
   0x00001d35, # ᴵ
   0x00001d36, # ᴶ
   0x00001d37, # ᴷ
   0x00001d38, # ᴸ
   0x00001d39, # ᴹ
   0x00001d3a, # ᴺ
   0x00001d3c, # ᴼ
   0x00001d3e, # ᴾ
   0x00001d3f, # ᴿ
   0x00001d40, # ᵀ
   0x00001d41, # ᵁ
   0x00001d42, # ᵂ
   0x00001d43, # ᵃ
   0x00001d47, # ᵇ
   0x00001d48, # ᵈ
   0x00001d49, # ᵉ
   0x00001d4d, # ᵍ
   0x00001d4f, # ᵏ
   0x00001d50, # ᵐ
   0x00001d52, # ᵒ
   0x00001d56, # ᵖ
   0x00001d57, # ᵗ
   0x00001d58, # ᵘ
   0x00001d5b, # ᵛ
   0x00001d5d, # ᵝ
   0x00001d5e, # ᵞ
   0x00001d5f, # ᵟ
   0x00001d60, # ᵠ
   0x00001d61, # ᵡ
   0x00001d62, # ᵢ
   0x00001d63, # ᵣ
   0x00001d64, # ᵤ
   0x00001d65, # ᵥ
   0x00001d66, # ᵦ
   0x00001d67, # ᵧ
   0x00001d68, # ᵨ
   0x00001d69, # ᵩ
   0x00001d6a, # ᵪ
   0x00001d9c, # ᶜ
   0x00001da0, # ᶠ
   0x00001da5, # ᶥ
   0x00001da6, # ᶦ
   0x00001dab, # ᶫ
   0x00001db0, # ᶰ
   0x00001db8, # ᶸ
   0x00001dbb, # ᶻ
   0x00001dbf, # ᶿ
   0x00002032, # ′
   0x00002033, # ″
   0x00002034, # ‴
   0x00002035, # ‵
   0x00002036, # ‶
   0x00002037, # ‷
   0x00002057, # ⁗
   0x00002070, # ⁰
   0x00002071, # ⁱ
   0x00002074, # ⁴
   0x00002075, # ⁵
   0x00002076, # ⁶
   0x00002077, # ⁷
   0x00002078, # ⁸
   0x00002079, # ⁹
   0x0000207a, # ⁺
   0x0000207b, # ⁻
   0x0000207c, # ⁼
   0x0000207d, # ⁽
   0x0000207e, # ⁾
   0x0000207f, # ⁿ
   0x00002080, # ₀
   0x00002081, # ₁
   0x00002082, # ₂
   0x00002083, # ₃
   0x00002084, # ₄
   0x00002085, # ₅
   0x00002086, # ₆
   0x00002087, # ₇
   0x00002088, # ₈
   0x00002089, # ₉
   0x0000208a, # ₊
   0x0000208b, # ₋
   0x0000208c, # ₌
   0x0000208d, # ₍
   0x0000208e, # ₎
   0x00002090, # ₐ
   0x00002091, # ₑ
   0x00002092, # ₒ
   0x00002093, # ₓ
   0x00002095, # ₕ
   0x00002096, # ₖ
   0x00002097, # ₗ
   0x00002098, # ₘ
   0x00002099, # ₙ
   0x0000209a, # ₚ
   0x0000209b, # ₛ
   0x0000209c, # ₜ
   0x00002c7c, # ⱼ
   0x00002c7d, # ⱽ
   0x0000a71b, # ꜛ
   0x0000a71c, # ꜜ
   0x0000a71d  # ꜝ
]

# julia_extensions.c:163 jl_op_suffix_char: whether a code point may follow an operator as part of it: none
# below U+00A1 or past U+10FFFF; a combining mark (utf8proc's category, the port above, Mn, Mc or Me); else
# one of opsuffs. Julia differs: C fills a hash table of opsuffs on its first call and looks the code point
# up there, a membership the list itself answers here; C's int is a Bool
@quarantine pin"julia/src/flisp/julia_extensions.c:163 jl_op_suffix_char" "whether a code point may suffix an operator, as libjulia's flisp extension answers it; a wasm module has no libjulia to call; Julia differs: opsuffs' membership is the list's, where C hashes it" Base.in function jl_op_suffix_char(wc::UInt32)::Bool
    (wc < 0xA1 || wc > 0x10ffff) && return false
    local cat = utf8proc_category(reinterpret(Int32, wc))
    (cat == Base.Unicode.UTF8PROC_CATEGORY_MN || cat == Base.Unicode.UTF8PROC_CATEGORY_MC || cat == Base.Unicode.UTF8PROC_CATEGORY_ME) &&
        return true
    return wc in JL_OPSUFFS
end

# julia_extensions.c:245 fl_julia_strip_op_suffix: the name up to its first operator-suffix character,
# walked by u8_nextchar; the name itself where it has none (op[i], the NUL flisp's strcpy stores after
# the name's bytes, which hold none: the Cstring conversion refuses one) or begins with one; else its
# first i bytes (strncpy into a fresh block, interned), copied into a fresh String (wasm_string_copy!).
# Julia differs: a symbol is its name, a String, where flisp interns a fresh one; and where a sequence cut
# off by the name's end took the NUL into its character (u8_nextchar) and that character is no suffix, the
# walk's next offset is past the NUL, where C's op[i] reads undefined bytes: the walk ends there, the name
# unstripped, which C's answer is too whatever those bytes are, a strip there copying the name only up to
# its NUL (formal(dev/formal/StripWalk.tla) StripPastNulIsName)
@quarantine pin"julia/src/flisp/julia_extensions.c:245 fl_julia_strip_op_suffix" "an operator's name without its suffix, as libjulia's flisp builtin strip-op-suffix strips it; a wasm module has no libjulia to call; Julia differs: a symbol is its name, a String, where flisp interns one" Base._string_n function fl_julia_strip_op_suffix(op::String)::String
    local n = ncodeunits(op)
    local i = 0
    while i < n
        local wc, j = u8_nextchar(op, i)
        in_runs(wc, OP_SUFFIX_RUNS) && break
        i = j
    end
    i < n || return op
    i == 0 && return op
    local opnew = Base._string_n(i)
    wasm_string_copy!(opnew, 0, op, 0, i)
    return opnew
end

# ast.c:992 jl_is_operator: flisp's operator? applied to the name (julia-parser.scm line 142, the SuffSet,
# line 75, of FL_OPERATORS), true where it answers #t: maybe-strip-op-suffix (line 66), the name stripped
# of its suffix unless nothing was stripped or the stripped name is in no-suffix?'s list (FL_NO_SUFFIX),
# then its membership in the list (Set, line 44, eq? of interned symbols, the names' equality). Julia
# differs: a symbol is its name, a String, and Set's membership is the list's (in) where flisp builds a
# memq or a hash table by the list's length; C's int is a Cint
@quarantine pin"julia/src/ast.c:992 jl_is_operator" "whether a name is an operator, as libjulia asks the flisp parser's operator?; a wasm module has no libjulia and no flisp to call; Julia differs: a symbol is its name, a String, and a Set's membership is the list's" Base.in function jl_is_operator(sym::String)::Cint
    local op_ = fl_julia_strip_op_suffix(sym)
    local op = op_ === sym || op_ in FL_NO_SUFFIX ? sym : op_
    return Cint(op in FL_OPERATORS)
end

# Base's own body (julia/base/show.jl:1577), its ccall of jl_is_operator the port above: cconvert to a
# Cstring is the String or Symbol itself (julia/base/strings/cstring.jl:65, :105), and unsafe_convert of a
# String (cstring.jl:83) throws Base's ArgumentError where memchr finds a NUL in its bytes (containsnul,
# cstring.jl:78, its memchr the walk of src/patch/string.jl), a Symbol's name holding none (its
# unsafe_convert, cstring.jl:106, checks nothing); the name is the String or the Symbol's (wasm_symbol_name)
@quarantine pin"julia/base/show.jl:1577 _isoperator" "Base's _isoperator is a jl_is_operator foreigncall into libjulia's flisp parser through a Cstring; a wasm module has no libjulia, so the port of jl_is_operator, after the Cstring conversion's NUL check" Base._isoperator @consistent_overlay METHOD_TABLE function Base._isoperator(s::Union{String,Symbol})::Bool
    s isa String && Base.containsnul(s) &&
        throw(ArgumentError("embedded NULs are not allowed in C strings: $(repr(s))"))
    return jl_is_operator(s isa Symbol ? wasm_symbol_name(s) : s) != 0
end

# syntactic-op? (julia-parser.scm line 118): membership in syntactic-operators (a Set, line 44; no suffix strip, unlike
# operator?'s SuffSet)
@quarantine pin"julia/src/julia-parser.scm:118 syntactic-op?" "the parser's test of a syntactic operator, membership in its list" Base.in syntactic_op_p(op::String)::Bool =
    op in SYNTACTIC_OPERATORS

# ast.c:1019 jl_is_syntactic_operator: flisp's syntactic-op? applied to the name, true where it answers #t. Julia
# differs: a symbol is its name, a String; C's int is a Cint
@quarantine pin"julia/src/ast.c:1019 jl_is_syntactic_operator" "libjulia answers jl_is_syntactic_operator by the parser's syntactic-op? over the name; a wasm module has no libjulia and no flisp to call" Base.Cint jl_is_syntactic_operator(sym::String)::Cint =
    Cint(syntactic_op_p(sym))

# Base's own body (julia/base/show.jl:1605), its ccall of jl_is_syntactic_operator the port above, over the C string
# Base's conversion passes: cconvert to a Cstring is the Symbol itself (julia/base/strings/cstring.jl:105) and its
# unsafe_convert (:106) the pointer jl_symbol_name returns, with no NUL check (a Symbol's name holds no NUL: jl_symbol_n
# refuses one); the name is the Symbol's (wasm_symbol_name, dart's Symbol.getName)
@static if VERSION < v"1.14-"
@quarantine pin"julia/base/show.jl:1605 is_syntactic_operator" "Base's is_syntactic_operator is a jl_is_syntactic_operator foreigncall into libjulia's flisp parser through a Cstring; a wasm module has no libjulia, so the port over the Symbol's name" Base.is_syntactic_operator @consistent_overlay METHOD_TABLE Base.is_syntactic_operator(s::Symbol)::Bool =
    jl_is_syntactic_operator(wasm_symbol_name(s)) != 0
else
# (Julia 1.14 has it in Base.Meta)
@quarantine pin"julia/base/show.jl:1605 is_syntactic_operator" "Base's is_syntactic_operator is a jl_is_syntactic_operator foreigncall into libjulia's flisp parser through a Cstring; a wasm module has no libjulia, so the port over the Symbol's name" Base.Meta.is_syntactic_operator @consistent_overlay METHOD_TABLE Base.Meta.is_syntactic_operator(s::Symbol)::Bool =
    jl_is_syntactic_operator(wasm_symbol_name(s)) != 0
end

# Base's identifier-character predicates by overlay (julia/base/show.jl:1542 is_id_start_char, :1543
# is_id_char): Base asks libjulia's flisp extensions jl_id_start_char and jl_id_char (julia/src/flisp/
# julia_extensions.c:127, :139), and a wasm module has no libjulia to call. The port follows the C word for
# word: is_wc_cat_id_start (julia_extensions.c:67) over utf8proc's category (the port above) and the code
# point's exceptions. test/src/unicode_case.jl compares each overlay with Base's at every code point, natively.

# julia_extensions.c:67 is_wc_cat_id_start: whether a code point of category cat may start an identifier:
# a letter, Nl, Sc, an So but an arrow, U+FFFC, U+FFFD, U+233F or U+00A6, and the C's allowlists of math
# symbols, nabla and partial variants, sub- and superscript +-=(), angles, Other_ID_Start and the bold and
# double-struck digits, each as C writes it. Julia differs: C's int is a Bool
@quarantine pin"julia/src/flisp/julia_extensions.c:67 is_wc_cat_id_start" "whether a code point of a category may start an identifier, as libjulia's flisp extension answers it; a wasm module has no libjulia to call; Julia differs: C's int is a Bool" Base.:(==) function is_wc_cat_id_start(wc::UInt32, cat::Int32)::Bool
    return (cat == Base.Unicode.UTF8PROC_CATEGORY_LU || cat == Base.Unicode.UTF8PROC_CATEGORY_LL ||
            cat == Base.Unicode.UTF8PROC_CATEGORY_LT || cat == Base.Unicode.UTF8PROC_CATEGORY_LM ||
            cat == Base.Unicode.UTF8PROC_CATEGORY_LO || cat == Base.Unicode.UTF8PROC_CATEGORY_NL ||
            cat == Base.Unicode.UTF8PROC_CATEGORY_SC ||  # allow currency symbols
            # other symbols, but not arrows or replacement characters
            (cat == Base.Unicode.UTF8PROC_CATEGORY_SO && !(wc >= 0x2190 && wc <= 0x21FF) &&
             wc != 0xfffc && wc != 0xfffd &&
             wc != 0x233f &&  # notslash
             wc != 0x00a6) || # broken bar

            # math symbol (category Sm) allowlist
            (wc >= 0x2140 && wc <= 0x2a1c &&
             ((wc >= 0x2140 && wc <= 0x2144) || # ⅀, ⅁, ⅂, ⅃, ⅄
              wc == 0x223f || wc == 0x22be || wc == 0x22bf || # ∿, ⊾, ⊿
              wc == 0x22a4 || wc == 0x22a5 ||   # ⊤ ⊥

              (wc >= 0x2200 && wc <= 0x2233 &&
               (wc == 0x2202 || wc == 0x2205 || wc == 0x2206 || # ∂, ∅, ∆
                wc == 0x2207 || wc == 0x220e || wc == 0x220f || # ∇, ∎, ∏
                wc == 0x2200 || wc == 0x2203 || wc == 0x2204 || # ∀, ∃, ∄
                wc == 0x2210 || wc == 0x2211 || # ∐, ∑
                wc == 0x221e || wc == 0x221f || # ∞, ∟
                wc >= 0x222b)) || # ∫, ∬, ∭, ∮, ∯, ∰, ∱, ∲, ∳

              (wc >= 0x22c0 && wc <= 0x22c3) ||  # N-ary big ops: ⋀, ⋁, ⋂, ⋃
              (wc >= 0x25F8 && wc <= 0x25ff) ||  # ◸, ◹, ◺, ◻, ◼, ◽, ◾, ◿

              (wc >= 0x266f &&
               (wc == 0x266f || wc == 0x27d8 || wc == 0x27d9 || # ♯, ⟘, ⟙
                (wc >= 0x27c0 && wc <= 0x27c1) ||  # ⟀, ⟁
                (wc >= 0x29b0 && wc <= 0x29b4) ||  # ⦰, ⦱, ⦲, ⦳, ⦴
                (wc >= 0x2a00 && wc <= 0x2a06) ||  # ⨀, ⨁, ⨂, ⨃, ⨄, ⨅, ⨆
                (wc >= 0x2a09 && wc <= 0x2a16) ||  # ⨉, ⨊, ⨋, ⨌, ⨍, ⨎, ⨏, ⨐, ⨑, ⨒, ⨓, ⨔, ⨕, ⨖
                wc == 0x2a1b || wc == 0x2a1c)))) || # ⨛, ⨜

            (wc >= 0x1d6c1 && # variants of \nabla and \partial
             (wc == 0x1d6c1 || wc == 0x1d6db ||
              wc == 0x1d6fb || wc == 0x1d715 ||
              wc == 0x1d735 || wc == 0x1d74f ||
              wc == 0x1d76f || wc == 0x1d789 ||
              wc == 0x1d7a9 || wc == 0x1d7c3)) ||

            # super- and subscript +-=()
            (wc >= 0x207a && wc <= 0x207e) ||
            (wc >= 0x208a && wc <= 0x208e) ||

            # angle symbols
            (wc >= 0x2220 && wc <= 0x2222) || # ∠, ∡, ∢
            (wc >= 0x299b && wc <= 0x29af) || # ⦛, ⦜, ⦝, ⦞, ⦟, ⦠, ⦡, ⦢, ⦣, ⦤, ⦥, ⦦, ⦧, ⦨, ⦩, ⦪, ⦫, ⦬, ⦭, ⦮, ⦯

            # Other_ID_Start
            wc == 0x2118 || wc == 0x212E || # ℘, ℮
            (wc >= 0x309B && wc <= 0x309C) || # katakana-hiragana sound marks

            # bold-digits and double-struck digits
            (wc >= 0x1D7CE && wc <= 0x1D7E1)) # 𝟎 through 𝟗 (inclusive), 𝟘 through 𝟡 (inclusive)
end

# julia_extensions.c:127 jl_id_start_char: whether a code point may start an identifier: an ASCII letter or
# `_`; none other below U+00A1 or past U+10FFFF; U+1F8B2; else is_wc_cat_id_start of its category (utf8proc's,
# the port above). Julia differs: C's int is a Cint
@quarantine pin"julia/src/flisp/julia_extensions.c:127 jl_id_start_char" "whether a code point may start an identifier, as libjulia's flisp extension answers it; a wasm module has no libjulia to call" Base.Cint function jl_id_start_char(wc::UInt32)::Cint
    if (wc >= UInt32('A') && wc <= UInt32('Z')) || (wc >= UInt32('a') && wc <= UInt32('z')) || wc == UInt32('_')
        return Cint(1)
    end
    if wc < 0xA1 || wc > 0x10ffff
        return Cint(0)
    end
    # "Rightwards Arrow with Lower Hook"
    if wc == 0x1f8b2
        return Cint(1)
    end
    return Cint(is_wc_cat_id_start(wc, utf8proc_category(reinterpret(Int32, wc))))
end

# julia_extensions.c:139 jl_id_char: whether a code point may continue an identifier: an ASCII letter, digit,
# `_` or `!`; none other below U+00A1 or past U+10FFFF; one that may start one; a category Mn, Mc, Nd, Pc, Sk,
# Me or No; a prime; U+1F8B2. Julia differs: C's int is a Cint
@quarantine pin"julia/src/flisp/julia_extensions.c:139 jl_id_char" "whether a code point may continue an identifier, as libjulia's flisp extension answers it; a wasm module has no libjulia to call" Base.Cint function jl_id_char(wc::UInt32)::Cint
    if (wc >= UInt32('A') && wc <= UInt32('Z')) || (wc >= UInt32('a') && wc <= UInt32('z')) || wc == UInt32('_') ||
        (wc >= UInt32('0') && wc <= UInt32('9')) || wc == UInt32('!')
        return Cint(1)
    end
    if wc < 0xA1 || wc > 0x10ffff
        return Cint(0)
    end
    local cat = utf8proc_category(reinterpret(Int32, wc))
    is_wc_cat_id_start(wc, cat) && return Cint(1)
    if cat == Base.Unicode.UTF8PROC_CATEGORY_MN || cat == Base.Unicode.UTF8PROC_CATEGORY_MC ||
        cat == Base.Unicode.UTF8PROC_CATEGORY_ND || cat == Base.Unicode.UTF8PROC_CATEGORY_PC ||
        cat == Base.Unicode.UTF8PROC_CATEGORY_SK || cat == Base.Unicode.UTF8PROC_CATEGORY_ME ||
        cat == Base.Unicode.UTF8PROC_CATEGORY_NO ||
        # primes (single, double, triple, their reverses, and quadruple)
        (wc >= 0x2032 && wc <= 0x2037) || (wc == 0x2057) ||
        # "Rightwards Arrow with Lower Hook"
        wc == 0x1f8b2
        return Cint(1)
    end
    return Cint(0)
end

# The two sets of characters as a module holds them: utf8proc's tables, which answer everything about a character, are some 100 KB,
# and to print a name asks only this of one. Each set is the lengths of the runs in it and out of it, one byte each, in turn; a run
# past a byte starts a stretch, whose place in the bytes and whose sum so far are its header, so a search reads one stretch.
# precedent(rust: library/core/src/unicode/unicode_data.rs skip_search, its tables made by src/tools/unicode-table-generator's
# skiplist.rs emit_skiplist, 11 bits of a header the place and 21 the sum). Julia's differs: the headers lie in a String, four
# bytes each, lowest first, as the lengths lie in one.
@quarantine pin"julia/src/flisp/julia_extensions.c:139 jl_id_char" "a set of characters as run lengths, which answers for a character without utf8proc's tables" Core.String struct CharacterRuns
    headers::String
    lengths::String
end

# the runs of the characters `in_set` holds of
@quarantine pin"julia/src/flisp/julia_extensions.c:139 jl_id_char" "the run lengths of a set of characters, made as WasmTarget is compiled from the port that answers for each" Base.push! function character_runs(in_set::F)::CharacterRuns where {F}
    local points = UInt32[]
    local inside = false
    for c in UInt32(0):UInt32(0x10ffff)
        in_set(c) == inside || (push!(points, c); inside = !inside)
    end
    inside && push!(points, UInt32(0x110000))
    # the last run ends past every character, by more than a byte holds, so that the last stretch has a header
    local headers, lengths = UInt8[], UInt8[]
    local sum, start = UInt32(0), 0
    for d in diff(UInt32[0; points; 0x110100])
        sum += d
        d <= 0xff && (push!(lengths, d % UInt8); continue)
        start < 1 << 11 || throw(ArgumentError("a set of characters of too many runs for a header"))
        append!(headers, reinterpret(UInt8, UInt32[htol(UInt32(start) << 21 | sum)]))
        push!(lengths, 0x00)
        start = length(lengths)
    end
    return CharacterRuns(String(headers), String(lengths))
end

@quarantine pin"julia/src/flisp/julia_extensions.c:139 jl_id_char" "whether a set of characters holds one, found in its run lengths" Base.codeunit function in_runs(wc::UInt32, set::CharacterRuns)::Bool
    wc > 0x10ffff && return false
    local header(k::Int) = UInt32(codeunit(set.headers, 4k + 1)) | UInt32(codeunit(set.headers, 4k + 2)) << 8 |
        UInt32(codeunit(set.headers, 4k + 3)) << 16 | UInt32(codeunit(set.headers, 4k + 4)) << 24
    # the first stretch that ends past the character, for most text the first of all
    local low, high = 0, wc < header(0) & 0x1fffff ? 0 : ncodeunits(set.headers) >> 2
    while low < high
        local mid = (low + high) >> 1
        header(mid) & 0x1fffff <= wc ? (low = mid + 1) : (high = mid)
    end
    local at = (header(low) >> 21) % Int
    local stop = 4 * (low + 1) < ncodeunits(set.headers) ? (header(low + 1) >> 21) % Int : ncodeunits(set.lengths)
    local left = wc - (low == 0 ? UInt32(0) : header(low - 1) & 0x1fffff)
    local sum = UInt32(0)
    while at < stop - 1
        sum += codeunit(set.lengths, at + 1)
        sum > left && break
        at += 1
    end
    return isodd(at)
end

@quarantine pin"julia/src/flisp/julia_extensions.c:127 jl_id_start_char" "the characters that may start an identifier" Core.UInt32 const ID_START_RUNS = character_runs((wc::UInt32) -> jl_id_start_char(wc) != 0)
@quarantine pin"julia/src/flisp/julia_extensions.c:139 jl_id_char" "the characters that may continue an identifier" Core.UInt32 const ID_RUNS = character_runs((wc::UInt32) -> jl_id_char(wc) != 0)

# Base's own bodies (julia/base/show.jl:1542, :1543), each ccall the set its C answers from: ccall converts the character
# to the UInt32 C takes by Base.cconvert (its code point; a malformed Char throws Base's error there, as natively)
@quarantine pin"julia/base/show.jl:1542 is_id_start_char" "Base's is_id_start_char is a jl_id_start_char foreigncall into libjulia's flisp extensions; a wasm module has no libjulia, so the set jl_id_start_char answers from" Base.is_id_start_char @consistent_overlay METHOD_TABLE Base.is_id_start_char(c::AbstractChar)::Bool =
    in_runs(Base.cconvert(UInt32, c), ID_START_RUNS)

@quarantine pin"julia/base/show.jl:1543 is_id_char" "Base's is_id_char is a jl_id_char foreigncall into libjulia's flisp extensions; a wasm module has no libjulia, so the set jl_id_char answers from" Base.is_id_char @consistent_overlay METHOD_TABLE Base.is_id_char(c::AbstractChar)::Bool =
    in_runs(Base.cconvert(UInt32, c), ID_RUNS)

# Base's predicates of a character's category, each a set of its own; Base answers false for a malformed character, whose category is
# none (julia/base/strings/unicode.jl:362 category_code)
@quarantine pin"julia/base/strings/unicode.jl:604 isprint" "the characters that print, by utf8proc's category" Core.UInt32 const PRINT_RUNS =
    character_runs((wc::UInt32) -> Base.Unicode.UTF8PROC_CATEGORY_LU <= utf8proc_category(reinterpret(Int32, wc)) <= Base.Unicode.UTF8PROC_CATEGORY_ZS)
@quarantine pin"julia/base/strings/unicode.jl:604 isprint" "Base's isprint reads the category libjulia's utf8proc holds; a module holds the set itself" Base.Unicode.isprint @consistent_overlay METHOD_TABLE Base.Unicode.isprint(c::AbstractChar)::Bool =
    !Base.ismalformed(c) && in_runs(UInt32(c), PRINT_RUNS)
@quarantine pin"julia/base/strings/unicode.jl:488 isletter" "the characters that are letters, by utf8proc's category" Core.UInt32 const LETTER_RUNS =
    character_runs((wc::UInt32) -> Base.Unicode.UTF8PROC_CATEGORY_LU <= utf8proc_category(reinterpret(Int32, wc)) <= Base.Unicode.UTF8PROC_CATEGORY_LO)
@quarantine pin"julia/base/strings/unicode.jl:488 isletter" "Base's isletter reads the category libjulia's utf8proc holds; a module holds the set itself" Base.Unicode.isletter @consistent_overlay METHOD_TABLE Base.Unicode.isletter(c::AbstractChar)::Bool =
    !Base.ismalformed(c) && in_runs(UInt32(c), LETTER_RUNS)
@quarantine pin"julia/base/strings/unicode.jl:515 isnumeric" "the characters that are numeric, by utf8proc's category" Core.UInt32 const NUMERIC_RUNS =
    character_runs((wc::UInt32) -> Base.Unicode.UTF8PROC_CATEGORY_ND <= utf8proc_category(reinterpret(Int32, wc)) <= Base.Unicode.UTF8PROC_CATEGORY_NO)
@quarantine pin"julia/base/strings/unicode.jl:515 isnumeric" "Base's isnumeric reads the category libjulia's utf8proc holds; a module holds the set itself" Base.Unicode.isnumeric @consistent_overlay METHOD_TABLE Base.Unicode.isnumeric(c::AbstractChar)::Bool =
    !Base.ismalformed(c) && in_runs(UInt32(c), NUMERIC_RUNS)
@quarantine pin"julia/base/strings/unicode.jl:560 ispunct" "the characters that are punctuation, by utf8proc's category" Core.UInt32 const PUNCT_RUNS =
    character_runs((wc::UInt32) -> Base.Unicode.UTF8PROC_CATEGORY_PC <= utf8proc_category(reinterpret(Int32, wc)) <= Base.Unicode.UTF8PROC_CATEGORY_PO)
@quarantine pin"julia/base/strings/unicode.jl:560 ispunct" "Base's ispunct reads the category libjulia's utf8proc holds; a module holds the set itself" Base.Unicode.ispunct @consistent_overlay METHOD_TABLE Base.Unicode.ispunct(c::AbstractChar)::Bool =
    !Base.ismalformed(c) && in_runs(UInt32(c), PUNCT_RUNS)
@quarantine pin"julia/base/strings/unicode.jl:586 isspace" "the characters of category Zs" Core.UInt32 const SPACE_RUNS =
    character_runs((wc::UInt32) -> utf8proc_category(reinterpret(Int32, wc)) == Base.Unicode.UTF8PROC_CATEGORY_ZS)
@quarantine pin"julia/base/strings/unicode.jl:586 isspace" "Base's isspace reads the category libjulia's utf8proc holds; a module holds the set itself" Base.Unicode.isspace @consistent_overlay METHOD_TABLE Base.Unicode.isspace(c::AbstractChar)::Bool =
    c == ' ' || '\t' <= c <= '\r' || c == '\u85' || '\ua0' <= c && !Base.ismalformed(c) && in_runs(UInt32(c), SPACE_RUNS)

# the characters two columns wide and those of none, every other one (utf8proc.c:431 utf8proc_charwidth)
@quarantine pin"julia/base/strings/unicode.jl:267 textwidth" "the characters two columns wide, by utf8proc's width of each" Core.UInt32 const WIDE_RUNS =
    character_runs((wc::UInt32) -> utf8proc_charwidth(reinterpret(Int32, wc)) == 2)
@quarantine pin"julia/base/strings/unicode.jl:267 textwidth" "the characters of no width, by utf8proc's width of each" Core.UInt32 const ZERO_WIDTH_RUNS =
    character_runs((wc::UInt32) -> utf8proc_charwidth(reinterpret(Int32, wc)) == 0)

@quarantine pin"julia/src/flisp/julia_extensions.c:163 jl_op_suffix_char" "the characters that may follow an operator as part of it" Core.UInt32 const OP_SUFFIX_RUNS = character_runs((wc::UInt32) -> jl_op_suffix_char(wc))

# utf8proc_decompose_custom calls a function of Julia's for each code point before it decomposes it (utf8proc.c:582
# utf8proc_decompose_custom). A module gives the library no function to call, so the text is mapped first and decomposed after,
# the same two steps; a text that is no UTF-8 is refused before any is mapped
@quarantine pin"julia/base/strings/unicode.jl:151 utf8proc_custom_func" "the text whose code points are what a function gives for each of another's" Base.Unicode.utf8proc_custom_func function _utf8proc_mapped(text::String, f::F)::String where {F}
    return isvalid(text) ? map(c -> Char(Base.Unicode.utf8proc_custom_func(UInt32(c), f)), text) : text
end
@quarantine pin"julia/base/strings/unicode.jl:160 utf8proc_decompose" "Base hands utf8proc a C function pointer that calls the program's own on each code point; a wasm module's library takes none, so the text is mapped and then decomposed" Base.Unicode.utf8proc_decompose @consistent_overlay METHOD_TABLE function Base.Unicode.utf8proc_decompose(str, options, buffer, nwords, chartransform::F)::Int where {F}
    local text = chartransform === identity ? str : _utf8proc_mapped(String(str), chartransform)
    local ret = ccall(:utf8proc_decompose, Int, (Ptr{UInt8}, Int, Ptr{UInt8}, Int, Cint), text, sizeof(text), buffer, nwords, options)
    ret < 0 && Base.Unicode.utf8proc_error(ret)
    return ret
end

# what `show` asks of an operator's name beside _isoperator: Base's own bodies, each ccall the port of the C function it calls. The
# parser's tables answer, and a name's suffix is stripped where operator-precedence strips it (julia-parser.scm:66
# maybe-strip-op-suffix); the last table to name an operator gives its precedence, as put! writes over what was there
@static if VERSION < v"1.13-"
@quarantine pin"julia/base/show.jl:1575 is_op_suffix_char" "Base's is_op_suffix_char is a jl_op_suffix_char foreigncall into libjulia's flisp extensions; a module holds the set itself" Base.is_op_suffix_char @consistent_overlay METHOD_TABLE Base.is_op_suffix_char(c::AbstractChar)::Bool =
    in_runs(Base.cconvert(UInt32, c), OP_SUFFIX_RUNS)
else
# (Julia 1.13 has it in Base.Meta)
@quarantine pin"julia/base/show.jl:1575 is_op_suffix_char" "Base's is_op_suffix_char is a jl_op_suffix_char foreigncall into libjulia's flisp extensions; a module holds the set itself" Base.Meta.is_op_suffix_char @consistent_overlay METHOD_TABLE Base.Meta.is_op_suffix_char(c::AbstractChar)::Bool =
    in_runs(Base.cconvert(UInt32, c), OP_SUFFIX_RUNS)
end
@quarantine pin"julia/src/julia-parser.scm:107 unary-and-binary-ops" "the femtolisp parser's operators of one value and of two, copied from its define; a wasm module has no libjulia whose parser holds it" Base.vcat const UNARY_AND_BINARY_OPS::Vector{String} =
    vcat(String["\$", "&", "~"], add_dots(String["+", "-", "⋆", "±", "∓"]))
@quarantine pin"julia/base/show.jl:1603 isunaryoperator" "Base's isunaryoperator is a jl_is_unary_operator foreigncall into libjulia's flisp parser; a module holds the parser's list" Base.isunaryoperator @consistent_overlay METHOD_TABLE Base.isunaryoperator(s::Symbol)::Bool =
    wasm_symbol_name(s) in UNARY_OPS
@quarantine pin"julia/base/show.jl:1604 is_unary_and_binary_operator" "Base's is_unary_and_binary_operator is a jl_is_unary_and_binary_operator foreigncall into libjulia's flisp parser; a module holds the parser's list" Base.is_unary_and_binary_operator @consistent_overlay METHOD_TABLE Base.is_unary_and_binary_operator(s::Symbol)::Bool =
    wasm_symbol_name(s) in UNARY_AND_BINARY_OPS
@quarantine pin"julia/src/ast.c:1028 jl_operator_precedence" "an operator's precedence, as libjulia asks the flisp parser's operator-precedence; a wasm module has no libjulia and no flisp to call" Base.in function jl_operator_precedence(sym::String)::Cint
    local op_ = fl_julia_strip_op_suffix(sym)
    local op = op_ === sym || op_ in FL_NO_SUFFIX ? sym : op_
    for k in length(PREC_NAMES):-1:1
        op in PREC_NAMES[k] && return Cint(k)
    end
    return Cint(0)
end
@quarantine pin"julia/base/show.jl:1655 operator_precedence" "Base's operator_precedence is a jl_operator_precedence foreigncall into libjulia's flisp parser; a wasm module has no libjulia, so the port over the Symbol's name" Base.operator_precedence @consistent_overlay METHOD_TABLE Base.operator_precedence(s::Symbol)::Int =
    Int(jl_operator_precedence(wasm_symbol_name(s)))
