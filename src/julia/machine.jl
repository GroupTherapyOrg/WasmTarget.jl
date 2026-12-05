# LLVM's machine code over Julia's CFG (dev/LEDGER.md D42). The stackifier is LLVM's WebAssembly
# backend's (src/llvm/), whose passes read and rewrite a MachineFunction; Julia's CFG stands where
# LLVM reads one (D3: Julia's compiler computes the blocks and the dominator tree, never WasmTarget).
# Each LLVM type the ports name and its Julia counterpart, recorded once, here:
#
#   MachineFunction        MachineFunction: Core.Compiler's CFG of the body, codegen's top block
#                          before Julia's first, its blocks in the layout the passes reorder
#   MachineBasicBlock *    a block's number in that CFG, Core.Compiler's BBNumber (an Int); its state
#                          a MachineBasicBlock: layout number, Julia's predecessors and successors,
#                          the instructions the passes place
#   MachineInstr           MachineInstr: an Opcode, its operands and its block
#   MachineOperand         MachineOperand: a block (MOBlock) or an immediate (MOImm)
#   MachineDominatorTree   Core.Compiler.DomTree, Julia's construct_domtree over that CFG
#   MachineLoopInfo        LoopInfoBase, ported from GenericLoopInfo.h (src/llvm/generic_loop_info.jl)
#   MachineLoop            LoopBase, likewise
#   SDValue                in the type legalizer's expansions (src/llvm/legalize_integer_types.jl), a
#                          constant half an Int64, any other value the local of the function being
#                          written that holds it (sd_get)
#
# precedent(llvm: a MachineFunction, the list of blocks its backend passes reorder and rewrite in
# place; cranelift: a function's Layout, its block order held apart from its data-flow graph).
# Julia's differs: compute_basic_blocks numbers the blocks once and nothing reorders them, so the
# layout and the instructions the passes place are held beside Julia's CFG, which stays as Julia
# made it.

"""
    Opcode

The WebAssembly instructions the stackifier reads and writes (WebAssemblyInstrControl.td: BLOCK,
LOOP, END_BLOCK, END_LOOP, BR, BR_IF, BR_UNLESS, BR_TABLE; WebAssemblyInstrInfo.td: CONST_I32, which
FixIrreducibleControlFlow writes a label register with; TargetOpcode's COPY, which PHIElimination
writes a PHI's incoming value with; WebAssemblyInstrControl.td's TRY_TABLE and END_TRY_TABLE, which
CFGStackify places for an EH pad, and UNREACHABLE, which it adds after an END_TRY_TABLE; CATCH, the
pseudo-instruction an EH pad begins with, which receives the caught exception; CATCH_ALL_REF and
THROW_REF, the pseudo-instruction a trampoline block takes the caught exnref with and the rethrow of
it, which CFGStackify adds to fix an unwind mismatch), TargetOpcode's IMPLICIT_DEF, which
FixIrreducibleControlFlow's addImplicitDefs defines a register at the entry with, and STMTS, the
place of the block's Julia statements, which LLVM holds as the block's other instructions.
"""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyInstrInfo.h:32 WebAssemblyInstrInfo)" "LLVM's WebAssembly opcodes, the TableGen records WebAssemblyInstrInfo describes; Julia differs: the passes' opcodes alone, an @enum, where Julia's statements are one pseudo-instruction" Core.UInt8 @enum Opcode::UInt8 BLOCK LOOP END_BLOCK END_LOOP BR BR_IF BR_UNLESS BR_TABLE CONST_I32 COPY STMTS TRY_TABLE END_TRY_TABLE CATCH UNREACHABLE CATCH_ALL_REF THROW_REF IMPLICIT_DEF

"""    BLOCK_TYPE_VOID

A BLOCK's or LOOP's type with no params or results (WebAssembly::BlockType::Void)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:283 WebAssemblyCFGStackify::placeBlockMarker)" "LLVM's WebAssembly::BlockType::Void, the type placeBlockMarker gives a BLOCK with no params or results, the binary format's empty block type 0x40; Julia differs: the block type is an Int immediate of the passes' own MachineInstr" Core.Int const BLOCK_TYPE_VOID::Int = 0x40
"""    BLOCK_TYPE_CATCH

A BLOCK's type that is its catch clause's payload, the exception tag's parameters (LLVM's pointer
type for CATCH), filled where the instructions are lowered."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:695 WebAssemblyCFGStackify::placeTryTableMarker)" "LLVM's catch destination BLOCK takes the caught value's type, the pointer type placeTryTableMarker gives a CATCH's block; Julia differs: WasmTarget's tag holds the exception, so the type is filled from the tag's parameters where the instructions are lowered" Core.Int const BLOCK_TYPE_CATCH::Int = -2

