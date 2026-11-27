# dart's tests/language/symbol/, its behavior ported with native Julia as the answer (test/dart_tests.toml): a Symbol
# made at run time from its name is the literal of that name (dart's `identical(const Symbol("a"), #a)`), a switch over
# Symbols, and a Symbol-keyed map. dart's `#a.toString()` throwing NoSuchMethodError is dart's member lookup on a symbol
# literal and is not ported.

# the names each made at run time from its characters, compared by identity with the literal: a bit per name
function _dsym_identical(x::Int64)::Int64
    local a = Char(x)
    local r = 0
    r |= Int64(Symbol(string(a)) === :a)
    r |= Int64(Symbol(string(a, 'b')) === :ab) << 1
    r |= Int64(Symbol(string(a, '.', 'b')) === Symbol("a.b")) << 2
    r |= Int64(Symbol(string('=', '=')) === :(==)) << 3
    r |= Int64(Symbol(string(a, ".toString")) === Symbol("a.toString")) << 4
    return r
end

# testSwitch: a switch over Symbols, its default 0
function _dsym_switch(s::Symbol)::Int64
    if s === :abc
        return 1
    elseif s === :def
        return 2
    else
        return 0
    end
end
_dsym_switch_of(x::Int64)::Int64 = _dsym_switch(Symbol(string(Char(x), "bc"))) * 10 + _dsym_switch(Symbol(string('d', 'e', Char(x + 5))))

# a Symbol-keyed map: its value at a key made at run time
_dsym_map(x::Int64)::Int64 = Dict{Symbol,Int64}(:A => 0, :B => 1)[Symbol(string(Char(x)))]

_g("dart_symbol", Any[
    ("literal_identical", (x::Int64) -> _dsym_identical(x), Int64(97)),
    ("literal_switch", (x::Int64) -> _dsym_switch_of(x), Int64(97)),
    ("literal_map", (x::Int64) -> _dsym_map(x), Int64(66)),
])
