# LLVM's PHIElimination, ported (src/llvm/phi_elimination.jl; dev/LEDGER.md D42), over hand-written
# statement lists whose CFG holds the edge under test: each predecessor's COPY into the PHI's
# register, an edge from a block no path reaches dropped, and an edge from any other block that is no
# predecessor a located Internal, never a copy skipped in silence.
using Test
using WasmTarget

const W = WasmTarget
const L = WasmTarget.LLVM

# the COPY instructions of each block, as (block, phi statement, edge index)
copies(mf) = [(b, (mi.operands[1]::W.MOImm).imm, (mi.operands[2]::W.MOImm).imm)
              for b in mf.layout for mi in mf.blocks[b].instrs if mi.opcode == W.COPY]

@testset "PHIElimination.cpp: a COPY in each predecessor, never an edge skipped in silence" begin
    # %1 branches to %3 or falls to %2, which jumps to %3: the phi at %3 takes 10 from %1, 20 from %2
    local diamond = Any[Core.GotoIfNot(Core.Argument(2), 3), Core.GotoNode(3),
                        Core.PhiNode(Int32[1, 2], Any[10, 20]), Core.ReturnNode(Core.SSAValue(3))]
    local stmts, cfg, h = W.nir_code(diamond, zeros(UInt32, length(diamond)), W.NirBindings(Base.get_world_counter()), "diamond")
    local mf = W.machine_function(stmts, cfg, h, "diamond")
    @test L.eliminate_phi_nodes(mf, cfg)
    # Julia's block k is machine block k + 1: the copy of edge 1 in block 2, of edge 2 in block 3
    @test sort(copies(mf)) == [(2, 3, 1), (3, 3, 2)]
    # an edge from a block no path reaches (%2, behind %1's jump) is dropped, as
    # UnreachableMachineBlockElim removes it
    local dead = Any[Core.GotoNode(3), Core.ReturnNode(1),
                     Core.PhiNode(Int32[1, 2], Any[10, 20]), Core.ReturnNode(Core.SSAValue(3))]
    local dstmts, dcfg, dh = W.nir_code(dead, zeros(UInt32, length(dead)), W.NirBindings(Base.get_world_counter()), "dead")
    local mfd = W.machine_function(dstmts, dcfg, dh, "dead")
    L.eliminate_phi_nodes(mfd, dcfg)
    @test copies(mfd) == [(2, 3, 1)]
    # an edge from a reachable block that is no predecessor (%2 returns) is WasmTarget's own defect
    local stray = Any[Core.GotoIfNot(Core.Argument(2), 3), Core.ReturnNode(1),
                      Core.PhiNode(Int32[1, 2], Any[10, 20]), Core.ReturnNode(Core.SSAValue(3))]
    local sstmts, scfg, sh = W.nir_code(stray, zeros(UInt32, length(stray)), W.NirBindings(Base.get_world_counter()), "stray")
    local mfs = W.machine_function(sstmts, scfg, sh, "stray")
    local e = try; L.eliminate_phi_nodes(mfs, scfg); nothing; catch x; x; end
    @test e isa W.RejectionError && e.rejection isa W.Internal && occursin("no predecessor of block", e.rejection.site) &&
          occursin("PHIEliminationImpl::LowerPHINode", e.at)
end

# a PhiNode after another statement of its block: Julia's verifier admits it after the statements of the
# block's phi block (Compiler/src/ssair/verify.jl:286 passes `nothing` over, :336 ends the phi block at the
# first statement is_valid_phiblock_stmt refuses, Compiler/src/ssair/ir.jl:153), its codegen placing the
# PHI at the block's start (julia/src/codegen.cpp:5820); after any other statement it refuses it (:289).
# Julia's own pipeline gives no such IR, so the cases are the lowering's, over hand-built statements
@testset "PHIElimination.cpp: a PhiNode after a statement of its phi block is lowered, after any other rejected" begin
    # %1 branches to %3 or falls to %2, which jumps to %3: block 3 holds `before`, then the phi of 10 from
    # %1 and 20 from %2
    local hand(before) = Any[Core.GotoIfNot(Core.Argument(2), 3), Core.GotoNode(3), before,
                             Core.PhiNode(Int32[1, 2], Any[10, 20]), Core.ReturnNode(Core.SSAValue(4))]
    local lowered(code, name) = begin
        local stmts, cfg, h = W.nir_code(code, zeros(UInt32, length(code)), W.NirBindings(Base.get_world_counter()), name)
        local mf = W.machine_function(stmts, cfg, h, name)
        local e = try; L.eliminate_phi_nodes(mf, cfg); nothing; catch x; x isa W.RejectionError ? x : rethrow(); end
        (mf, e)
    end
    # after `nothing` and after a PiNode, each admitted: the phi's COPY in each predecessor, carrying that
    # edge's value (dev/formal/PhiElimination.tla EdgeRule: every COPY in a predecessor of the phi's block)
    for before in (nothing, Core.PiNode(Core.Argument(2), Bool))
        local mf, e = lowered(hand(before), "admitted")
        @test e === nothing && sort(copies(mf)) == [(2, 4, 1), (3, 4, 2)]
        @test sort([(b, ((mf.stmts[p]::W.NirPhi).values[i]::W.NirConst).c.val) for (b, p, i) in copies(mf)]) == [(2, 10), (3, 20)]
        @test all(b in mf.blocks[4].preds for (b, _, _) in copies(mf))
    end
    # after a call, which ends the phi block: located, naming the block, the phi and the statement before it
    local _, e = lowered(hand(Expr(:call, GlobalRef(Core, :tuple), 1)), "refused")
    @test e isa W.RejectionError && e.rejection isa W.Internal &&
          occursin("statement 4, a PhiNode of Julia's block 3, follows statement 3, a call", e.rejection.site) &&
          occursin("verify.jl:289", e.rejection.site) && occursin("PHIEliminationImpl::EliminatePHINodes", e.at)
end