"""    BLOCK_TYPE_EXNREF

A BLOCK's type whose result is an exnref, a trampoline's, which a catch_all_ref branches to
(WebAssembly::BlockType::Exnref, wasm::ValType::EXNREF)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:695 WebAssemblyCFGStackify::placeTryTableMarker)" "LLVM's WebAssembly::BlockType::Exnref, the type placeTryTableMarker gives a CATCH_ALL_REF's destination block, the binary format's exnref value type 0x69; Julia differs: the block type is an Int immediate of the passes' own MachineInstr" Core.Int const BLOCK_TYPE_EXNREF::Int = 0x69

"""    WASM_OPCODE_CATCH

A TRY_TABLE's catch clause of a tag, its payload to the label (BinaryFormat/Wasm.h)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:695 WebAssemblyCFGStackify::placeTryTableMarker)" "LLVM's wasm::WASM_OPCODE_CATCH, the catch clause kind placeTryTableMarker gives a TRY_TABLE's tag clause, the binary format's 0x00; Julia differs: the kind is an Int immediate of the passes' own MachineInstr" Core.Int const WASM_OPCODE_CATCH::Int = 0x00
"""    WASM_OPCODE_CATCH_ALL_REF

A TRY_TABLE's catch clause of every exception, its exnref to the label (BinaryFormat/Wasm.h)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:695 WebAssemblyCFGStackify::placeTryTableMarker)" "LLVM's wasm::WASM_OPCODE_CATCH_ALL_REF, the catch clause kind placeTryTableMarker gives a TRY_TABLE's catch-all clause, the binary format's 0x03; Julia differs: the kind is an Int immediate of the passes' own MachineInstr" Core.Int const WASM_OPCODE_CATCH_ALL_REF::Int = 0x03

"""    REGISTER_VALUE

An IMPLICIT_DEF's register kind: the value of the statement its index names, the register LLVM's
instruction selection gives an instruction's result."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:521 addImplicitDefs)" "LLVM's virtual registers are one index space, Register::index2VirtReg, the space addImplicitDefs walks; Julia differs: a statement's value, a PHI's IncomingReg and a label register are each indexed in a space of their own, so a register names its kind" Core.Int const REGISTER_VALUE::Int = 0
"""    REGISTER_INCOMING

An IMPLICIT_DEF's register kind: the IncomingReg of the PhiNode its index names, which PHIElimination
gives the PHI and its COPYs write."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:521 addImplicitDefs)" "LLVM's virtual registers are one index space, Register::index2VirtReg, the space addImplicitDefs walks; Julia differs: a statement's value, a PHI's IncomingReg and a label register are each indexed in a space of their own, so a register names its kind" Core.Int const REGISTER_INCOMING::Int = 1
"""    REGISTER_LABEL

An IMPLICIT_DEF's register kind: the label register its index names, which FixIrreducibleControlFlow
made (create_label_register!)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:521 addImplicitDefs)" "LLVM's virtual registers are one index space, Register::index2VirtReg, the space addImplicitDefs walks; Julia differs: a statement's value, a PHI's IncomingReg and a label register are each indexed in a space of their own, so a register names its kind" Core.Int const REGISTER_LABEL::Int = 2

"""    BLOCK_TYPE_RESULTS

A BLOCK's or LOOP's type that is the function's results, filled where the instructions are lowered
(WebAssembly::BlockType::Multivalue, which MCInstLower fills from the function's signature)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:2401 WebAssemblyCFGStackify::fixEndsAtEndOfFunction)" "LLVM's WebAssembly::BlockType::Multivalue, the type fixEndsAtEndOfFunction gives a block that ends the function, its results filled from the signature at lowering; Julia differs: the block type is an Int immediate of the passes' own MachineInstr" Core.Int const BLOCK_TYPE_RESULTS::Int = 0xffff

"""A block operand: the block's number in the machine CFG (LLVM's MachineOperand::isMBB)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyMCInstLower.cpp:224 WebAssemblyMCInstLower::lower)" "LLVM's MachineOperand of kind MO_MachineBasicBlock, one of the two kinds WebAssemblyMCInstLower::lower reads from a control instruction; Julia differs: a block is its number, Julia's BBNumber, not a pointer" Core.Int struct MOBlock
    mbb::Int
