# A cell assigned once, read only after: dart's `late final` field, which the ported wasm_builder
# and dart2wasm declare where an object's parts are built after it (a module and the functions that
# point back to it, the translator and the collaborators it builds with itself).

# A late field's anchor: dart's declaration of the field, written where the cell is made and resolved
# when the package loads, as each @parity anchor is (L213, check_late_anchors). A cell takes only a
# LateAnchor, and only the string macro below makes one, at its expansion while the package loads, so no
# cell's anchor goes unread: a bare string is no anchor a cell takes.

"""
    LateAnchor

A late field's anchor, `"<file>.dart:<line> <Class.field>"`, made by `late"…"` (`@late_str`) where it
expands: its one constructor takes the module and line the anchor is written at and records the three in
`LATE_ANCHORS` for the load's check, so no anchor is made unrecorded.

precedent(julia: base/regex.jl:23 Regex), the value `r"…"` makes from its literal where the macro
expands, its pattern compiled there so a bad one is refused before any code runs. Julia's differs: the
anchor's resolution needs every file loaded and the pinned checkout, so the load resolves it
(check_late_anchors), where Regex compiles at the literal.
"""
@quarantine pin"precedent(julia: base/regex.jl:23 Regex)" "a late field's anchor, a value the string macro makes where it expands, as Julia's r\"\" makes a Regex from its literal there; Julia differs: the anchor is resolved at the pin when the package loads, where Regex compiles at the literal" Base.push! struct LateAnchor
    anchor::String
    function LateAnchor(anchor::String, mod::Module, source::LineNumberNode)
        push!(LATE_ANCHORS, (anchor, mod, something(source.file, :none), source.line))
        return new(anchor)
    end
end

"""
    LATE_ANCHORS

Every `late"…"` WasmTarget's files write: `(anchor, module, file, line)`, pushed where the macro expands,
while the package loads, and read by `check_late_anchors` when it has loaded.
"""
@quarantine pin"precedent(julia: base/loading.jl:2315 _require_dependencies)" "the late anchors written while the package loads, a list the macro fills and the load's check reads, as Julia's loader fills _require_dependencies with each (module, path, ...) the files being precompiled include (precedent(julia: base/loading.jl:2315 _require_dependencies)) and reads it once the package is loaded; Julia differs: the entries are anchors, read against the pinned checkout" Core.Tuple const LATE_ANCHORS = Tuple{String,Module,Symbol,Int}[]

"""
    late"<file>.dart:<line> <Class.field>"

The anchor of a late field (`LateAnchor`), recorded in `LATE_ANCHORS` where it is written; an anchor of
any form but a dart file's is refused there, located. The load resolves each at the pin
(check_late_anchors).
"""
@quarantine pin"precedent(julia: base/regex.jl:123 r_str)" "a late field's anchor is written as a string macro, which makes its value where it expands, as Julia's r_str makes a Regex there (precedent(julia: base/regex.jl:123 r_str)); Julia differs: the value records the anchor with its module and line, for the load to resolve at the pin" Core.throw macro late_str(anchor)
    local a = parse_anchor(anchor)
    (a !== nothing && a.pin === :dart) ||
        throw(ConstructionViolation("late\"…\"", "$(_at(__source__)): $(repr(anchor)) reads as no dart anchor \"<file>.dart:<line> <Class.field>\""))
    return LateAnchor(anchor, __module__, __source__)
end

"""
    check_late_anchors(mod, sdk) -> Int

The late fields' check: the anchor of every `late"…"` of `mod` or a submodule names a line that declares
its field in `sdk`, the checkout of dart-lang/sdk at `PIN` (`_anchor_fault`, the @parity anchors' one
reading); throws a `ConstructionViolation` listing each that does not, with its file and line.
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "every late field's anchor resolves at the pin, as dart's analyzer resolves each reference to its declaration (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve); Julia differs: the anchor names a declaration of a pinned checkout, not of the same program, and one that does not resolve refuses the load" Base.empty! function check_late_anchors(mod::Module, sdk::String)::Int
    local out = String[]
    for (anchor, m, file, line) in unique(LATE_ANCHORS)
        _within(m, mod) || continue
        local f = _anchor_fault(sdk, anchor)
        f === nothing || push!(out, "$(basename(string(file))):$line late\"$anchor\": $f")
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_late_anchors", join(out, "; ")))
    return 0
end

"""
    Late{T}(anchor)
    Late{T}(anchor, init)

