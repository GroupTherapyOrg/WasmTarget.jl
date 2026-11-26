# A @quarantine reason's Julia or LLVM citation whose path holds a hyphen in a component (Julia's own sources do:
# julia/src/gc-stock.c, julia/src/llvm-late-gc-lowering.cpp) is read by the reason reader (src/julia/parity.jl
# REASON_ANCHOR_RX, _reason_unpinned) as ANCHOR_RX reads a whole anchor, `[\w/-]+`: one that resolves at the Julia pin
# pins, and one off by a line beside a first that resolves is refused, located (A68S1's rule for every other form).
# Read against a planted julia checkout; the regex the reader had before, `[\w/]+`, found only the first citation.
module ReasonAnchorHyphenTest
using Test, WasmTarget

@testset "a hyphenated Julia citation in a reason resolves or is refused, located" begin
    local jq = mktempdir()
    mkpath(joinpath(jq, "src"))
    # julia/src/genericmemory.c:6 declares jl_alloc_genericmemory; julia/src/gc-stock.c:2 declares jl_gc_managed_malloc
    write(joinpath(jq, "src", "genericmemory.c"),
          "typedef struct _jl_value_t jl_value_t;\n#define jl_typeof(v) (_jl_typeof((jl_value_t*)(v)))\ntypedef struct {\n" *
          "    size_t length;\n} jl_genericmemory_t;\nJL_DLLEXPORT jl_genericmemory_t *jl_alloc_genericmemory(jl_value_t *mtype, size_t nel)\n" *
          "{\n    return NULL;\n}\n")
    write(joinpath(jq, "src", "gc-stock.c"), "#include \"gc-common.h\"\nJL_DLLEXPORT void *jl_gc_managed_malloc(size_t sz)\n{\n    return NULL;\n}\n")
    local cpin(p) = p === :julia ? jq : nothing
    local unp(r) = WasmTarget._reason_unpinned(r, nothing, cpin)
    local good = "julia/src/genericmemory.c:6 jl_alloc_genericmemory, as julia/src/gc-stock.c:2 jl_gc_managed_malloc"
    local moved = "julia/src/genericmemory.c:6 jl_alloc_genericmemory, as julia/src/gc-stock.c:3 jl_gc_managed_malloc"
    # the hyphenated anchor that resolves pins; the one off by a line is refused, naming itself
    @test unp(good) === nothing
    local why = unp(moved)
    @test why !== nothing && occursin("julia/src/gc-stock.c:3 jl_gc_managed_malloc does not resolve", why)
    # the reader finds both citations; the regex it had before (a path of `[\w/]+`) finds only the first, so the
    # moved one rode unchecked beside it
    local found(rx, s) = [String(m.captures[1]) for m in eachmatch(rx, s)]
    @test found(WasmTarget.REASON_ANCHOR_RX, moved) == ["julia/src/genericmemory.c:6 jl_alloc_genericmemory", "julia/src/gc-stock.c:3 jl_gc_managed_malloc"]
    local old_rx = Regex(replace(WasmTarget.REASON_ANCHOR_RX.pattern, "|(?:llvm|julia|compiler-rt|utf8proc)/[\\w/-]+\\." => "|(?:llvm|julia|compiler-rt|utf8proc)/[\\w/]+\\."))
    @test old_rx.pattern != WasmTarget.REASON_ANCHOR_RX.pattern
    @test found(old_rx, moved) == ["julia/src/genericmemory.c:6 jl_alloc_genericmemory"]
    # an LLVM-style hyphenated file, a path ANCHOR_RX reads, is found whole by the reader
    @test found(WasmTarget.REASON_ANCHOR_RX, "as julia/src/llvm-late-gc-lowering.cpp:108 FindBaseValue") == ["julia/src/llvm-late-gc-lowering.cpp:108 FindBaseValue"]
    rm(jq; recursive = true)
end

end # module