end
"""An immediate operand (LLVM's MachineOperand::isImm): a block type, a depth, a statement index."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyMCInstLower.cpp:224 WebAssemblyMCInstLower::lower)" "LLVM's MachineOperand of kind MO_Immediate, one of the two kinds WebAssemblyMCInstLower::lower reads from a control instruction; Julia differs: the immediate is an Int field of a struct of its own" Core.Int struct MOImm
    imm::Int
end

"""
    MachineOperand

An operand, a block or an immediate (LLVM's MachineOperand, its two kinds the stackifier reads).
A closed sum by construction: a `@closed` `Union` of two concrete structs.

precedent(llvm: MachineOperand's MachineOperandType tag; rust: an enum). Julia's differs: a `Union`
of concrete types, its matches checked `@exhaustive` when the package loads.
"""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyMCInstLower.cpp:224 WebAssemblyMCInstLower::lower)" "LLVM's MachineOperand is a tagged union whose kinds WebAssemblyMCInstLower::lower switches over; Julia differs: a closed Union of the two concrete kinds the passes use" Core.Union @closed const MachineOperand = Union{MOBlock, MOImm}

"""
    MachineInstr(opcode, operands, parent)

An instruction: its Opcode, its operands and `parent`, its block's number (LLVM's getParent).
BLOCK and LOOP take their block type (MOImm, 0x40 for none); BR a target block; BR_IF and BR_UNLESS
a target block and the statement index of Julia's GotoIfNot whose condition they test; STMTS the
first and last index of the block's Julia statements; BR_TABLE a label register then its target
blocks, the last the default; CONST_I32 a label register and the value it sets; COPY the statement
index of a PhiNode and the index of its edge whose value goes into the PHI's incoming register;
IMPLICIT_DEF the register it defines, its kind (REGISTER_VALUE, REGISTER_INCOMING, REGISTER_LABEL)
then its index in that kind.
"""
@quarantine pin"precedent(llvm: llvm/lib/CodeGen/MachineBasicBlock.cpp:152 ilist_traits::addNodeToList)" "LLVM's MachineInstr, an opcode with operands whose parent block is set as the block's instruction list takes it (addNodeToList); Julia differs: its parent is a block number in Julia's CFG, not a pointer" Base.Vector mutable struct MachineInstr
    opcode::Opcode
    operands::Vector{MachineOperand}
    parent::Int
end

"""
    MachineBasicBlock(number, preds, succs, instrs, ehpad)

A block's state: `number`, its place in the layout (LLVM's getNumber, renumbered by
RenumberBlocks), Julia's predecessors and successors by number, the instructions in order, and
whether it is an EH pad.
"""
@quarantine pin"precedent(llvm: llvm/lib/CodeGen/MachineBasicBlock.cpp:51 MachineBasicBlock::MachineBasicBlock)" "LLVM's MachineBasicBlock, its number, edges and instruction list; Julia differs: its edges are Julia's CFG's and its instructions the passes', numbered by Julia's BBNumber" Base.Vector mutable struct MachineBasicBlock
    number::Int
    preds::Vector{Int}
    succs::Vector{Int}
    instrs::Vector{MachineInstr}
    ehpad::Bool
end

"""
    MachineFunction