A cell for a value of type `T`: dart's `late final` field, `anchor` the field's own
`late"<file>.dart:<line> <Class.field>"` (a `LateAnchor`, which only `@late_str` writes, so the load
resolves every cell's anchor at the pin). `c[] = v` assigns it once; `c[]` reads it.

`Late{T}(anchor)` is dart's `late final T x;`: a read before the assignment rejects as
`Unported(anchor)`, since the code that assigns the field is the code not yet ported, and a second
assignment rejects as `Internal`, dart's LateInitializationError.

`Late{T}(anchor, init)` is dart's `late final T x = init;`: `init` runs on the first read, never
before (dart evaluates a late field's initializer lazily), its value the field's; an assignment
rejects as `Internal`, since dart refuses to assign a late final field that has an initializer, and
a read from inside `init` (the initializer reaching its own field) rejects as `Internal`, dart's
cyclic-initialization error.

precedent(rust: std::cell::OnceCell, set once and read through `get`, and LazyCell, its value
computed on the first read). Julia's differs: its structs have no late fields, so the field holds
this cell and the cell checks its one assignment, runs its initializer on first read and names
the field's dart anchor when it is read unassigned.

formal(dev/formal/LateCell.tla) Stable, InitAtMostOnce, RejectsOnlyMisuse: a value kept once assigned, an init run to completion once, a cycle or misuse rejected
"""
@quarantine pin"precedent(dart: sdk/lib/_internal/js_runtime/lib/late_helper.dart:99 _InitializedCell)" "dart's `late final` field, which Julia's structs lack: a cell set once or initialized on first read, its value untyped, its initializer and the name a refusal names beside it, as dart2js lowers a late variable to a cell holding its name, its value and its initializer (precedent(dart: sdk/lib/_internal/js_runtime/lib/late_helper.dart:99 _InitializedCell), and _Cell at :48 for one without an initializer); Julia differs: one cell serves both forms, a state byte where dart's sentinel is the cell itself, and the name is the field's pinned anchor" Core.Function mutable struct Late{T}
    value::Any                       # T once assigned; held untyped so one compiled body serves every T
    state::UInt8                     # 0 unassigned, 1 its initializer running, 2 assigned
    anchor::String
    init::Union{Function,Nothing}
    Late{T}(anchor::LateAnchor) where {T} = new{T}(nothing, 0x00, anchor.anchor, nothing)
    Late{T}(anchor::LateAnchor, init::Function) where {T} = new{T}(nothing, 0x00, anchor.anchor, init)
end

# the read and the assignment are each one compiled body over every Late, `T` passed as a value
# (@nospecialize), the typed accessors below a typeassert and a convert per T: a cell is read in
# every collaborator, so a body per T multiplies its compile across the port's field types. The read
# is also inferred once (@nospecializeinfer, precedent(julia: Compiler/src/abstractinterpretation.jl:3904, v1.12.7, widenreturn): inferred per T,
# its convert of the initializer's untyped value compiled convert(::Type{Vector{T}}, ::AbstractArray)
# for every Vector field, a body a package's new `>` method invalidates, and every reader of the field
# with it (DartCorpus's loading re-compiled 484 MethodInstances through Late{Vector{IR.Local}} alone)
@quarantine pin"julia/base/refvalue.jl:59 getindex" "the late field's read is Julia's dereference syntax c[], as RefValue's getindex answers its value; Julia differs: the cell is a late field, so the read runs _late_get, which runs an initializer or rejects a read before assignment where a RefValue has a value" Base.getindex (Base.getindex(c::Late{T})::T) where {T} = _late_get(c, T)::T

@quarantine pin"pkg/front_end/lib/src/kernel/late_lowering.dart:22 createGetterWithInitializer" "the late field's read, one body for every T: a set cell answers its value, an initializer runs on the first read and a read before assignment rejects, as dart lowers a late field's getter (pkg/front_end/lib/src/kernel/late_lowering.dart:22 createGetterWithInitializer, :271 createGetterBodyWithoutInitializer); Julia has no late fields, so the lowering is one generic cell" Base.convert @nospecializeinfer function _late_get(@nospecialize(c::Late), @nospecialize(T::Type))::Any
    c.state == 0x02 && return c.value
    c.state == 0x01 && reject!(Internal("$(c.anchor): the late field's initializer read the field itself"), "Late")
    c.init === nothing && reject!(Unported(c.anchor), "the late field $(c.anchor), read before its assignment")
    c.state = 0x01
    local v = try
        convert(T, (c.init::Function)())
    catch
        c.state = 0x00   # dart leaves a field whose initializer threw uninitialized
        rethrow()
    end
    c.value = v
    c.state = 0x02
    return v
end

# whether the late field holds its value, read without reading it (a read before assignment rejects):
# dart's test of a late cell against its sentinel
@quarantine pin"sdk/lib/_internal/js_runtime/lib/internal_patch.dart:85 isSentinel" "whether a late field is assigned, asked without the read that rejects an unassigned one, as dart's runtime asks whether a late cell still holds its sentinel (sdk/lib/_internal/js_runtime/lib/internal_patch.dart:85 isSentinel)" Core.getfield late_assigned(@nospecialize(c::Late))::Bool = getfield(c, :state) === 0x02

@quarantine pin"julia/base/refvalue.jl:60 setindex!" "the late field's one assignment is Julia's c[] = v, as RefValue's setindex! assigns its value; Julia differs: the value is converted to the field's type and assigned once by _late_set!, which rejects a second assignment where a RefValue is reassigned freely" Base.setindex! function Base.setindex!(c::Late{T}, v)::Nothing where {T}
    _late_set!(c, convert(T, v))
    return nothing
end

@quarantine pin"pkg/front_end/lib/src/kernel/late_lowering.dart:407 createSetterBodyFinal" "the late final field's one assignment, rejecting a second, as dart lowers a final late field's setter to throw when it is already initialized; Julia differs: Julia has no late fields, so one generic cell for every T holds the state, and the second assignment is a located rejection where dart throws LateInitializationError" Core.setfield! function _late_set!(@nospecialize(c::Late), @nospecialize(v))::Nothing
    c.init === nothing || reject!(Internal("$(c.anchor): a late final field with an initializer is assigned"), "Late")
    c.state == 0x02 && reject!(Internal("$(c.anchor): the late final field is assigned twice"), "Late")
    setfield!(c, :value, v)
    c.state = 0x02
    return nothing
end