One body's machine code over Julia's CFG with codegen's top block as block 1 (Julia's block k is
block k + 1): `domtree`, Julia's dominator tree of it, `stmts`, the statements the CFG was computed
from, `blocks`, each block's state by its number in the CFG (a block a pass adds, after them), and
`layout`, the blocks in order. `label_registers` counts the i32 registers FixIrreducibleControlFlow
made (LLVM's virtual registers of its dispatch blocks), numbered from 1; `handlers`, Julia's try handler of each
statement and whether it may throw, which WebAssembly::mayThrow reads.
"""
@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:427 IRCode)" "LLVM's MachineFunction, its CFG and dominator tree Julia's own, as Julia's IRCode holds a body's statements with its CFG; Julia differs: the blocks' instructions and layout are the passes', held beside Julia's CFG" Core.Compiler.DomTree mutable struct MachineFunction
    domtree::Core.Compiler.DomTree
    stmts::Vector{NirStmt}
    blocks::Vector{MachineBasicBlock}
    layout::Vector{Int}
    label_registers::Int
    handlers::NirHandlers
end

"""
    machine_function(stmts, jcfg, handlers, at) -> MachineFunction

The machine code of a body whose statements are `stmts`, in NIR (nir_code), each jump naming the
statement it goes to: `jcfg`, Julia's CFG of them (compute_basic_blocks), with a top block before
Julia's first, as Julia's codegen emits its `top`
block before the first block of Julia's IR (src/codegen.cpp, emit_function), since Julia's first
block may have predecessors (`while true end`) and LLVM's entry block has none; and Julia's
dominator tree of it (construct_domtree). A block no path reaches leaves the layout and its edges
leave its successors' predecessors, as LLVM's UnreachableBlockElim runs before the backend. Each
block's instructions: STMTS, then its terminator read from Julia's last statement, BR for a
GotoNode and BR_UNLESS for a GotoIfNot (taken when the condition is false), and none for a block
that returns, falls through to the next, or enters a try region (an EnterNode, its CFG successors
the next block and the catch block).

A try region's catch block is an EH pad, begun by a CATCH of WasmTarget's one exception tag (the
role LLVM's instruction selection and LateEHPrepare play, a Julia catch catching every exception),
and its predecessors are exactly the blocks that unwind to it, as an LLVM EH pad's are: a block
holding a statement that may throw (`handlers`, Julia's answers) under a handler has that handler's
catch block as a successor, LLVM's unwind edge from an invoke to its landing pad, here read from
Julia's own facts, and Julia's CFG edge from the EnterNode's block to its catch block, which no
statement throws along, is dropped. Julia's CFG marks a catch block and the entry with a predecessor
0, which names no block and is dropped; the top block is the entry's one predecessor.

formal(dev/formal/CFGStackifyEH.tla) PadsOnlyUnwound, UnwindEdgesExact: an EH pad's predecessors are exactly the blocks unwinding to it, as Julia's inference sends them
"""
@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:94 compute_basic_blocks)" "Julia's IR is a CFG of its statements, the one compute_basic_blocks computes; Julia differs: codegen puts a top block before it, and the machine blocks hold the passes' instructions" Core.Compiler.construct_domtree function machine_function(stmts::Vector{NirStmt}, jcfg::Core.Compiler.CFG, handlers::NirHandlers, at::String)::MachineFunction
    local jb = jcfg.blocks
    local n = length(jb) + 1
    # block 1 is codegen's top, its one successor Julia's first block; Julia's block k is k + 1
    local bbs = Core.Compiler.BasicBlock[Core.Compiler.BasicBlock(Core.Compiler.StmtRange(0, -1), Int[], Int[2])]
    for (k, b) in enumerate(jb)
        local preds = Int[p + 1 for p in b.preds if p != 0]
        k == 1 && pushfirst!(preds, 1)
        push!(bbs, Core.Compiler.BasicBlock(b.stmts, preds, Int[s + 1 for s in b.succs]))
    end
    # each try region's catch block, by its EnterNode's statement; a catch block is an EH pad
    local catch_block(enter::Int) = begin
        local e = stmts[enter]
        e isa NirEnter || reject!(Internal("src/julia/machine.jl machine_function: statement $enter, a handler, is no EnterNode"), at)
        e.catch_dest == 0 && reject!(Unquarantined("src/julia/machine.jl: an EnterNode with no catch, a scope region (ScopedValues)"), "$at: statement $enter")
        Core.Compiler.block_for_inst(jcfg, e.catch_dest) + 1
    end
    local eh_pads = Set{Int}(catch_block(i) for i in eachindex(stmts) if stmts[i] isa NirEnter)
    # the EnterNode's own edge to its catch block goes: an EH pad is reached only by unwinding
    for b in 2:n
        local r = bbs[b].stmts
        isempty(r) && continue
        local last_ = stmts[last(r)]
        last_ isa NirEnter || continue
        local pad = catch_block(last(r))
        filter!(!=(pad), bbs[b].succs)
        filter!(!=(b), bbs[pad].preds)
    end
    # the unwind edges: a block with a statement that may throw under a handler reaches its catch block
    for b in 2:n
        for i in bbs[b].stmts
            local h = handlers.handler_at[i]
            (h == 0 || handlers.nothrow[i]) && continue
            local pad = catch_block(h)
            pad in bbs[b].succs || push!(bbs[b].succs, pad)
            b in bbs[pad].preds || push!(bbs[pad].preds, b)
        end
    end
    local domtree = Core.Compiler.construct_domtree(bbs)
    local reachable(b::Int) = !Core.Compiler.bb_unreachable(domtree, b)
    local blocks = MachineBasicBlock[]
    for b in 1:n
        local bb = bbs[b]
        local instrs = MachineInstr[]
        if b > 1
            local r = bb.stmts
            local last_ = stmts[last(r)]
            local branch = last_ isa Union{NirGoto, NirGotoIfNot}
            # an EH pad begins with the CATCH that receives the exception
            b in eh_pads && push!(instrs, MachineInstr(CATCH, MachineOperand[], b))
            push!(instrs, MachineInstr(STMTS, MachineOperand[MOImm(first(r)), MOImm(branch ? last(r) - 1 : last(r))], b))
            # a jump of the CodeInfo names a statement, the first of its block (block_for_inst)
            if last_ isa NirGoto
                push!(instrs, MachineInstr(BR, MachineOperand[MOBlock(Core.Compiler.block_for_inst(jcfg, last_.label) + 1)], b))
            elseif last_ isa NirGotoIfNot
                local dest = Core.Compiler.block_for_inst(jcfg, last_.dest) + 1
                dest == b + 1 || push!(instrs, MachineInstr(BR_UNLESS, MachineOperand[MOBlock(dest), MOImm(last(r))], b))
            end
        end
        push!(blocks, MachineBasicBlock(b, unique(Int[p for p in bb.preds if reachable(p)]), unique(bb.succs), instrs, b in eh_pads))
    end
    return MachineFunction(domtree, stmts, blocks, Int[b for b in 1:n if reachable(b)], 0, handlers)
end

"""    renumber_blocks!(mf) -> Nothing

Numbers each block by its place in the layout (LLVM's MachineFunction::RenumberBlocks)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 sortBlocks)" "LLVM's MachineFunction::RenumberBlocks, which sortBlocks calls so a block's number is its place in the layout; Julia differs: the layout is a vector of block numbers beside Julia's CFG" Base.enumerate function renumber_blocks!(mf::MachineFunction)::Nothing
    for (i, b) in enumerate(mf.layout)
        mf.blocks[b].number = i
    end
    return nothing
end

"""    create_machine_basic_block!(mf) -> Int

A new block with no edges or instructions, outside the layout (LLVM's
MachineFunction::CreateMachineBasicBlock); a pass places it."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:352 WebAssemblyFixIrreducibleControlFlow::makeSingleEntryLoop)" "LLVM's MachineFunction::CreateMachineBasicBlock, as makeSingleEntryLoop creates its dispatch block outside the layout; Julia differs: the new block, which Julia's CFG lacks, is numbered after its blocks" Base.push! function create_machine_basic_block!(mf::MachineFunction)::Int
    push!(mf.blocks, MachineBasicBlock(0, Int[], Int[], MachineInstr[], false))
    return length(mf.blocks)
end

"""    get_prev_node(mf, b) -> Union{Int,Nothing}

The block before `b` in the layout, nothing for the first (LLVM's ilist getPrevNode)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:283 WebAssemblyCFGStackify::placeBlockMarker)" "LLVM's ilist_node getPrevNode over the layout, the layout predecessor placeBlockMarker reads; Julia differs: the layout is a vector of block numbers, searched for the block" Base.findfirst function get_prev_node(mf::MachineFunction, b::Int)::Union{Int,Nothing}
    local i = findfirst(==(b), mf.layout)
    i === nothing && reject!(Internal("src/julia/machine.jl get_prev_node: block $b is not in the layout"), "get_prev_node")
    return i == 1 ? nothing : mf.layout[i - 1]
end

"""    is_terminator(mi) -> Bool

Whether an instruction ends its block's straight-line code (LLVM's MachineInstr::isTerminator, the
isTerminator flag WebAssemblyInstrControl.td sets on BR, BR_IF, BR_UNLESS, BR_TABLE and UNREACHABLE)."""
@quarantine pin"precedent(llvm: llvm/lib/CodeGen/MachineBasicBlock.cpp:244 MachineBasicBlock::getFirstTerminator)" "LLVM's MachineInstr::isTerminator, the TableGen flag getFirstTerminator reads, set on the branches, unreachable and throw_ref; Julia differs: the flag is the opcode's membership in a tuple, as TableGen's records are not read" Base.in is_terminator(mi::MachineInstr)::Bool = mi.opcode in (BR, BR_IF, BR_UNLESS, BR_TABLE, UNREACHABLE, THROW_REF)

"""    is_barrier(mi) -> Bool

Whether control never falls through an instruction (LLVM's MachineInstr::isBarrier, the isBarrier
flag WebAssemblyInstrControl.td sets on BR and BR_TABLE)."""
@quarantine pin"precedent(llvm: llvm/lib/CodeGen/MachineBasicBlock.cpp:1007 MachineBasicBlock::getFallThrough)" "LLVM's MachineInstr::isBarrier, the TableGen flag getFallThrough reads to tell a block that cannot fall through; Julia differs: the flag is the opcode's membership in a tuple, as TableGen's records are not read" Base.in is_barrier(mi::MachineInstr)::Bool = mi.opcode in (BR, BR_TABLE, UNREACHABLE, THROW_REF)

"""    create_label_register!(mf) -> Int

A new i32 register (LLVM's MachineRegisterInfo::createVirtualRegister of I32RegClass)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:352 WebAssemblyFixIrreducibleControlFlow::makeSingleEntryLoop)" "LLVM's MachineRegisterInfo::createVirtualRegister of I32RegClass, the label register makeSingleEntryLoop's dispatch switches on; Julia differs: a label register is an index of its own kind, given a local by WasmTarget's code generator" Core.Int function create_label_register!(mf::MachineFunction)::Int
    mf.label_registers += 1
    return mf.label_registers
end

"""    recompute_domtree!(mf) -> Nothing

Julia's dominator tree of the CFG as the passes have changed it (construct_domtree)."""
@quarantine pin"precedent(julia: Compiler/src/ssair/domtree.jl:241 construct_domtree)" "Julia's dominator tree of a CFG is construct_domtree's; Julia differs: it is built again over the machine CFG a pass changed, its blocks holding no statements" Core.Compiler.construct_domtree function recompute_domtree!(mf::MachineFunction)::Nothing
    mf.domtree = Core.Compiler.construct_domtree(Core.Compiler.BasicBlock[
        Core.Compiler.BasicBlock(Core.Compiler.StmtRange(0, -1), copy(b.preds), copy(b.succs)) for b in mf.blocks])
    return nothing
end

"""    terminators(mf, b) -> Vector{MachineInstr}

The block's instructions from its first terminator to its end (LLVM's
MachineBasicBlock::terminators)."""
@quarantine pin"precedent(llvm: llvm/lib/CodeGen/MachineBasicBlock.cpp:244 MachineBasicBlock::getFirstTerminator)" "LLVM's MachineBasicBlock::terminators, the instructions from getFirstTerminator to the block's end; Julia differs: a vector slice of the block's instructions" Base.findfirst function terminators(mf::MachineFunction, b::Int)::Vector{MachineInstr}
    local instrs = mf.blocks[b].instrs
    local i = findfirst(is_terminator, instrs)
    return i === nothing ? MachineInstr[] : instrs[i:end]
end

"""
    reg_operands(f, mf, mi) -> Nothing

The registers `mi` reads and defines, in its operands' order, each passed to `f(def, kind, id)`: `def`
false for a use and true for a definition, `kind` REGISTER_VALUE, REGISTER_INCOMING or REGISTER_LABEL
and `id` the register's index in that kind, as LLVM's MachineInstr holds its register operands, each a
use or a def, the operands MachineRegisterInfo's use and def lists index. STMTS is the block's Julia
statements, each an instruction of its own, in order: a PHI reads its IncomingReg (PHIElimination's
rewrite) and defines its value; a PhiC defines its value, from its register the Upsilons naming it
write, which no kind indexes; an Upsilon reads its value and defines no register (Julia's codegen
stores its value into its PhiC's slot, emit_upsilonnode); any other statement reads the statement
values among its value operands (nir_value_operands, the values the code generator reads: a try
region's leave, an exception pop and a preservation region's end read none) and defines its value.
COPY reads the PHI's value on its edge and defines the PHI's IncomingReg; BR_IF and BR_UNLESS read their
GotoIfNot's condition; BR_TABLE reads its label register, which CONST_I32 defines; IMPLICIT_DEF
defines its register.
"""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:521 addImplicitDefs)" "LLVM's MachineInstr holds its register operands, each a use or a def, which MachineRegisterInfo's use and def lists index by register, the lists addImplicitDefs reads (use_nodbg_empty); Julia differs: a statement names a value by SSAValue and the passes' instructions name a register by its kind and index, so the operands are read from each instruction as it is walked" Base.foreach function reg_operands(f::Function, mf::MachineFunction, mi::MachineInstr)::Nothing
    local imm(k::Int) = (mi.operands[k]::MOImm).imm
    local use_value(v::Union{NirValue,Nothing}) = (v isa NirSSA && f(false, REGISTER_VALUE, v.id); nothing)
    local op = mi.opcode
    if op == STMTS
        for k in imm(1):imm(2)
            local st = mf.stmts[k]
            if st isa NirPhi
                f(false, REGISTER_INCOMING, k)
                f(true, REGISTER_VALUE, k)
            elseif st isa NirPhiC
                f(true, REGISTER_VALUE, k)
            elseif st isa NirUpsilon
                foreach(use_value, nir_value_operands(st))
            else
                foreach(use_value, nir_value_operands(st))
                f(true, REGISTER_VALUE, k)
            end
        end
    elseif op == COPY
        use_value((mf.stmts[imm(1)]::NirPhi).values[imm(2)])
        f(true, REGISTER_INCOMING, imm(1))
    elseif op == BR_IF || op == BR_UNLESS
        use_value((mf.stmts[imm(2)]::NirGotoIfNot).cond)
    elseif op == BR_TABLE
        f(false, REGISTER_LABEL, imm(1))
    elseif op == CONST_I32
        f(true, REGISTER_LABEL, imm(1))
    elseif op == IMPLICIT_DEF
        f(true, imm(1), imm(2))
    end
    return nothing
end

"""    post_order(mf, entry) -> Vector{Int}

The blocks reachable from `entry` in a depth-first postorder over successors (LLVM's po_iterator,
llvm/ADT/PostOrderIterator.h)."""
@quarantine pin"precedent(julia: Compiler/src/ssair/domtree.jl:123 DFS!)" "a depth-first walk of a CFG's successors from its entry, Julia's DFS! numbering its blocks in pre and post order, as LLVM's po_iterator walks them; Julia differs: the blocks alone are returned, in postorder, where DFS! records both numberings" Base.push! function post_order(mf::MachineFunction, entry::Int)::Vector{Int}
    local out = Int[]
    local seen = Set{Int}([entry])
    local stack = Tuple{Int,Int}[(entry, 1)]
    while !isempty(stack)
        local b, i = stack[end]
        local succs = mf.blocks[b].succs
        if i <= length(succs)
            stack[end] = (b, i + 1)
            local s = succs[i]
            s in seen || (push!(seen, s); push!(stack, (s, 1)))
        else
            pop!(stack)
            push!(out, b)
        end
    end
    return out
end

"""
    PriorityQueue()

Blocks by priority (LLVM's PriorityQueue, llvm/ADT/PriorityQueue.h, a std::priority_queue): `pq_top`
is the block no other block outranks under the queue's comparator `less`, as a max-heap's top.
"""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 sortBlocks)" "LLVM's PriorityQueue over std::priority_queue, the ready lists sortBlocks orders blocks by; Julia differs: a vector whose top is found under the comparator, where Julia's compiler keeps a binary heap of its own (Compiler/src/ssair/heap.jl)" Base.Vector struct PriorityQueue
    items::Vector{Int}
    PriorityQueue() = new(Int[])
end

"""    pq_push!(q, b) -> Nothing"""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 sortBlocks)" "std::priority_queue::push, as sortBlocks pushes a ready block; Julia differs: push! onto the queue's vector, the order found at pop" Base.push! function pq_push!(q::PriorityQueue, b::Int)::Nothing
    push!(q.items, b)
    return nothing
end

"""    pq_pop!(q, less) -> Int

Removes and returns the top: the block `b` with `less(b, c)` for no other `c` (std::priority_queue's
top then pop, its comparator a strict weak order)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 sortBlocks)" "std::priority_queue::top and pop, the greatest under the comparator, as sortBlocks takes its next block; Julia differs: the top is found by one scan under the comparator, a strict weak order, and removed by deleteat!" Base.deleteat! function pq_pop!(q::PriorityQueue, less::Function)::Int
    isempty(q.items) && reject!(Internal("src/julia/machine.jl pq_pop!: top of an empty queue"), "PriorityQueue.top")
    local t = 1
    for i in 2:length(q.items)
        less(q.items[t], q.items[i]) && (t = i)
    end
    local b = q.items[t]
    deleteat!(q.items, t)
    return b
end

"""    pq_empty(q) -> Bool"""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 sortBlocks)" "std::priority_queue::empty, as sortBlocks tests its ready lists; Julia differs: isempty of the queue's vector" Base.isempty pq_empty(q::PriorityQueue)::Bool = isempty(q.items)

"""    get_block_numbered(mf, n) -> Union{Int,Nothing}

The block numbered `n`, nothing past the last (LLVM's MachineFunction::getBlockNumbered)."""
@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:77 maybeUpdateTerminator)" "LLVM's MachineFunction::getBlockNumbered, as maybeUpdateTerminator finds a block's original layout successor by its number; Julia differs: the block is found by its number over the layout's vector" Base.findfirst function get_block_numbered(mf::MachineFunction, n::Int)::Union{Int,Nothing}
    local i = findfirst(b -> mf.blocks[b].number == n, mf.layout)
    return i === nothing ? nothing : mf.layout[i]
end

"""    sd_get(b, v)

Pushes `v`, an SDValue of the type legalizer's expansions: a constant node, an `Int64` (a half
ExpandIntRes_Constant splits off a literal), by `i64.const`, any other value by `local.get` of the
local holding it."""
@quarantine pin"llvm/include/llvm/CodeGen/SelectionDAGNodes.h:147 SDValue" "llvm/include/llvm/CodeGen/SelectionDAGNodes.h:147 SDValue is a node of the DAG, a constant or a value; Julia's IR builds no DAG, so an expansion holds a constant half as an Int64 and every other value in a local of the function being written" Core.Int64 function sd_get(b::AbstractInstructionsBuilder, v)::Nothing
    v isa Int64 ? WasmBuilder.i64_const(b, v) : WasmBuilder.local_get(b, v)
    return nothing
end

@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:427 IRCode)" "closed-world-independent stackified control-flow layout and structurally-escaping SSA indices cached per (CodeInstance, has_results, exception_mode, stmts_len) when Config.ir_cache == true; retains no NirStmt, NirBinding, or DomTree (dev/MARCH.md 2.4)" WasmTarget.MachineBasicBlock struct CachedStackify
    blocks::Vector{MachineBasicBlock}
    layout::Vector{Int}
    escaping::Vector{Int}
end

@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:427 IRCode)" "world-independent CodeInstance -> Dict{(has_results, exception_mode, ir_hash) => CachedStackify} cache used when Config.ir_cache == true (dev/MARCH.md 2.4)" Base.WeakKeyDict const _STACKIFY_CACHE::WeakKeyDict{Core.CodeInstance,Dict{Tuple{Bool,Symbol,UInt64},CachedStackify}} = WeakKeyDict{Core.CodeInstance,Dict{Tuple{Bool,Symbol,UInt64},CachedStackify}}()

@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:94 compute_basic_blocks)" "clear the world-independent CFG and stackifier caches (dev/MARCH.md 2.4)" Base.empty! function clear_ir_cache!()::Nothing
    lock(_IR_CACHE_LOCK) do
        empty!(_CFG_CACHE)
        empty!(_STACKIFY_CACHE)
    end
    return nothing
end

@quarantine pin"precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow.cpp:521 addImplicitDefs)" "compute or look up the world-independent stackified CFG layout and structurally-escaping SSA indices for a body (dev/MARCH.md 2.4)" Core.CodeInstance function cached_stackify(ci::Core.CodeInstance, has_results::Bool, exception_mode::Symbol, ir_hash::UInt64, use_cache::Bool, build_mf::Function)::CachedStackify
    local key = (has_results, exception_mode, ir_hash)
    if use_cache
        local hit = lock(_IR_CACHE_LOCK) do
            local d = get(_STACKIFY_CACHE, ci, nothing)
            d === nothing ? nothing : get(d, key, nothing)
        end
        hit === nothing || return hit
    end
    local mf::MachineFunction = build_mf()
    local def_scope = Dict{Int,Int}()
    local escaping_set = Base.IdSet{Int}()
    local escaping = Int[]
    let open = Int[0], next = 0
        local operand(def::Bool, kind::Int, id::Int) = begin
            kind == REGISTER_VALUE || return nothing
            if def
                def_scope[id] = open[end]
            elseif haskey(def_scope, id) && !(def_scope[id] in open)
                if !(id in escaping_set)
                    push!(escaping_set, id)
                    push!(escaping, id)
                end
            end
            return nothing
        end
        for mbb in mf.layout, mi in mf.blocks[mbb].instrs
            local op = mi.opcode
            if op == BLOCK || op == LOOP || op == TRY_TABLE
                push!(open, next += 1)
            elseif op == END_BLOCK || op == END_LOOP || op == END_TRY_TABLE
                pop!(open)
            else
                reg_operands(operand, mf, mi)
            end
        end
    end
    for mi in mf.blocks[mf.layout[1]].instrs
        if mi.opcode == IMPLICIT_DEF && (mi.operands[1]::MOImm).imm == REGISTER_VALUE
            local id = (mi.operands[2]::MOImm).imm
            if !(id in escaping_set)
                push!(escaping_set, id)
                push!(escaping, id)
            end
        end
    end
    local entry = CachedStackify(mf.blocks, mf.layout, escaping)
    if use_cache
        lock(_IR_CACHE_LOCK) do
            local d = get!(() -> Dict{Tuple{Bool,Symbol,UInt64},CachedStackify}(), _STACKIFY_CACHE, ci)
            d[key] = entry
        end
    end
    return entry
end
