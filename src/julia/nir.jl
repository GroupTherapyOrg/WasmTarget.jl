# NIR, the IR codegen consumes (dev/MARCH.md 1.A10): Julia's own optimized statement forms, read once
# from the ClosedWorld Julia's trim verifier accepted (src/julia/subset.jl), each statement a kind of
# one closed sum and each operand a kind of another, with the type Julia inferred for every statement.
# Nothing here guesses a type or re-derives an answer Julia gave: a statement keeps Julia's form and its
# operands, a literal is Julia's own `Core.Const`, and a statement's type is its `ssavaluetypes` entry,
# or, for a body Julia stored without them (a constant return), its CodeInstance's `rettype`. A form
# outside the census is a located rejection, never a guess. Every node kind is a concrete struct in the
# closed `NirStmt`/`NirValue` sums, with typed fields and load-time exhaustiveness checks.

"""An operand that is a statement's value, Julia's `Core.SSAValue`; `id` its statement."""
@quarantine pin"julia/src/julia.h:1669 jl_is_ssavalue" "Core's SSAValue, the IR node julia.h's jl_is_ssavalue tests, naming a statement's value by its index; Julia differs: dart's Kernel nests the subexpression where Julia's optimized IR names it" Core.SSAValue struct NirSSA
    id::Int
end

"""An operand that is an argument, Julia's `Core.Argument`; `n` its position, 1 the callee itself."""
@quarantine pin"julia/src/julia.h:1679 jl_is_argument" "Core's Argument, the IR node julia.h's jl_is_argument tests, naming an argument by its position; Julia differs: dart's Kernel names a parameter by its variable, where Julia's optimized IR names it by its index" Core.Argument struct NirArgument
    n::Int
end

"""
    NirBinding

A module binding as the program's world holds it, Julia's answers there: `ref`, the binding; `world`, the world it
was read at, the ClosedWorld's (check_subset's, compile's `world`); `defined` (isdefinedglobal), `constant`
(jl_is_const), `deprecated` (jl_is_binding_deprecated), `value` (getglobal; `nothing` when it has no value) and `type`, its declared type
(`Core.get_binding_type`, `Any` when untyped), each run at that world by its one constructor, `NirBinding(world, ref)`,
the one reader of a binding's facts (K1.5). Read once, where
build_nir meets the binding in an operand or a statement of the closed world, and held by that node and by the
NirWorld's table (nir_binding): no reader of a binding's fact takes a world, so no reader can read one at another
(the fact's one source, D5; a wrong world cannot be written, D6). A binding's definedness, constancy and value are a
world's (Julia 1.12 partitions every binding by world age: `isconst` "is specific to a particular world age",
base/runtime_internals.jl:412), so a compiler whose own code runs in an earlier world than its program's
(test/smoke.jl's judge) reads the program's bindings where the program lives, never where the compiler runs.
Its fields are const and it is compared by identity: a closed world holds one per binding (NirBindings).

precedent(julia: src/julia.h:775 jl_binding_partition_t, a binding's kind and value over a range of worlds, which
Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref resolves once, at inference's world, leaving its
Const in the IR the optimizer and codegen read;
GPUCompiler: CompilerJob.world, the one world a job's reads use). dart differs: its compiler reads no binding of the
program's world; a Kernel StaticGet names its Field, whose declaration the compiler holds.
"""
@quarantine pin"precedent(julia: src/julia.h:775 jl_binding_partition_t)" "a binding's facts are Julia's answers at the program's world, resolved once where the NIR meets the GlobalRef, as Julia's inference resolves a binding partition at its world (Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)" Core.GlobalRef mutable struct NirBinding
    const ref::GlobalRef
    const world::UInt
    const defined::Bool
    const constant::Bool
    const deprecated::Bool
    const value::Any
    # a Type always: jl_f_get_binding_type answers the partition's restriction, a global's declared type, or Any
    # itself where none is declared (julia/src/builtins.c:1403 jl_f_get_binding_type), so no field holds Any here
    const type::Type
    # the partition the facts were read in (src/julia.h:775 jl_binding_partition_t), the range of worlds they hold at
    const partition::Core.BindingPartition
    # the one constructor is the one reader of a binding's facts (K1.5): `ref`'s facts at `world`, Julia's answers
    # there by its builtins, jl_is_const and jl_is_binding_deprecated alone (isdefinedglobal, getglobal,
    # get_binding_type), run in that world, and the partition they hold in (lookup_binding_partition), as
    # Base.@world reads a binding (precedent(julia: base/essentials.jl:1257 _resolve_in_world)); no constructor
    # takes the facts, so no NirBinding holds a fact Julia did not answer at its world
    function NirBinding(world::UInt, ref::GlobalRef)
        local defined = Base.invoke_in_world(world, isdefinedglobal, ref.mod, ref.name)::Bool
        return new(ref, world, defined, Base.invoke_in_world(world, _binding_is_const, ref.mod, ref.name)::Bool,
                   Base.invoke_in_world(world, _binding_is_deprecated, ref.mod, ref.name)::Bool,
                   defined ? Base.invoke_in_world(world, getglobal, ref.mod, ref.name) : nothing,
                   Base.invoke_in_world(world, Core.get_binding_type, ref.mod, ref.name),
                   Base.lookup_binding_partition(world, ref))
    end
end

# the one reader's assertion, run when the package loads: NirBinding has one constructor method, in this file,
# the read of a binding at a world, taking the world and the GlobalRef and never the facts (K1.5)
@quarantine pin"precedent(julia: base/essentials.jl:1257 _resolve_in_world)" "the one reader's assertion, run when the package loads: a binding's facts are read at the program's world alone, as Base.@world reads one (precedent(julia: base/essentials.jl:1257 _resolve_in_world))" Base.Val construction_check(::Val{:NirBinding})::Int =
    check_verifying_constructor(NirBinding, @__FILE__, Tuple{UInt,GlobalRef})

"""
    NirBindings(world)

The bindings a conversion to NIR meets, each read once at `world`, the world the converted code was inferred at (the
ClosedWorld's, in build_nir): `table`, one NirBinding per GlobalRef, made by nir_binding! the first time an operand
or a statement names it.
"""
@quarantine pin"precedent(julia: src/julia.h:799 jl_binding_t)" "a closed world's bindings, each read once at its world, as Julia's binding holds its partitions, each a range of worlds" Base.Dict struct NirBindings
    world::UInt
    table::Dict{GlobalRef,NirBinding}
    NirBindings(world::UInt) = new(world, Dict{GlobalRef,NirBinding}())
end

"""An operand that is a module binding, Julia's `GlobalRef`, as Julia wrote it: `ref`, and `binding`, its facts at
the program's world (NirBinding)."""
@quarantine pin"precedent(julia: src/julia.h:199 jl_globalref_t)" "Julia's optimized IR reads a module binding through a GlobalRef" Core.GlobalRef struct NirGlobal
    ref::GlobalRef
    binding::NirBinding
    NirGlobal(binding::NirBinding) = new(binding.ref, binding)
end

"""An operand that is a literal (a `QuoteNode`'s payload or any other constant), as Julia's own
`Core.Const` lattice element holds it."""
@quarantine pin"julia/src/julia.h:1684 jl_is_quotenode" "a literal operand, any value, as Julia's IR quotes one in a QuoteNode, the node julia.h's jl_is_quotenode tests; Julia differs: NIR holds it in Julia's Const lattice element whatever form the IR gave it, where dart's Kernel has a node per kind of literal" Core.QuoteNode struct NirConst
    c::Core.Const
end

# A literal keys the constant caches (constants.jl's constantInfo, dart's canonicalization by
# identity), so its hash must cost what === costs. Julia's objectid of an immutable value walks
# every path through its fields, which is exponential on a constant whose fields share heap objects:
# a 40-level DAG is 2^40 paths. === stops at a shared heap object, so it is linear there. The hash
# walks a structured immutable's fields depth first, in field order, over at most 64 values: equal (===) literals take the same walk, so the hash agrees with ===, its cost is bounded
# whatever the sharing, and same-type literals that differ in their first values hash apart (a hash
# by the type alone made N of them collide, the cache quadratic, A51S13). A value Julia stores flat
# (isbits), a String, Symbol or Type is hashed itself, and a mutable object by its address (objectid).
# formal(dev/formal/ConstantHash.tla) AgreesWithEgal, Bounded, StableKeys: the hash agrees with ===, its walk bounded, a key's hash stable
@quarantine pin"julia/src/builtins.c:412 immut_id_" "a literal's hash agreeing with ===, as Julia's objectid hashes an immutable value through its fields; Julia differs: immut_id_ recurses through every path of a value, exponential where its fields share objects, so the hash walks a bounded count of its first values" Base.hash Base.hash(c::NirConst, h::UInt)::UInt = _bounded_hash(c.c.val, h, Ref(64))

@quarantine pin"julia/src/builtins.c:412 immut_id_" "an immutable value's hash over its fields depth first, as Julia's immut_id_ walks them, a mutable object told by its address; Julia differs: the walk stops after a fixed count of values, so its cost is bounded whatever the sharing, and equal literals take the same walk" Base.hash function _bounded_hash(@nospecialize(v), h::UInt, budget::Base.RefValue{Int})::UInt
    budget[] -= 1
    isbits(v) && return hash(objectid(v), h)
    v isa Union{String,Symbol,Type} && return hash(v, h)
    # a mutable object is told by its address, as === tells it, never its contents (which change, and
    # may contain the object itself)
    ismutable(v) && return hash(objectid(v), h)
    h = hash(typeof(v), h)
    for i in 1:nfields(v)
        budget[] <= 0 && break
        h = isdefined(v, i) ? _bounded_hash(getfield(v, i), h, budget) : hash(i, h)
    end
    return h
end

"""
    NirValue

An operand of a NIR statement: `NirSSA`, `NirArgument`, `NirGlobal` or `NirConst`, the four forms an
operand of Julia's optimized IR takes. A closed sum by construction: a `Union` of concrete structs that
subtype nothing, `@closed`, and `value_form` its `@exhaustive` match, checked when the package loads
(`construction_check(::Val{:NirValue})`).

precedent(rust: enum + exhaustive match; dart: sealed class + exhaustive switch). Julia's differs: a
`Union` of concrete types, its exhaustiveness checked when the package loads.
"""
@quarantine pin"pkg/kernel/lib/src/ast/expressions.dart:11 Expression" "the operand sum, SSA value, argument, global and literal, the forms an operand takes as dart's sealed Expression is the base of its Kernel's expressions; Julia differs: a closed sum is a Union, since Julia has no sealed classes or enums, and its matches are checked exhaustive when the package loads" Core.Union @closed const NirValue = Union{NirSSA, NirArgument, NirGlobal, NirConst}

# an operand's form, one arm per kind (dart's switch over a sealed class)
@quarantine pin"julia/base/show.jl:1827 show_unquoted" "an operand's form named in text, one arm per kind, as Julia's show_unquoted prints an SSAValue and has a method per IR form; Julia differs: the kinds are a closed sum matched by one @exhaustive switch, as dart switches over a sealed class, where show dispatches" Core.String function value_form(v::NirValue)::String
    @exhaustive v::NirValue begin
        NirSSA => "ssa"
        NirArgument => "argument"
        NirGlobal => "global"
        NirConst => "literal"
    end
end

# ---- the statement kinds, one per form of Julia's optimized IR ----------------------------------
"""`Expr(:call, f, args...)`: a call Julia's optimizer left; `args` its operands, the callee first."""
@quarantine pin"julia/src/ast.c:24 jl_call_sym" "a call, Expr(:call), its head jl_call_sym; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirCall
    args::Vector{NirValue}
end
"""`Expr(:invoke, target, f, args...)`: a call Julia resolved; `target` the instance it calls."""
@quarantine pin"julia/src/ast.c:25 jl_invoke_sym" "a call resolved to its MethodInstance or CodeInstance, Expr(:invoke), its head jl_invoke_sym; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirInvoke
    target::Union{Core.MethodInstance, Core.CodeInstance}
    args::Vector{NirValue}
end
"""`Expr(:new, T, fields...)`: an allocation; `args` its type operand and fields."""
@quarantine pin"julia/src/ast.c:53 jl_new_sym" "an allocation, Expr(:new), its head jl_new_sym; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirNew
    args::Vector{NirValue}
end
"""`Expr(:foreigncall, name, rt, argtypes, nreq, cc, args...)`: a foreign call, its operands as Julia wrote them."""
@quarantine pin"julia/src/ast.c:61 jl_foreigncall_sym" "a foreign call, Expr(:foreigncall), its head jl_foreigncall_sym; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirForeignCall
    args::Vector{NirValue}
end
"""`Expr(:boundscheck[, flag])`: whether bounds are checked here."""
@quarantine pin"julia/src/ast.c:69 jl_boundscheck_sym" "Julia's bounds-check elision, Expr(:boundscheck), its head jl_boundscheck_sym; Julia differs: dart has no bounds-check elision, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirBoundscheck
    args::Vector{NirValue}
end
"""`Expr(:gc_preserve_begin, values...)`: the values kept alive until its end."""
@quarantine pin"julia/src/ast.c:96 jl_gc_preserve_begin_sym" "the opening of a GC preservation region, Expr(:gc_preserve_begin), its head jl_gc_preserve_begin_sym; Julia differs: WasmGC needs no preservation, but the IR holds the form, so NIR mirrors it as a struct of its closed sum" Core.Expr struct NirGCPreserveBegin
    args::Vector{NirValue}
end
"""`Expr(:gc_preserve_end, token)`: the end of a preservation region."""
@quarantine pin"julia/src/ast.c:97 jl_gc_preserve_end_sym" "the close of a GC preservation region, Expr(:gc_preserve_end), its head jl_gc_preserve_end_sym; Julia differs: WasmGC needs no preservation, but the IR holds the form, so NIR mirrors it as a struct of its closed sum" Core.Expr struct NirGCPreserveEnd
    args::Vector{NirValue}
end
"""`Expr(:leave, tokens...)`: leaving try regions."""
@quarantine pin"julia/src/ast.c:49 jl_leave_sym" "the exit from try regions, Expr(:leave), its head jl_leave_sym; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirLeave
    args::Vector{NirValue}
end
"""`Expr(:pop_exception, token)`: restoring the exception stack after a catch."""
@quarantine pin"julia/src/ast.c:50 jl_pop_exception_sym" "the restore of Julia's exception stack, Expr(:pop_exception), its head jl_pop_exception_sym; Julia differs: dart has no exception stack, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirPopException
    args::Vector{NirValue}
end
"""`Expr(:the_exception)`: the exception a catch region received."""
@quarantine pin"julia/src/ast.c:51 jl_exc_sym" "the caught exception, Expr(:the_exception), its head jl_exc_sym, the symbol the_exception; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirTheException
    args::Vector{NirValue}
end
"""`Expr(:loopinfo, hints...)`: loop hints, with no effect on a value."""
@quarantine pin"julia/src/ast.c:73 jl_loopinfo_sym" "Julia's loop hints, Expr(:loopinfo), its head jl_loopinfo_sym; Julia differs: dart has no loop hints, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirLoopInfo
    args::Vector{NirValue}
end
"""`Expr(:throw_undef_if_not, name, cond)`: an UndefVarError unless `cond`."""
@quarantine pin"julia/src/ast.c:94 jl_throw_undef_if_not_sym" "Julia's undefined-variable check, Expr(:throw_undef_if_not), its head jl_throw_undef_if_not_sym; Julia differs: dart's Kernel nests a structured tree, where Julia's optimized IR is a flat statement list, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirThrowUndefIfNot
    args::Vector{NirValue}
end
"""`Expr(:cfunction, ...)`: a C function pointer to a Julia function, its operands as Julia wrote them."""
@quarantine pin"julia/src/ast.c:72 jl_cfunction_sym" "Julia's @cfunction, Expr(:cfunction), its head jl_cfunction_sym; Julia differs: dart has no C function pointer, so NIR mirrors the form as a struct of its closed sum" Core.Expr struct NirCFunction
    args::Vector{NirValue}
end
"""`Expr(:invoke_modify, target, f, args...)`: a resolved modifyfield!-style call; `target` the instance of
its operator Julia resolved, which codegen calls as the modify's operator (julia/src/codegen.cpp:5422
emit_invoke_modify, `lival`), a callee as an invoke's target is, no value of the program."""
@quarantine pin"julia/src/codegen.cpp:5422 emit_invoke_modify" "Julia's resolved atomic modify, Expr(:invoke_modify), its first operand the operator's resolved instance, which codegen reads as the modify's operator (julia/src/codegen.cpp:5429 lival)" Core.Expr struct NirInvokeModify
    target::Union{Core.MethodInstance, Core.CodeInstance}
    args::Vector{NirValue}
end
"""`Core.GotoNode`: a jump to statement `label`."""
@quarantine pin"julia/src/julia.h:1675 jl_is_gotonode" "Core's GotoNode, the IR node julia.h's jl_is_gotonode tests, a jump to a statement; Julia differs: Julia's IR is a flat statement list with jumps, where dart's Kernel is structured" Core.GotoNode struct NirGoto
    label::Int
end
"""`Core.GotoIfNot`: a jump to statement `dest` unless `cond`."""
@quarantine pin"julia/src/julia.h:1676 jl_is_gotoifnot" "Core's GotoIfNot, the IR node julia.h's jl_is_gotoifnot tests, a conditional jump; Julia differs: Julia's IR is a flat statement list with jumps, where dart's Kernel is structured" Core.GotoIfNot struct NirGotoIfNot
    cond::NirValue
    dest::Int
end
"""`Core.ReturnNode` with a value: the body returns `val`."""
@quarantine pin"julia/src/julia.h:1677 jl_is_returnnode" "Core's ReturnNode with a value, the IR node julia.h's jl_is_returnnode tests; Julia differs: a ReturnNode with no value marks unreachable code, so NIR mirrors the two apart" Core.ReturnNode struct NirReturn
    val::NirValue
end
"""`Core.ReturnNode` with no value: a statement Julia proved unreachable."""
@quarantine pin"julia/src/julia.h:1677 jl_is_returnnode" "Core's ReturnNode with no value, the IR node julia.h's jl_is_returnnode tests, which marks unreachable code; Julia differs: dart's Kernel has no unreachable statement, so NIR mirrors it apart from a return" Core.ReturnNode struct NirUnreachable
end
"""`Core.PhiNode`: the value from the predecessor statement `edges[k]` is `values[k]`, `nothing` where unassigned."""
@quarantine pin"julia/src/julia.h:1681 jl_is_phinode" "Core's PhiNode, the IR node julia.h's jl_is_phinode tests, an SSA merge of its edges' values; Julia differs: Julia's optimized IR is in SSA form, where dart's Kernel merges through variables" Core.PhiNode struct NirPhi
    edges::Vector{Int32}
    values::Vector{Union{Nothing, NirValue}}
end
"""`Core.PiNode`: `val` narrowed to `typ` on this path, as Julia's inference proved."""
@quarantine pin"julia/src/julia.h:1680 jl_is_pinode" "Core's PiNode, the IR node julia.h's jl_is_pinode tests, narrowing a value to a type on one path; Julia differs: dart's Kernel promotes a variable's type by flow analysis, where Julia's IR names the narrowed value" Core.PiNode struct NirPi
    val::NirValue
    typ::Type
end
"""`Core.EnterNode`: a try region whose catch begins at statement `catch_dest`; `scope` its scope, if any."""
@quarantine pin"julia/src/julia.h:1678 jl_is_enternode" "Core's EnterNode, the IR node julia.h's jl_is_enternode tests, entering a try region; Julia differs: Julia's IR is a flat statement list, where dart's Kernel nests a try block" Core.EnterNode struct NirEnter
    catch_dest::Int
    scope::Union{Nothing, NirValue}
end
"""`Core.UpsilonNode`: a value a PhiC of a catch region receives, `nothing` where unassigned."""
@quarantine pin"julia/src/julia.h:1683 jl_is_upsilonnode" "Core's UpsilonNode, the IR node julia.h's jl_is_upsilonnode tests, a value sent to an exception phi; Julia differs: dart's Kernel merges through variables, where Julia's IR sends each value to its PhiCNode" Core.UpsilonNode struct NirUpsilon
    val::Union{Nothing, NirValue}
end
"""`Core.PhiCNode`: the value a catch region receives from its Upsilons."""
@quarantine pin"julia/src/julia.h:1682 jl_is_phicnode" "Core's PhiCNode, the IR node julia.h's jl_is_phicnode tests, an exception phi of its upsilons' values; Julia differs: dart's Kernel merges through variables, where Julia's IR merges at a catch" Core.PhiCNode struct NirPhiC
    values::Vector{NirValue}
end
"""A `nothing` statement: a statement the optimizer emptied."""
@quarantine pin"julia/src/julia.h:1644 jl_is_nothing" "an emptied statement, nothing, the value julia.h's jl_is_nothing tests, which Julia's optimizer leaves in a deleted statement's place; Julia differs: dart's Kernel removes a node, so NIR mirrors the empty place as a struct of its closed sum" Core.Nothing struct NirNothing
end
"""A statement that is a `GlobalRef`: a read of a module binding, `ref`, and `binding`, its facts at the program's
world (NirBinding)."""
@quarantine pin"precedent(julia: src/julia.h:199 jl_globalref_t)" "Julia's optimized IR can read a binding as a statement of its own" Core.GlobalRef struct NirGlobalRead
    ref::GlobalRef
    binding::NirBinding
    NirGlobalRead(binding::NirBinding) = new(binding.ref, binding)
end

"""
    NirStmt

A NIR statement: one kind per form of Julia's optimized IR, holding Julia's own operands. A closed sum
by construction: a `@closed` `Union` of concrete structs that subtype nothing, `stmt_form` its
`@exhaustive` match, checked when the package loads (`construction_check(::Val{:NirStmt})`); a form
Julia adds is an edit of this line, and every match over it then owes its arm at load.

precedent(rust: enum + exhaustive match; dart: sealed class + exhaustive switch, kernel_nodes.dart's
node kinds). Julia's differs: a `Union` of concrete types, its exhaustiveness checked when the package
loads.
"""
@quarantine pin"pkg/kernel/lib/src/ast/statements.dart:11 Statement" "the statement sum, each form of Julia's optimized IR, as dart's sealed Statement is the base of its Kernel's statements; Julia differs: a closed sum is a Union, since Julia has no sealed classes or enums, and its matches are checked exhaustive when the package loads" Core.Union @closed const NirStmt = Union{
    NirCall, NirInvoke, NirNew, NirForeignCall, NirBoundscheck, NirGCPreserveBegin, NirGCPreserveEnd,
    NirLeave, NirPopException, NirTheException, NirLoopInfo, NirThrowUndefIfNot, NirCFunction,
    NirInvokeModify, NirGoto, NirGotoIfNot, NirReturn, NirUnreachable, NirPhi, NirPi, NirEnter,
    NirUpsilon, NirPhiC, NirNothing, NirGlobalRead}

# a statement's form, one arm per kind (dart's switch over a sealed class)
@quarantine pin"julia/Compiler/src/ssair/show.jl:78 print_stmt" "a statement's form named in text, one arm per kind, as Julia's print_stmt prints each IR statement; Julia differs: the kinds are a closed sum matched by one @exhaustive switch, as dart switches over a sealed class" Core.String function stmt_form(st::NirStmt)::String
    @exhaustive st::NirStmt begin
        NirCall => "call"
        NirInvoke => "invoke"
        NirNew => "new"
        NirForeignCall => "foreigncall"
        NirBoundscheck => "boundscheck"
        NirGCPreserveBegin => "gc_preserve_begin"
        NirGCPreserveEnd => "gc_preserve_end"
        NirLeave => "leave"
        NirPopException => "pop_exception"
        NirTheException => "the_exception"
        NirLoopInfo => "loopinfo"
        NirThrowUndefIfNot => "throw_undef_if_not"
        NirCFunction => "cfunction"
        NirInvokeModify => "invoke_modify"
        NirGoto => "goto"
        NirGotoIfNot => "gotoifnot"
        NirReturn => "return"
        NirUnreachable => "unreachable"
        NirPhi => "phi"
        NirPi => "pi"
        NirEnter => "enter"
        NirUpsilon => "upsilon"
        NirPhiC => "phic"
        NirNothing => "nothing"
        NirGlobalRead => "global"
    end
end

"""
    nir_valid_phiblock_stmt(st) -> Bool

Whether Julia's phi block lasts past the statement, Julia's is_valid_phiblock_stmt
(Compiler/src/ssair/ir.jl:153), which its verifier reads (Compiler/src/ssair/verify.jl:336-347, a
`nothing` passed over at :286): a PhiNode, and every statement that is no Expr, UpsilonNode, PhiCNode
or SSAValue (`nothing`, a GlobalRef, a PiNode; a GotoNode, GotoIfNot, ReturnNode or EnterNode, each
its block's last statement, so no PhiNode follows it); of the Exprs only one of head
:static_parameter, which the NIR holds none of. NIR reads a getglobal call of a constant module and
name as the GlobalRef it names (nir_getglobal_ref), so a NirGlobalRead is the GlobalRef's.
"""
@quarantine pin"julia/Compiler/src/ssair/ir.jl:153 is_valid_phiblock_stmt" "Julia's verifier admits a PhiNode after the statements of its block's phi block, which Julia's codegen places at the block's start (julia/src/codegen.cpp:5820 emit_phinode_assign)" Core.Bool function nir_valid_phiblock_stmt(st::NirStmt)::Bool
    @exhaustive st::NirStmt begin
        NirCall => false
        NirInvoke => false
        NirNew => false
        NirForeignCall => false
        NirBoundscheck => false
        NirGCPreserveBegin => false
        NirGCPreserveEnd => false
        NirLeave => false
        NirPopException => false
        NirTheException => false
        NirLoopInfo => false
        NirThrowUndefIfNot => false
        NirCFunction => false
        NirInvokeModify => false
        NirGoto => true
        NirGotoIfNot => true
        NirReturn => true
        NirUnreachable => true
        NirPhi => true
        NirPi => true
        NirEnter => true
        NirUpsilon => false
        NirPhiC => false
        NirNothing => true
        NirGlobalRead => true
    end
end

"""
    NirHandlers

A body's try regions as Julia's compiler answers them: `handler_at[i]`, the statement of the
EnterNode whose catch handles statement `i`, 0 where none does (compute_trycatch's catch handler),
`exception_at[i]`, the statement of the EnterNode whose caught exception is the top of Julia's
exception stack at statement `i`, the one `the_exception` and `rethrow()` read, 0 where none is
(compute_trycatch's exception stack, which a catch block pushes and a :pop_exception pops), and
`nothrow[i]`, whether statement `i` sends no exception to its handler as Julia's inference
decides it: a return or a :leave never does, every other statement unless it carries IR_FLAG_NOTHROW.
The stackifier reads them as LLVM reads an invoke's unwind edge (src/julia/machine.jl).
"""
@quarantine pin"julia/Compiler/src/inferencestate.jl:243 HandlerInfo" "each statement's try handler, as Julia's inference records handler_at for each statement, and whether it can throw; Julia differs: the nothrow flags, read from IR_FLAG_NOTHROW, are kept beside the handlers, which the stackifier reads as LLVM reads an invoke's unwind edge" Base.BitVector struct NirHandlers
    handler_at::Vector{Int}
    exception_at::Vector{Int}
    nothrow::BitVector
end

"""
    NirBody

One function of the closed world in NIR: `ci`, the CodeInstance Julia inferred; `stmts`, its statements
in Julia's order; `types`, the type Julia inferred for each statement; `cfg`, Julia's CFG of the
statements (compute_basic_blocks), and `handlers`, its try regions (NirHandlers), which the
stackifier reads beside them (src/julia/machine.jl).
"""
@quarantine pin"julia/src/julia.h:494 jl_code_instance_t" "a function of the closed world, the CodeInstance Julia inferred and its optimized code, its statements, types, CFG, try regions, and structural IR hash; Julia differs: dart's member holds a Kernel body, where NIR holds Julia's own CodeInstance beside the statements it reads from it" Core.CodeInstance struct NirBody
    ci::Core.CodeInstance
    stmts::Vector{NirStmt}
    types::Vector{Type}
    cfg::Core.Compiler.CFG
    handlers::NirHandlers
    ir_hash::UInt64
end

# ---- building --------------------------------------------------------------------------------------
"""
    nir_code(code, ssaflags, bindings, at) -> (Vector{NirStmt}, Core.Compiler.CFG, NirHandlers)

The statements of an optimized CodeInfo's `code` in NIR, Julia's CFG of them (compute_basic_blocks,
whose blocks and edges name statements by their position, the same in both), and its try regions:
each statement's catch handler and exception stack top (compute_trycatch, over the CodeInfo's
statements, whose catch destinations are statements) and whether it sends no exception to that handler. The one reader of a
body's raw statements, so every later stage, the stackifier's included, reads the closed sums. Each binding an
operand or a statement names is read once at `bindings`' world, the world the code was inferred at, into its node
(NirBinding, nir_binding!).

Whether a statement sends an exception to its handler is inference's rule (typeinf_local,
Compiler/src/abstractinterpretation.jl): a block's GotoNode, GotoIfNot and EnterNode carry
IR_FLAG_NOTHROW where they cannot throw; a ReturnNode and a :leave end their block without reaching
propagate_to_error_handler!, so neither throws whatever its flag (the optimizer's stmt_effect_flags
flags a :leave as it does any unknown head, not nothrow); every other statement throws unless
flagged.
"""
@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:94 compute_basic_blocks)" "thread-safe lock protecting world-independent CFG and stackifier caches when Config.ir_cache == true (dev/MARCH.md 2.4)" Base.ReentrantLock const _IR_CACHE_LOCK::ReentrantLock = ReentrantLock()
@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:94 compute_basic_blocks)" "structural fingerprint of a CodeInfo's statements and ssaflags so _CFG_CACHE and _STACKIFY_CACHE never hit stale entries on equal-length IR rewrites" Base.hash function _ir_structure_hash(code::Vector{Any}, ssaflags::Vector{UInt32})::UInt64
    local h::UInt64 = hash(length(code), UInt64(0x9e3779b97f4a7c15))
    @inbounds for i in eachindex(code)
        local st = code[i]
        h = hash(ssaflags[i], h)
        if st isa Core.GotoNode
            h = hash(st.label, hash(UInt8(1), h))
        elseif st isa Core.GotoIfNot
            h = hash(st.dest, hash(UInt8(2), h))
        elseif st isa Core.EnterNode
            h = hash(st.catch_dest, hash(UInt8(3), h))
        elseif st isa Core.ReturnNode
            h = hash(isdefined(st, :val), hash(UInt8(4), h))
        elseif st isa Core.PhiNode
            h = hash(length(st.edges), hash(UInt8(5), h))
            for e in st.edges
                h = hash(e, h)
            end
        elseif st isa Core.PhiCNode
            h = hash(length(st.values), hash(UInt8(6), h))
        elseif st isa Core.UpsilonNode
            h = hash(isdefined(st, :val), hash(UInt8(7), h))
        elseif st isa Core.PiNode
            h = hash(UInt8(8), h)
        elseif st isa Expr
            h = hash(st.head, hash(length(st.args), hash(UInt8(9), h)))
            if st.head === :leave
                for a in st.args
                    h = hash(a isa Core.SSAValue ? a.id : 0, h)
                end
            end
        else
            h = hash(st === nothing ? UInt8(10) : UInt8(11), h)
        end
    end
    return h
end
@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:94 compute_basic_blocks)" "world-independent CodeInstance -> (ir_hash, CFG, handler_at, exception_at) cache used when Config.ir_cache == true; GlobalRef bindings are always resolved freshly at the current world (dev/MARCH.md 2.4)" Base.WeakKeyDict const _CFG_CACHE::WeakKeyDict{Core.CodeInstance,Tuple{UInt64,Core.Compiler.CFG,Vector{Int},Vector{Int}}} = WeakKeyDict{Core.CodeInstance,Tuple{UInt64,Core.Compiler.CFG,Vector{Int},Vector{Int}}}()

@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:94 compute_basic_blocks)" "Julia's IR is a CFG compute_basic_blocks reads from its optimized statements, read here once; optionally reuses world-independent CFG/trycatch tables keyed by (CodeInstance, ir_hash) when use_cache == true" Core.Compiler.compute_basic_blocks function nir_code(code::Vector{Any}, ssaflags::Vector{UInt32}, bindings::NirBindings, at::String; ci::Union{Nothing,Core.CodeInstance} = nothing, types::Union{Nothing,Vector{Type}} = nothing, use_cache::Bool = false, ir_hash::UInt64 = UInt64(0))::Tuple{Vector{NirStmt},Core.Compiler.CFG,NirHandlers}
    length(ssaflags) == length(code) || reject!(Internal("src/julia/nir.jl nir_code: $(length(ssaflags)) flags for $(length(code)) statements"), at)
    local cfg::Core.Compiler.CFG
    local handler_at::Vector{Int}
    local exception_at::Vector{Int}
    local hit = false
    local h::UInt64 = use_cache && ci !== nothing ? (ir_hash == UInt64(0) ? _ir_structure_hash(code, ssaflags) : ir_hash) : UInt64(0)
    if use_cache && ci !== nothing
        local cached = lock(_IR_CACHE_LOCK) do
            get(_CFG_CACHE, ci, nothing)
        end
        if cached !== nothing && cached[1] == h
            cfg = cached[2]
            handler_at = cached[3]
            exception_at = cached[4]
            hit = true
        end
    end
    if !hit
        local info = Core.Compiler.compute_trycatch(code)
        # a region with a scope and no catch (catch_dest 0) handles nothing: its statements' handler is the one around it
        local catching(h::Int) = begin
            while h != 0 && code[info.handlers[h].enter_idx].catch_dest == 0
                h = info.handler_at[info.handlers[h].enter_idx][1]
            end
            h == 0 ? 0 : info.handlers[h].enter_idx
        end
        handler_at = info === nothing ? zeros(Int, length(code)) : Int[catching(h) for (h, _) in info.handler_at]
        exception_at = info === nothing ? zeros(Int, length(code)) :
            Int[e == 0 ? 0 : info.handlers[e].enter_idx for (_, e) in info.handler_at]
        cfg = Core.Compiler.compute_basic_blocks(code)
        if use_cache && ci !== nothing
            lock(_IR_CACHE_LOCK) do
                _CFG_CACHE[ci] = (h, cfg, handler_at, exception_at)
            end
        end
    end
    local stmts = NirStmt[_nir_stmt(st, bindings, at) for st in code]
    # a phi's value of type Union{}, a variable never assigned on the path its edge ends, is as one Julia left out: codegen gives LLVM's
    # phi an undef there (julia/src/codegen.cpp:9497)
    for (pc, st) in enumerate(stmts)
        types !== nothing && st isa NirPhi && any(v -> v isa NirSSA && types[v.id] === Union{}, st.values) || continue
        stmts[pc] = NirPhi(st.edges, Union{Nothing,NirValue}[v isa NirSSA && types[v.id] === Union{} ? nothing : v for v in st.values])
    end
    # Julia's Compiler/src/tfuncs.jl:3006 intrinsic_nothrow marks pointerref/pointerset IR_FLAG_NOTHROW even when
    # the pointer's element type is non-isbits (which julia/src/intrinsics.cpp:760 is_valid_intrinsic_elptr rejects
    # with jl_error at run time). Keeping them throwing lets the Wasm stackifier wrap them in try_table so Julia
    # try/catch catches their ErrorException just as native setjmp/longjmp does.
    local may_throw_pointer(st::NirStmt)::Bool = begin
        st isa NirCall && !isempty(st.args) || return false
        local cal = st.args[1]
        local f = cal isa NirConst ? cal.c.val : (cal isa NirGlobal && nir_binding_is_constant(cal.binding) ? cal.binding.value : nothing)
        f === Core.Intrinsics.pointerref || f === Core.Intrinsics.pointerset
    end
    local nothrow = BitVector([code[i] isa Core.ReturnNode || Meta.isexpr(code[i], :leave) ||
                               (ssaflags[i] & Core.Compiler.IR_FLAG_NOTHROW != 0 && !may_throw_pointer(stmts[i]))
                               for i in eachindex(code)])
    _nir_fold_compute_sparams!(stmts, nothrow, ci, types)
    cfg, handler_at, exception_at = _nir_simplify_const_branches!(stmts, cfg, handler_at, exception_at, nothrow, at)
    _nir_dce_dead_type_exprs!(stmts, nothrow, at)
    return stmts, cfg, NirHandlers(handler_at, exception_at, nothrow)
end

# Substitute folded SSA values with compile-time constants across one NIR statement.
# One @exhaustive match over the closed NirStmt sum, mirroring nir_operands.
@quarantine pin"julia/Compiler/src/ssair/ir.jl:643 userefs" "substitutes folded SSA uses across a NIR statement, mirroring Julia's userefs walk over a statement's operands" Base.Dict function _nir_subst_stmt(st::NirStmt, subs::Dict{Int,NirConst})::NirStmt
    local sub(v::NirValue)::NirValue = v isa NirSSA ? get(subs, v.id, v) : v
    local sub_opt(v::Union{Nothing,NirValue})::Union{Nothing,NirValue} = v === nothing ? nothing : sub(v)
    local sub_vec(vs::Vector{NirValue})::Vector{NirValue} = begin
        local changed = false
        for v in vs
            if v isa NirSSA && haskey(subs, v.id)
                changed = true
                break
            end
        end
        changed || return vs
        return NirValue[sub(v) for v in vs]
    end
    @exhaustive st::NirStmt begin
        (x::NirCall) => let a = sub_vec(x.args); a === x.args ? x : NirCall(a) end
        (x::NirInvoke) => let a = sub_vec(x.args); a === x.args ? x : NirInvoke(x.target, a) end
        (x::NirNew) => let a = sub_vec(x.args); a === x.args ? x : NirNew(a) end
        (x::NirForeignCall) => let a = sub_vec(x.args); a === x.args ? x : NirForeignCall(a) end
        (x::NirBoundscheck) => let a = sub_vec(x.args); a === x.args ? x : NirBoundscheck(a) end
        (x::NirGCPreserveBegin) => let a = sub_vec(x.args); a === x.args ? x : NirGCPreserveBegin(a) end
        (x::NirGCPreserveEnd) => let a = sub_vec(x.args); a === x.args ? x : NirGCPreserveEnd(a) end
        (x::NirLeave) => let a = sub_vec(x.args); a === x.args ? x : NirLeave(a) end
        (x::NirPopException) => let a = sub_vec(x.args); a === x.args ? x : NirPopException(a) end
        (x::NirTheException) => let a = sub_vec(x.args); a === x.args ? x : NirTheException(a) end
        (x::NirLoopInfo) => let a = sub_vec(x.args); a === x.args ? x : NirLoopInfo(a) end
        (x::NirThrowUndefIfNot) => let a = sub_vec(x.args); a === x.args ? x : NirThrowUndefIfNot(a) end
        (x::NirCFunction) => let a = sub_vec(x.args); a === x.args ? x : NirCFunction(a) end
        (x::NirInvokeModify) => let a = sub_vec(x.args); a === x.args ? x : NirInvokeModify(x.target, a) end
        (x::NirGoto) => x
        (x::NirGotoIfNot) => let c = sub(x.cond); c === x.cond ? x : NirGotoIfNot(c, x.dest) end
        (x::NirReturn) => let v = sub(x.val); v === x.val ? x : NirReturn(v) end
        (x::NirUnreachable) => x
        (x::NirPhi) => begin
            local changed = false
            for v in x.values
                if v isa NirSSA && haskey(subs, v.id)
                    changed = true
                    break
                end
            end
            changed || return x
            NirPhi(x.edges, Union{Nothing,NirValue}[sub_opt(v) for v in x.values])
        end
        (x::NirPi) => let v = sub(x.val); v === x.val ? x : NirPi(v, x.typ) end
        (x::NirEnter) => let s = sub_opt(x.scope); s === x.scope ? x : NirEnter(x.catch_dest, s) end
        (x::NirUpsilon) => let v = sub_opt(x.val); v === x.val ? x : NirUpsilon(v) end
        (x::NirPhiC) => let vs = sub_vec(x.values); vs === x.values ? x : NirPhiC(vs) end
        (x::NirNothing) => x
        (x::NirGlobalRead) => x
    end
end

# Exact compile-time folding of Core._compute_sparams(m, args...) and Core._svec_ref(sv, i) emitted by
# Julia's inliner when a signature has an unbound static parameter that fails to fold during abstract
# interpretation (julia/src/builtins.c:2087 jl_f__compute_sparams, :2108 jl_f__svec_ref).
# Semantics: jl_f__compute_sparams forms tt = jl_inst_arg_tuple_type(args...) and returns env from
# jl_type_intersection_env(tt, m->sig, &env). Whenever m is a constant Method and every argument has
# an exact runtime Core.Typeof (or a small finite union of exact types whose intersections all produce
# the identical env by ===), folding to that env and propagating into Core._svec_ref is exact and
# eliminates the host Core.Method literal before closed-world class collection.
@quarantine pin"julia/src/builtins.c:2087 jl_f__compute_sparams" "folds Core._compute_sparams(m, args...) via jl_type_intersection_with_env when every argument's exact runtime Core.Typeof is statically determined (julia/src/builtins.c:2087 jl_f__compute_sparams) and propagates constant Core._svec_ref indexing (julia/src/builtins.c:2108 jl_f__svec_ref)" Core._compute_sparams function _nir_fold_compute_sparams!(stmts::Vector{NirStmt}, nothrow::BitVector, ci::Union{Nothing,Core.CodeInstance}, types::Union{Nothing,Vector{Type}})::Nothing
    local const_val(v::NirValue)::Union{Nothing,Some} = begin
        v isa NirConst && return Some(v.c.val)
        v isa NirGlobal && nir_binding_is_constant(v.binding) && return Some(v.binding.value)
        return nothing
    end
    local has_compute_sparams = false
    for st in stmts
        if st isa NirCall && !isempty(st.args)
            local f_opt = const_val(st.args[1])
            if f_opt !== nothing && something(f_opt) === Core._compute_sparams
                has_compute_sparams = true
                break
            end
        end
    end
    has_compute_sparams || return nothing
    local exact_typeof_members(v::NirValue)::Union{Nothing,Vector{Type}} = begin
        local cv = const_val(v)
        cv !== nothing && return Type[Core.Typeof(something(cv))]
        (ci === nothing || types === nothing) && return nothing
        local T::Type
        if v isa NirSSA
            1 <= v.id <= length(types) || return nothing
            T = types[v.id]
        elseif v isa NirArgument
            T = nir_argument_type(ci.def, v)
        else
            return nothing
        end
        T === Union{} && return nothing
        local ms = Base.uniontypes(T)
        isempty(ms) && return nothing
        local out = Type[]
        for u in ms
            if Core.Compiler.isconstType(u)
                push!(out, u)
            elseif u === Core.TypeofBottom
                push!(out, Type{Union{}})
            elseif u isa DataType && isconcretetype(u) && !Base.iskindtype(u)
                push!(out, u)
            else
                return nothing
            end
        end
        return out
    end
    local eval_compute_sparams(m::Method, args::Vector{NirValue})::Union{Nothing,Core.SimpleVector} = begin
        local n = length(args) - 2
        n >= 1 || return nothing
        local choices = Vector{Vector{Type}}(undef, n)
        local total = 1
        for j in 1:n
            local cs = exact_typeof_members(args[j + 2])
            cs === nothing && return nothing
            total *= length(cs)
            total <= 16 || return nothing
            choices[j] = cs
        end
        local chosen = Vector{Type}(undef, n)
        local first_env::Union{Nothing,Core.SimpleVector} = nothing
        for comb in 0:(total - 1)
            local rem = comb
            for j in n:-1:1
                local cs = choices[j]
                local len = length(cs)
                chosen[j] = cs[(rem % len) + 1]
                rem ÷= len
            end
            local tt = Tuple{chosen...}
            local pair = ccall(:jl_type_intersection_with_env, Any, (Any, Any), tt, m.sig)::Core.SimpleVector
            local env = pair[2]::Core.SimpleVector
            if first_env === nothing
                first_env = env
            elseif !(env === first_env)
                return nothing
            end
        end
        return first_env
    end
    while true
        local subs = Dict{Int,NirConst}()
        for k in eachindex(stmts)
            local st = stmts[k]
            st isa NirCall && !isempty(st.args) || continue
            local f_opt = const_val(st.args[1])
            f_opt === nothing && continue
            local f = something(f_opt)
            if f === Core._compute_sparams && length(st.args) >= 3
                local m_opt = const_val(st.args[2])
                m_opt !== nothing && something(m_opt) isa Method || continue
                local env = eval_compute_sparams(something(m_opt)::Method, st.args)
                env === nothing && continue
                subs[k] = NirConst(Core.Const(env))
                stmts[k] = NirNothing()
                nothrow[k] = true
            elseif f === Core._svec_ref && length(st.args) == 3
                local sv_opt = const_val(st.args[2])
                local idx_opt = const_val(st.args[3])
                (sv_opt !== nothing && idx_opt !== nothing) || continue
                local sv = something(sv_opt)
                local idx = something(idx_opt)
                (sv isa Core.SimpleVector && idx isa Int && 1 <= idx <= length(sv)) || continue
                subs[k] = NirConst(Core.Const(sv[idx]))
                stmts[k] = NirNothing()
                nothrow[k] = true
            end
        end
        isempty(subs) && break
        for i in eachindex(stmts)
            stmts[i] = _nir_subst_stmt(stmts[i], subs)
        end
    end
    return nothing
end

# Exact constant-branch folding and unreachable basic-block pruning on NIR before machine lowering.
# Evaluates compile-time Bool values (Bool literals, constant Bool bindings, Expr(:boundscheck) under
# Base.JLOptions().check_bounds exactly as julia/src/cgutils.cpp:2067 bounds_check_enabled resolves it,
# NirPi narrowing of known Bool, and pure Bool intrinsics not_int/and_int/or_int/xor_int/=== on known
# Bool operands). Simplifies NirGotoIfNot with a constant Bool condition to fallthrough (true) or
# NirGoto (false), prunes unreachable blocks via BFS from entry block 1, clears dead statements to
# NirNothing, updates reachable NirPhi/NirPhiC incoming edges, and removes unused folded Bool ops.
@quarantine pin"julia/Compiler/src/ssair/passes.jl:2100 adce_pass!" "exact constant-branch folding of compile-time Bool conditions (including Expr(:boundscheck) under Base.JLOptions().check_bounds, as julia/src/cgutils.cpp:2067 bounds_check_enabled resolves it) and unreachable basic-block pruning before machine lowering, as Julia's adce_pass! removes unreachable dead code" Core.Compiler.CFG function _nir_simplify_const_branches!(stmts::Vector{NirStmt}, cfg::Core.Compiler.CFG, handler_at::Vector{Int}, exception_at::Vector{Int}, nothrow::BitVector, at::String)::Tuple{Core.Compiler.CFG,Vector{Int},Vector{Int}}
    any(st -> st isa NirGotoIfNot, stmts) || return cfg, handler_at, exception_at
    local nb = length(cfg.blocks)
    nb == 0 && return cfg, handler_at, exception_at
    local opt_cb = Base.JLOptions().check_bounds
    local const_bool(v::NirValue, known::Dict{Int,Bool})::Union{Nothing,Bool} = begin
        if v isa NirConst
            return v.c.val isa Bool ? v.c.val : nothing
        elseif v isa NirGlobal
            return nir_binding_is_constant(v.binding) && v.binding.value isa Bool ? v.binding.value : nothing
        elseif v isa NirSSA
            return get(known, v.id, nothing)
        end
        return nothing
    end
    local callee_of(st::NirCall)::Any = begin
        isempty(st.args) && return nothing
        local f = st.args[1]
        f isa NirConst && return f.c.val
        f isa NirGlobal && nir_binding_is_constant(f.binding) && return f.binding.value
        return nothing
    end
    local eval_bool_stmt(st::NirStmt, known::Dict{Int,Bool})::Union{Nothing,Bool} = begin
        if st isa NirBoundscheck
            opt_cb == 1 && return true
            opt_cb == 2 && return false
            isempty(st.args) && return true
            local a = st.args[1]
            return a isa NirConst && a.c.val isa Bool ? a.c.val : nothing
        elseif st isa NirPi
            local bv = const_bool(st.val, known)
            return bv isa Bool && (bv isa st.typ) ? bv : nothing
        elseif st isa NirCall
            local f = callee_of(st)
            if f === Core.Intrinsics.not_int && length(st.args) == 2
                local a = const_bool(st.args[2], known)
                return a isa Bool ? !a : nothing
            elseif (f === Core.Intrinsics.and_int || f === Core.Intrinsics.or_int ||
                    f === Core.Intrinsics.xor_int || f === Core.:(===)) && length(st.args) == 3
                local a = const_bool(st.args[2], known)
                local b = const_bool(st.args[3], known)
                (a isa Bool && b isa Bool) || return nothing
                f === Core.Intrinsics.and_int && return a & b
                f === Core.Intrinsics.or_int && return a | b
                f === Core.Intrinsics.xor_int && return xor(a, b)
                return a === b
            elseif f === Core.isa && length(st.args) == 3
                local b_val = st.args[3]
                local T_opt = b_val isa NirConst ? Some(b_val.c.val) :
                    (b_val isa NirGlobal && nir_binding_is_constant(b_val.binding) ? Some(b_val.binding.value) : nothing)
                if T_opt !== nothing && something(T_opt) isa Type
                    local a_val = st.args[2]
                    if a_val isa NirConst
                        return a_val.c.val isa something(T_opt)
                    elseif a_val isa NirGlobal && nir_binding_is_constant(a_val.binding)
                        return a_val.binding.value isa something(T_opt)
                    elseif a_val isa NirSSA
                        local bv = get(known, a_val.id, nothing)
                        bv isa Bool && return bv isa something(T_opt)
                    end
                end
            end
        elseif st isa NirPhi && !isempty(st.values)
            local first_v = st.values[1]
            first_v === nothing && return nothing
            local bv = const_bool(first_v, known)
            bv isa Bool || return nothing
            for j in 2:length(st.values)
                local vj = st.values[j]
                vj === nothing && return nothing
                const_bool(vj, known) === bv || return nothing
            end
            return bv
        end
        return nothing
    end
    local bbs = cfg.blocks
    local cloned = false
    local reach = trues(nb)
    local known_pure = Dict{Int,Bool}()
    while true
        local known = Dict{Int,Bool}()
        local prop = true
        while prop
            prop = false
            for b in 1:nb
                reach[b] || continue
                for k in bbs[b].stmts
                    haskey(known, k) && continue
                    local bv = eval_bool_stmt(stmts[k], known)
                    if bv isa Bool
                        known[k] = bv
                        if stmts[k] isa Union{NirBoundscheck,NirCall}
                            known_pure[k] = bv
                        end
                        prop = true
                    end
                end
            end
        end
        local folded_any = false
        for b in 1:nb
            reach[b] || continue
            local r = bbs[b].stmts
            isempty(r) && continue
            local last_idx = last(r)
            local st = stmts[last_idx]
            st isa NirGotoIfNot || continue
            local cv = const_bool(st.cond, known)
            cv isa Bool || continue
            if cv === true && b >= nb
                continue
            end
            if !cloned
                bbs = Core.Compiler.BasicBlock[Core.Compiler.BasicBlock(bb.stmts, copy(bb.preds), copy(bb.succs)) for bb in cfg.blocks]
                handler_at = copy(handler_at)
                exception_at = copy(exception_at)
                cloned = true
            end
            if cv === true
                stmts[last_idx] = NirNothing()
                nothrow[last_idx] = true
                bbs[b] = Core.Compiler.BasicBlock(r, bbs[b].preds, Int[b + 1])
            else
                local dest_bb = Core.Compiler.block_for_inst(cfg, st.dest)
                stmts[last_idx] = NirGoto(st.dest)
                nothrow[last_idx] = true
                bbs[b] = Core.Compiler.BasicBlock(r, bbs[b].preds, Int[dest_bb])
            end
            folded_any = true
        end
        folded_any || break
        # Recompute reachability from entry block 1 via BFS over CFG and EH unwind edges.
        fill!(reach, false)
        reach[1] = true
        local queue = Int[1]
        local qhead = 1
        while qhead <= length(queue)
            local u = queue[qhead]
            qhead += 1
            for v in bbs[u].succs
                if 1 <= v <= nb && !reach[v]
                    reach[v] = true
                    push!(queue, v)
                end
            end
            for k in bbs[u].stmts
                local h = handler_at[k]
                if h != 0 && !nothrow[k]
                    local est = stmts[h]
                    if est isa NirEnter && est.catch_dest != 0
                        local pad = Core.Compiler.block_for_inst(cfg, est.catch_dest)
                        if 1 <= pad <= nb && !reach[pad]
                            reach[pad] = true
                            push!(queue, pad)
                        end
                    end
                end
            end
        end
        local reach_stmt = falses(length(stmts))
        for b in 1:nb
            local r = bbs[b].stmts
            if !reach[b]
                bbs[b] = Core.Compiler.BasicBlock(r, Int[], Int[])
                for k in r
                    stmts[k] = NirNothing()
                    handler_at[k] = 0
                    exception_at[k] = 0
                    nothrow[k] = true
                end
            else
                for k in r
                    reach_stmt[k] = true
                end
            end
        end
        # Rebuild predecessor lists for reachable blocks, preserving Julia's 0 sentinel.
        local new_preds = Vector{Vector{Int}}(undef, nb)
        for b in 1:nb
            local ps = Int[]
            if reach[b] && (0 in bbs[b].preds)
                push!(ps, 0)
            end
            new_preds[b] = ps
        end
        for u in 1:nb
            reach[u] || continue
            for v in bbs[u].succs
                (1 <= v <= nb && reach[v]) || continue
                u in new_preds[v] || push!(new_preds[v], u)
            end
        end
        for b in 1:nb
            reach[b] || continue
            bbs[b] = Core.Compiler.BasicBlock(bbs[b].stmts, new_preds[b], bbs[b].succs)
        end
        # Prune dead incoming edges from reachable NirPhi and dead upsilons from reachable NirPhiC.
        for b in 1:nb
            reach[b] || continue
            local bpreds = bbs[b].preds
            for k in bbs[b].stmts
                local st = stmts[k]
                if st isa NirPhi
                    local drop = false
                    for i in eachindex(st.edges)
                        if !(Core.Compiler.block_for_inst(cfg, Int(st.edges[i])) in bpreds)
                            drop = true
                            break
                        end
                    end
                    if drop
                        local ne = Int32[]
                        local nv = Union{Nothing,NirValue}[]
                        for i in eachindex(st.edges)
                            if Core.Compiler.block_for_inst(cfg, Int(st.edges[i])) in bpreds
                                push!(ne, st.edges[i])
                                push!(nv, st.values[i])
                            end
                        end
                        stmts[k] = NirPhi(ne, nv)
                    end
                elseif st isa NirPhiC
                    local drop = false
                    for v in st.values
                        if v isa NirSSA && !reach_stmt[v.id]
                            drop = true
                            break
                        end
                    end
                    if drop
                        local nv = NirValue[v for v in st.values if !(v isa NirSSA) || reach_stmt[v.id]]
                        stmts[k] = NirPhiC(nv)
                    end
                end
            end
        end
    end
    cloned || return cfg, handler_at, exception_at
    # Eliminate now-unused pure folded Bool statements (e.g. Expr(:boundscheck) and not_int of it).
    local dce_changed = true
    while dce_changed
        dce_changed = false
        local used = nir_used_statements(stmts)
        for k in eachindex(stmts)
            k in used && continue
            haskey(known_pure, k) || continue
            stmts[k] isa NirNothing && continue
            stmts[k] = NirNothing()
            nothrow[k] = true
            dce_changed = true
        end
    end
    return Core.Compiler.CFG(bbs, cfg.index), handler_at, exception_at
end

# Exact dead-code elimination of unused pure type expressions left behind when Julia's optimizer folds
# `x isa Foo{<:Bar, <:Baz}` to a Bool constant but retains the dead Core._typevar / Core.apply_type
# statements because apply_type on non-Const TypeVars is not marked IR_FLAG_NOTHROW.
# Only eliminates a statement with zero SSA uses when its exact operands are compile-time constants
# (or constant-operand Core._typevar SSAs) and executing Core.apply_type on them succeeds without throwing.
@quarantine pin"julia/Compiler/src/ssair/passes.jl:2100 adce_pass!" "dead pure Core._typevar and Core.apply_type statements whose exact compile-time evaluation succeeds without throwing have zero observable effect when unused, as Julia's adce_pass! removes pure unused statements" Core.apply_type function _nir_dce_dead_type_exprs!(stmts::Vector{NirStmt}, nothrow::BitVector, at::String)::Nothing
    local mark_val!(used::BitVector, v::Union{Nothing,NirValue})::Nothing = begin
        v isa NirSSA && 1 <= v.id <= length(used) && (used[v.id] = true)
        return nothing
    end
    local mark_vals!(used::BitVector, vs::Vector{NirValue})::Nothing = begin
        for v in vs
            v isa NirSSA && 1 <= v.id <= length(used) && (used[v.id] = true)
        end
        return nothing
    end
    local collect_used()::BitVector = begin
        local u = falses(length(stmts))
        for st in stmts
            @exhaustive st::NirStmt begin
                NirCall => mark_vals!(u, st.args)
                NirInvoke => mark_vals!(u, st.args)
                NirNew => mark_vals!(u, st.args)
                NirForeignCall => mark_vals!(u, st.args)
                NirBoundscheck => mark_vals!(u, st.args)
                NirGCPreserveBegin => mark_vals!(u, st.args)
                NirGCPreserveEnd => mark_vals!(u, st.args)
                NirLeave => mark_vals!(u, st.args)
                NirPopException => mark_vals!(u, st.args)
                NirTheException => mark_vals!(u, st.args)
                NirLoopInfo => mark_vals!(u, st.args)
                NirThrowUndefIfNot => mark_vals!(u, st.args)
                NirCFunction => mark_vals!(u, st.args)
                NirInvokeModify => mark_vals!(u, st.args)
                NirGoto => nothing
                NirGotoIfNot => mark_val!(u, st.cond)
                NirReturn => mark_val!(u, st.val)
                NirUnreachable => nothing
                NirPhi => for v in st.values; mark_val!(u, v); end
                NirPi => mark_val!(u, st.val)
                NirEnter => mark_val!(u, st.scope)
                NirUpsilon => mark_val!(u, st.val)
                NirPhiC => mark_vals!(u, st.values)
                NirNothing => nothing
                NirGlobalRead => nothing
            end
        end
        return u
    end
    local callee_of(st::NirCall)::Any = begin
        isempty(st.args) && return nothing
        local f = st.args[1]
        f isa NirConst && return f.c.val
        f isa NirGlobal && nir_binding_is_constant(f.binding) && return f.binding.value
        return nothing
    end
    local const_typevar_args(st::NirStmt)::Union{Nothing,Tuple{Symbol,Any,Any}} = begin
        st isa NirCall && length(st.args) == 4 && callee_of(st) === Core._typevar || return nothing
        local a1 = nir_compile_time_operand(st.args[2], at)
        local a2 = nir_compile_time_operand(st.args[3], at)
        local a3 = nir_compile_time_operand(st.args[4], at)
        (a1 !== nothing && a2 !== nothing && a3 !== nothing) || return nothing
        local nm = something(a1); local lb = something(a2); local ub = something(a3)
        (nm isa Symbol && (lb isa Type || lb === Union{}) && ub isa Type) || return nothing
        return (nm, lb, ub)
    end
    local changed = true
    while changed
        changed = false
        local used = collect_used()
        for i in eachindex(stmts)
            used[i] && continue
            local st = stmts[i]
            st isa NirCall || continue
            local f = callee_of(st)
            if f === Core._typevar
                if const_typevar_args(st) !== nothing
                    stmts[i] = NirNothing()
                    nothrow[i] = true
                    changed = true
                end
            elseif f === Core.apply_type && length(st.args) >= 2
                local tvs = Dict{Int,TypeVar}()
                local vals = Any[]
                local ok = true
                for k in 2:length(st.args)
                    local a = st.args[k]
                    local c = nir_compile_time_operand(a, at)
                    if c !== nothing
                        push!(vals, something(c))
                    elseif a isa NirSSA && 1 <= a.id <= length(stmts)
                        if haskey(tvs, a.id)
                            push!(vals, tvs[a.id])
                        else
                            local tv_args = const_typevar_args(stmts[a.id])
                            if tv_args === nothing
                                ok = false
                                break
                            end
                            local tv = TypeVar(tv_args[1], tv_args[2], tv_args[3])
                            tvs[a.id] = tv
                            push!(vals, tv)
                        end
                    else
                        ok = false
                        break
                    end
                end
                if ok
                    local succeeds = try
                        Core.apply_type(vals...)
                        true
                    catch
                        false
                    end
                    if succeeds
                        stmts[i] = NirNothing()
                        nothrow[i] = true
                        changed = true
                    end
                end
            end
        end
    end
    return nothing
end

# an operand of Julia's optimized IR as a NirValue; an IR node where a value belongs rejects, located
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:2969 abstract_eval_special_value)" "Julia's optimized IR operands: SSAValue, Argument, GlobalRef, or a literal Julia quotes or not, the forms Julia's inference reads as values" Core.SSAValue function _nir_operand(x, bindings::NirBindings, at::String)::NirValue
    x isa Core.SSAValue && return NirSSA(x.id)
    x isa Core.Argument && return NirArgument(x.n)
    x isa GlobalRef && return NirGlobal(nir_binding!(bindings, x))
    x isa QuoteNode && return NirConst(Core.Const(x.value))
    x isa Union{Expr, Core.SlotNumber, Core.NewvarNode, Core.PhiNode, Core.PiNode, Core.GotoNode, Core.GotoIfNot,
                Core.ReturnNode, Core.EnterNode, Core.UpsilonNode, Core.PhiCNode} &&
        reject!(Unquarantined("src/julia/nir.jl: an operand of Julia's form $(typeof(x)), outside NirValue"), at)
    return NirConst(Core.Const(x))
end

"""
    _nir_static_eval(x, bindings) -> Union{Some{Any},Nothing}

The value of an operand of Julia's optimized IR known before it runs, as Julia's codegen's static_eval
(julia/src/codegen.cpp:2924) answers it: a quoted value, a constant binding's value (a GlobalRef, or a
call of getfield or getglobal on a constant module and name), a call of the builtin tuple or
apply_type whose every argument is known, applied as codegen applies it (a throw is no value), and
any other literal itself; nothing for a value computed at run time. Narrower than Julia's: an SSA value is never known (codegen's SAvalues[i].constant, the constant of an SSA value
already emitted, which the NIR, read before any emission, does not hold), nor a bare Symbol (codegen's
lookup in the method's module; optimized IR quotes a symbol) nor a static parameter (the optimizer
substitutes a known one), so a name read through one is read as computed at run time.
"""
@quarantine pin"precedent(julia: src/codegen.cpp:2924 static_eval)" "Julia's codegen reads a foreigncall's name by static_eval: a quote, a constant binding, a builtin tuple or apply_type of known values" Core.GlobalRef function _nir_static_eval(x, bindings::NirBindings)::Union{Some{Any},Nothing}
    x isa Union{Symbol, Core.SlotNumber, Core.Argument, Core.SSAValue, Core.MethodInstance} && return nothing
    x isa QuoteNode && return Some{Any}(x.value)
    local constant(ref::GlobalRef) = (local b = nir_binding!(bindings, ref); nir_binding_is_constant(b) ? Some{Any}(b.value) : nothing)
    x isa GlobalRef && return constant(x)
    x isa Expr || return Some{Any}(x)
    x.head === :call && !isempty(x.args) || return nothing
    local f = _nir_static_eval(x.args[1], bindings)
    f === nothing && return nothing
    if length(x.args) == 3 && (something(f) === getfield || something(f) === Core.getglobal)
        local m, s = _nir_static_eval(x.args[2], bindings), _nir_static_eval(x.args[3], bindings)
        m !== nothing && something(m) isa Module && s !== nothing && something(s) isa Symbol || return nothing
        return constant(GlobalRef(something(m), something(s)))
    end
    if something(f) === tuple || something(f) === Core.apply_type
        local vals = Any[]
        for a in x.args[2:end]
            local v = _nir_static_eval(a, bindings)
            v === nothing && return nothing
            push!(vals, something(v))
        end
        # a builtin, whose answer no world changes (codegen runs it in world 1). The catch is Julia's own:
        # static_eval applies the builtin under JL_TRY and answers NULL, not static, for anything it throws
        # (julia/src/codegen.cpp:3009-3013, `JL_TRY { result = jl_apply(v, n+1); } JL_CATCH { result = NULL; }`),
        # around the application alone; a name it leaves unknown rejects, located, in _nir_ccall_name
        local result = try
            something(f)(vals...)
        catch
            return nothing
        end
        return Some{Any}(result)
    end
    return nothing
end

# a foreigncall's name operand, read as Julia's codegen reads it (ccall.cpp:571 interpret_symbol_arg):
# its value when static_eval knows it (_nir_static_eval), among them Julia 1.12's `(name, library)` a
# call of Core.tuple whose library is a constant binding (base/gmp.jl's libgmp). Julia 1.13 writes the
# name as tuple syntax, Expr(:tuple, QuoteNode(:memmove)) for (:memmove,) and Expr(:tuple, QuoteNode(:sin),
# GlobalRef(M, :L)) for (:sin, L), and its codegen reads each element by the same static_eval (julia
# v1.13.1 src/ccall.cpp:682 interpret_ccall_symbol_arg: one element the name, two the name and the
# library), so the tuple's elements are read by _nir_static_eval, the one reading of a known value. A
# name static_eval does not know is computed at run time: a `(name, library)` whose library codegen
# loads when first called (lib_expr, jl_lazy_load_and_lookup), or a function pointer, each of which
# rejects, located, with Julia's reading; a name tuple of another length names no function (1.13's
# codegen reads none from it) and rejects, located
@quarantine pin"precedent(julia: src/ccall.cpp:571 interpret_symbol_arg)" "Julia's codegen reads a foreigncall's name by static_eval, a tuple when known; a library computed at run time it loads lazily, and any other name is a pointer" Core.Expr function _nir_ccall_name(x, bindings::NirBindings, at::String)::NirValue
    if x isa Expr && x.head === :tuple
        1 <= length(x.args) <= 2 ||
            reject!(Unquarantined("src/julia/nir.jl: a foreigncall name tuple of $(length(x.args)) elements, from which Julia's codegen reads no name (julia v1.13.1 src/ccall.cpp:682 interpret_ccall_symbol_arg)"), at)
        local vals = Any[_nir_static_eval(a, bindings) for a in x.args]
        vals[1] === nothing &&
            reject!(Unquarantined("src/julia/nir.jl: a foreigncall whose name is computed at run time, $(x.args[1])"), at)
        length(vals) == 2 && vals[2] === nothing &&
            reject!(Unquarantined("src/julia/nir.jl: the foreigncall $(something(vals[1])) of a library computed at run time, $(x.args[2]), which Julia's codegen loads when first called (julia v1.13.1 src/ccall.cpp:682 interpret_ccall_symbol_arg, f_lib_expr)"), at)
        return NirConst(Core.Const(Tuple(something(v) for v in vals)))
    end
    # a literal or an SSA value is the operand it is (static_eval's answer for a literal; an SSA value's
    # pointer a call through it reads at run time)
    x isa Union{Expr, GlobalRef} || return _nir_operand(x, bindings, at)
    local known = _nir_static_eval(x, bindings)
    known === nothing || return NirConst(Core.Const(something(known)))
    if x isa Expr && x.head === :call && length(x.args) == 3 && _nir_static_eval(x.args[1], bindings) == Some{Any}(tuple)
        local name = _nir_static_eval(x.args[2], bindings)
        name !== nothing && something(name) isa Union{Symbol,String} &&
            reject!(Unquarantined("src/julia/nir.jl: the foreigncall $(something(name)) of a library computed at run time, $(x.args[3]), which Julia's codegen loads when first called (julia/src/ccall.cpp:589 interpret_symbol_arg, lib_expr)"), at)
    end
    reject!(Unquarantined("src/julia/nir.jl: a foreigncall through a function pointer computed at run time, $x"), at)
end

# the binding an assignment of a global names, setglobal!(module, :name, value) by a constant module and name; nothing for any other call
@quarantine pin"julia/src/builtins.c:1380 jl_f_setglobal" "the binding a setglobal! writes, a static field dart's StaticSet names in the tree" Core.setglobal! function nir_setglobal_ref(c::NirCall)::Union{Nothing,GlobalRef}
    length(c.args) >= 4 || return nothing
    local constant(v::NirValue) = v isa NirConst ? Some(v.c.val) : v isa NirGlobal && nir_binding_is_constant(v.binding) ? Some(v.binding.value) : nothing
    constant(c.args[1]) == Some(Core.setglobal!) || return nothing
    local mod, name = constant(c.args[2]), constant(c.args[3])
    return mod !== nothing && something(mod) isa Module && name !== nothing && something(name) isa Symbol ? GlobalRef(something(mod), something(name)) : nothing
end

# a statement of Julia's optimized IR as its NirStmt kind; a form outside the census rejects, located
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3400 abstract_eval_statement_expr)" "Julia's optimized statement forms, read as they are, as Julia's inference reads each Expr head" Core.Expr function _nir_stmt(st, bindings::NirBindings, at::String)::NirStmt
    if st isa Expr
        local h = st.head
        local ops(xs) = NirValue[_nir_operand(a, bindings, at) for a in xs]
        if h === :call
            # cglobal's name is read as a foreigncall's, by static_eval (julia/src/ccall.cpp:690 emit_cglobal calls
            # interpret_symbol_arg): a `(name, library)` whose library is a constant binding is that tuple
            local c = length(st.args) >= 2 && _nir_static_eval(st.args[1], bindings) == Some{Any}(Core.Intrinsics.cglobal) ?
                NirCall(NirValue[_nir_operand(st.args[1], bindings, at); _nir_ccall_name(st.args[2], bindings, at); ops(st.args[3:end])]) :
                NirCall(ops(st.args))
            # the builtin finalizer ignores what the inliner appends to it, a flag and the finalizer's own code (julia/src/builtins.c:2078
            # jl_f_finalizer): the function and the object are the call
            length(c.args) > 3 && _nir_static_eval(st.args[1], bindings) == Some{Any}(Core.finalizer) && return NirCall(c.args[1:3])
            # a getglobal of a constant module and name is the read of the binding it names (nir_getglobal_ref):
            # a GlobalRef statement's form, so every reader of a binding meets it as one
            local ref = nir_getglobal_ref(c)
            # a global a program assigns and never reads is a static field of it too
            local assigned = nir_setglobal_ref(c)
            assigned === nothing || nir_binding!(bindings, assigned)
            return ref === nothing ? c : NirGlobalRead(nir_binding!(bindings, ref))
        end
        if h === :invoke
            local t = st.args[1]
            t isa Union{Core.MethodInstance, Core.CodeInstance} ||
                reject!(Unquarantined("src/julia/nir.jl: an invoke of a $(typeof(t)), not a MethodInstance or CodeInstance"), at)
            return NirInvoke(t, ops(st.args[2:end]))
        end
        h === :new && return NirNew(ops(st.args))
        h === :foreigncall && return NirForeignCall(NirValue[_nir_ccall_name(st.args[1], bindings, at); ops(st.args[2:end])])
        h === :boundscheck && return NirBoundscheck(ops(st.args))
        h === :gc_preserve_begin && return NirGCPreserveBegin(ops(st.args))
        h === :gc_preserve_end && return NirGCPreserveEnd(ops(st.args))
        h === :leave && return NirLeave(ops(st.args))
        h === :pop_exception && return NirPopException(ops(st.args))
        h === :the_exception && return NirTheException(ops(st.args))
        h === :loopinfo && return NirLoopInfo(ops(st.args))
        # a hint the optimizer left in place, which Julia's codegen passes over (julia/src/codegen.cpp:6180)
        h === :meta && return NirNothing()
        h === :throw_undef_if_not && return NirThrowUndefIfNot(ops(st.args))
        h === :cfunction && return NirCFunction(ops(st.args))
        if h === :invoke_modify
            local t = st.args[1]
            t isa Union{Core.MethodInstance, Core.CodeInstance} ||
                reject!(Unquarantined("src/julia/nir.jl: an invoke_modify of a $(typeof(t)), not a MethodInstance or CodeInstance"), at)
            return NirInvokeModify(t, ops(st.args[2:end]))
        end
        reject!(Unquarantined("src/julia/nir.jl: Julia's statement form Expr(:$h), outside NirStmt"), at)
    end
    st isa Core.GotoNode && return NirGoto(st.label)
    st isa Core.GotoIfNot && return NirGotoIfNot(_nir_operand(st.cond, bindings, at), st.dest)
    st isa Core.ReturnNode && return isdefined(st, :val) ? NirReturn(_nir_operand(st.val, bindings, at)) : NirUnreachable()
    st isa Core.PhiNode && return NirPhi(copy(st.edges),
        Union{Nothing, NirValue}[isassigned(st.values, k) ? _nir_operand(st.values[k], bindings, at) : nothing for k in eachindex(st.values)])
    if st isa Core.PiNode
        st.typ isa Type || reject!(Unquarantined("src/julia/nir.jl: a PiNode narrowing to $(typeof(st.typ)), not a Type"), at)
        return NirPi(_nir_operand(st.val, bindings, at), st.typ)
    end
    st isa Core.EnterNode && return NirEnter(st.catch_dest, isdefined(st, :scope) ? _nir_operand(st.scope, bindings, at) : nothing)
    st isa Core.UpsilonNode && return NirUpsilon(isdefined(st, :val) ? _nir_operand(st.val, bindings, at) : nothing)
    st isa Core.PhiCNode && return NirPhiC(NirValue[_nir_operand(v, bindings, at) for v in st.values])
    st === nothing && return NirNothing()
    st isa GlobalRef && return NirGlobalRead(nir_binding!(bindings, st))
    reject!(Unquarantined("src/julia/nir.jl: Julia's statement form $(typeof(st)), outside NirStmt"), at)
end

# a sample of each mirror's Julia form, built by Julia's own constructors: converted at load, each must
# come back as the mirror that names its form (check_mirrors, src/julia/parity.jl; A39S1)
# the converters as the mirror check calls them: a sample's GlobalRef read at the world the package loads in, the
# compiler's own check of its converters, no program's
@quarantine pin"precedent(julia: base/runtime_internals.jl:1269 get_world_counter)" "the mirror check converts a sample at the world the package loads in, the compiler's own" Base.get_world_counter _nir_operand_sample(x, at::String)::NirValue =
    _nir_operand(x, NirBindings(Base.get_world_counter()), at)
@quarantine pin"precedent(julia: base/runtime_internals.jl:1269 get_world_counter)" "the mirror check converts a sample at the world the package loads in, the compiler's own" Base.get_world_counter _nir_stmt_sample(st, at::String)::NirStmt =
    _nir_stmt(st, NirBindings(Base.get_world_counter()), at)
mirror_samples!(_nir_operand_sample, :NirValue,
    NirSSA => Core.SSAValue(1), NirArgument => Core.Argument(2), NirGlobal => GlobalRef(Base, :sin),
    NirConst => QuoteNode(1))
mirror_samples!(_nir_stmt_sample, :NirStmt,
    NirCall => Expr(:call, GlobalRef(Base, :+), Core.SSAValue(1), 1),
    NirInvoke => Expr(:invoke, Core.Compiler.specialize_method(only(methods(+, (Int, Int))), Tuple{typeof(+), Int, Int}, Core.svec()),
                      GlobalRef(Base, :+), Core.SSAValue(1), 1),
    NirNew => Expr(:new, GlobalRef(Core, :Int), 1),
    NirForeignCall => Expr(:foreigncall, QuoteNode(:jl_gc_safepoint), Nothing, Core.svec(), 0, QuoteNode(:ccall)),
    NirBoundscheck => Expr(:boundscheck, true), NirGCPreserveBegin => Expr(:gc_preserve_begin, Core.SSAValue(1)),
    NirGCPreserveEnd => Expr(:gc_preserve_end, Core.SSAValue(1)), NirLeave => Expr(:leave, Core.SSAValue(1)),
    NirPopException => Expr(:pop_exception, Core.SSAValue(1)), NirTheException => Expr(:the_exception),
    NirLoopInfo => Expr(:loopinfo), NirThrowUndefIfNot => Expr(:throw_undef_if_not, QuoteNode(:x), true),
    NirCFunction => Expr(:cfunction, Ptr{Cvoid}, QuoteNode(:f), Int, Core.svec(), QuoteNode(:ccall)),
    NirInvokeModify => Expr(:invoke_modify, Core.Compiler.specialize_method(only(methods(+, (Int, Int))), Tuple{typeof(+), Int, Int}, Core.svec()),
                            GlobalRef(Core, :modifyfield!), Core.SSAValue(1), QuoteNode(:x), GlobalRef(Base, :+), 1),
    NirGoto => Core.GotoNode(2), NirGotoIfNot => Core.GotoIfNot(Core.SSAValue(1), 3),
    NirReturn => Core.ReturnNode(Core.SSAValue(1)), NirUnreachable => Core.ReturnNode(),
    NirPhi => Core.PhiNode(Int32[1], Any[Core.SSAValue(1)]), NirPi => Core.PiNode(Core.SSAValue(1), Int),
    NirEnter => Core.EnterNode(3), NirUpsilon => Core.UpsilonNode(Core.SSAValue(1)),
    NirPhiC => Core.PhiCNode(Any[Core.SSAValue(1)]), NirNothing => nothing, NirGlobalRead => GlobalRef(Base, :sin))

# each statement's type, Julia's: its ssavaluetypes entry; a body Julia stored without them (a constant
# return, ssavaluetypes a count) has the one statement, typed by its CodeInstance's rettype
@quarantine pin"julia/Compiler/src/ssair/legacy.jl:22 inflate_ir!" "each statement's type, read from CodeInfo.ssavaluetypes, as Julia's inflate_ir! reads them; Julia differs: a body Julia stored without them is one returning statement typed by its CodeInstance's rettype, where inflate_ir! types each as Any, and any other is a located rejection" Core.CodeInfo function _nir_types(ci::Core.CodeInstance, src::Core.CodeInfo, at::String)::Vector{Type}
    local ts = src.ssavaluetypes
    if ts isa Vector
        length(ts) == length(src.code) || reject!(Internal("src/julia/nir.jl: $(length(ts)) statement types for $(length(src.code)) statements"), at)
        return Type[t isa Type ? t : reject!(Unquarantined("src/julia/nir.jl: a statement type $(typeof(t)), not a Type"), at) for t in ts]
    end
    length(src.code) == 1 && src.code[1] isa Core.ReturnNode ||
        reject!(Unquarantined("src/julia/nir.jl: a body of $(length(src.code)) statements with no statement types"), at)
    return Type[ci.rettype]
end

"""
    nir_return_type(body) -> Type

The return type Julia inferred for a function of the closed world, its CodeInstance's rettype: the one reader of
it, as Julia's compiler reads a cached result's return type in one place (cached_return_type). The translator's
typeOfReturnValue, the return statement's narrowing, a closure's function type and the closed world's classes each
read it here.
"""
@quarantine pin"julia/Compiler/src/typeinfer.jl:1016 cached_return_type" "Julia's compiler reads an inferred function's return type from its CodeInstance in one place (julia/Compiler/src/typeinfer.jl:1016 cached_return_type); a closed world's function is that CodeInstance" Core.CodeInstance nir_return_type(body::NirBody)::Type = (body.ci::Core.CodeInstance).rettype

"""
    NirWorld

The closed world in NIR, dart's Kernel `Component`: `entry`, the ClosedWorld's entry MethodInstance
(dart's Component.mainMethod), `bodies`, every function of the ClosedWorld Julia's trim verifier
accepted, in Julia's order, `world`, the ClosedWorld's world, the one its code was inferred in and
the compiled program's task runs at (julia/src/jlapi.c:316), and `bindings`, every binding its bodies name, each
read once at that world (NirBinding), `ports`, the runtime ports its foreign calls reach, the ClosedWorld's
(src/julia/subset.jl reached_runtime_ports), and `host_modules`, the ClosedWorld's caller-declared host JS
module names accepted by `nir_foreign_import`. Read as a list (iterate, index, length), never built as one.

A typestate by construction, where constructing the NIR is converting a verified world (K6.1): its one
constructor, `NirWorld(world::ClosedWorld, at)`, is the conversion itself (build_nir's text says what it
does), and it takes a `ClosedWorld`, which exists only for a program Julia's verifier accepted, so a stage
that takes a `NirWorld` (the Translator's component) is reached by such a program alone; no constructor
takes the fields, since a `Vector{NirBody}` anyone can build would reopen that road (A41-M2). `build_nir`
is its spelling.

precedent(rust: "parse, don't validate", a type with private fields whose one constructor
validates, as `str::from_utf8` returns `&str`; haskell: smart constructors). Julia's differs: an
inner constructor is a struct's only `new` site, so with no other constructor method (checked by
reflection when the package loads, check_verifying_constructor: construction_check(::Val{:NirWorld}))
any value is the NIR of a verified world; the road past it is `Expr(:new)` through `eval`, Julia's
counterpart of rust's `transmute`.
"""
@quarantine pin"precedent(dart: pkg/kernel/lib/src/ast/components.dart:12 Component)" "dart's Kernel Component, the program its TFA phase and translator read; Julia differs: it has no private constructors, so the NIR of a closed world, its bodies and the world they were inferred at (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel), is a typestate whose one constructor converts a verified world" Base.Vector struct NirWorld
    entry::Core.MethodInstance
    entries::Vector{Tuple{Core.MethodInstance,String}}
    bodies::Vector{NirBody}
    world::UInt
    bindings::NirBindings
    ports::Vector{Function}
    host_modules::Vector{String}
    libraries::Vector{CLibrary}
    layers::OverlayLayers
    exception_mode::Symbol
    ir_cache::Bool
    # each body's caller on the shortest path from an entry, found once, when a place is first named (_rejection_call_chain)
    callers::Base.RefValue{Union{Nothing,IdDict{Core.MethodInstance,Core.MethodInstance}}}
    # each Union and UnionAll the program's constants hold, by Julia's equality, as the walk of its classes met it (closed_world_classes):
    # two equal ones may hold type variables of their own, and the classes numbered are of the one met
    met_types::IdDict{Type,Type}
    # each Union, UnionAll and TypeName the program's constants hold, in the order that walk met them
    named_types::Vector{Union{Type,Core.TypeName}}
    # each DataType one of those UnionAlls equals, its variables of one type each (one_type_spelling): `Vector{Int}` where the program
    # holds `Vector{T} where Int<:T<:Int`
    respelled::Base.IdSet{DataType}
    # why each statement that ends the program could not be compiled, the ClosedWorld's own list, which code generation adds to;
    # nothing where such a statement refuses the program
    stops::Union{Nothing,Vector{String}}
    # the one constructor is the conversion of a verified world (build_nir's text says what it does): every
    # function of the ClosedWorld, each statement and operand of NIR's sums, rejecting Unquarantined a form
    # outside the census; no constructor takes the fields, so no NirWorld holds bodies no verified world gave.
    # (a private-field type whose one constructor validates, as str::from_utf8 returns &str)
    # precedent(rust: "parse, don't validate"; haskell: smart constructors)
    function NirWorld(world::ClosedWorld, at::String)
        # a queued ccallable's svec(rettype, signature) is the verifier's record, no body: its
        # specialization is a CodeInstance of the world like any other. Julia's inference lists a
        # CodeInstance a second time when its invokelatest queue (typeinfer.jl:1539-1557, its own inspected
        # set) compiles a ccallable's or a finalizer's specialization and reaches it again; its CodeInfo
        # then may be another copy of the same code (a mutable constant decompressed again). Julia's code
        # generator compiles one function per CodeInstance, from its first listing, and skips a repeat by
        # its identity (julia/src/aotcompile.cpp:814 `if (compiled_functions.count(codeinst)) continue;`);
        # two CodeInstances of one MethodInstance are two functions, each built
        local xs = Any[x for x in world.codeinfos if !(x isa Core.SimpleVector)]
        iseven(length(xs)) || reject!(Internal("src/julia/nir.jl: the closed world holds $(length(xs)) entries, not CodeInstance and CodeInfo pairs"), at)
        local bodies = NirBody[]
        # every binding the bodies name, each read once at the closed world's world
        local bindings = NirBindings(world.world)
        local entry_mis = Base.IdSet{Core.MethodInstance}(first(e) for e in world.entries)
        local seen = Base.IdSet{Core.CodeInstance}()
        for k in 1:2:length(xs)
            local ci = xs[k]; local src = xs[k + 1]
            ci isa Core.CodeInstance && src isa Core.CodeInfo ||
                reject!(Internal("src/julia/nir.jl: the closed world's entry $k is a $(typeof(ci)) and $(typeof(src)), not a CodeInstance and its CodeInfo"), at)
            ci in seen && continue
            push!(seen, ci)
            # an intrinsified member is dart's external member: its call stays in its caller's body, its own
            # body is never collected (nir_intrinsified)
            nir_intrinsified(ci.def) && !(ci.def in entry_mis) && continue
            local ir_hash = world.ir_cache ? _ir_structure_hash(src.code, src.ssaflags) : UInt64(0)
            local types = _nir_types(ci, src, at)
            local stmts, cfg, handlers = nir_code(src.code, src.ssaflags, bindings, at; ci = ci, types = types, use_cache = world.ir_cache, ir_hash = ir_hash)
            push!(bodies, NirBody(ci, stmts, types, cfg, handlers, ir_hash))
        end
        for (emi, _) in world.entries
            any(b -> b.ci.def === emi, bodies) ||
                reject!(Internal("src/julia/nir.jl: the closed world's entry $(julia_text(emi)) has no body"), at)
        end
        # Compile-time exception_mode gating (formal(dev/formal/ExceptionMode.tla) ControlNoPayload, NoneNoCatch):
        # verify with exact call-chain provenance before codegen runs.
        if world.exception_mode !== :values
            _verify_exception_mode(bodies, world.exception_mode, world.parents, at)
        end
        return new(world.entry, world.entries, bodies, bindings.world, bindings, world.ports, world.host_modules, world.libraries, world.layers, world.exception_mode, world.ir_cache,
                   Base.RefValue{Union{Nothing,IdDict{Core.MethodInstance,Core.MethodInstance}}}(nothing), IdDict{Type,Type}(), Union{Type,Core.TypeName}[], Base.IdSet{DataType}(), world.stops)
    end
end

# the bodies read as a list: iterated, indexed and counted in Julia's order
@quarantine pin"julia/base/array.jl:901 iterate" "a NirWorld's bodies read as a list, as Julia's iterate reads an Array from its first element; Julia differs: the iteration is the bodies vector's, forwarded from the world that holds it" Base.iterate Base.iterate(w::NirWorld, i::Int = 1)::Union{Nothing,Tuple{NirBody,Int}} = iterate(w.bodies, i)
@quarantine pin"julia/base/essentials.jl:11 length" "a NirWorld's bodies counted, as Julia's length counts a vector's elements; Julia differs: the count is the bodies vector's, forwarded from the world that holds it" Base.length Base.length(w::NirWorld)::Int = length(w.bodies)
@quarantine pin"julia/base/abstractarray.jl:239 eltype" "a NirWorld's element type named, NirBody, as Julia's eltype names a collection's; Julia differs: the method replaces the fallback's Any for the world's type" Base.eltype Base.eltype(::Type{NirWorld})::Type{NirBody} = NirBody
@quarantine pin"julia/base/essentials.jl:917 getindex" "a NirWorld's bodies read by position, as Julia's getindex reads an Array's element; Julia differs: the read is the bodies vector's, forwarded from the world that holds it" Base.getindex Base.getindex(w::NirWorld, i::Int)::NirBody = w.bodies[i]

"""
    LoweredPrimitive(f, arm, op, returns)

One row of the table of the functions the code generator lowers at their call (`LOWERED_PRIMITIVES`,
src/julia/lowered.jl): `f`, a function of one method (`method`); `arm`, the intrinsifier's arm that lowers
its call (src/intrinsics.jl `PRIMITIVE_ARMS`); `op`, the operation that arm lowers it to (nothing for an
arm of one operation, or dart's `(library, class, name)` of the static intrinsic it is the runtime's port
of); `returns`, its declared return type, which holds what Julia's native inference gives its body.

Each is dart's `external` member: its call the intrinsifier meets, no body of its own. Julia's native body
of one is Julia's evaluation of it, never the program's, so the closed world never infers it: the
WasmInterpreter treats its call as Julia treats a builtin's or a foreigncall's, an opaque call answered by
Julia's native inference (lib/WasmInterpreter typeinf_edge), never walked (a leaf of the closed world).

precedent(dart: pkg/dart2wasm/lib/intrinsics.dart:103 StaticIntrinsic, the enum naming each external member
the intrinsifier lowers, whose body TFA never analyses; julia: Compiler/src/abstractinterpretation.jl:1966
abstract_call_builtin, a builtin's call answered by its tfunc with no callee inferred, and :3508
abstract_eval_foreigncall, a foreigncall's by its declared type). Julia's differs: every function has a body,
so the table names each one the code generator lowers.
"""
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/intrinsics.dart:103 StaticIntrinsic)" "dart names each external member its intrinsifier lowers by a value of its StaticIntrinsic enum, the member's library, class and name; Julia answers a builtin's call by its tfunc and a foreigncall's by its declared type, never inferring a callee, where a function the code generator lowers at its call has a native body Julia would infer, so a row names the function, its arm and its declared return" Core.Method struct LoweredPrimitive
    f::Function
    method::Core.Method
    arm::Symbol
    op::Union{Symbol,Nothing,Tuple{String,Union{String,Nothing},String}}
    returns::Type
    LoweredPrimitive(f::Function, arm::Symbol, op::Union{Symbol,Nothing,Tuple{String,Union{String,Nothing},String}}, returns::Type) =
        new(f, only(methods(f)), arm, op, returns)
end

"""
    lowered_primitive(m) -> Union{LoweredPrimitive,Nothing}

The row of `LOWERED_PRIMITIVES` (src/julia/lowered.jl) whose function's one method is `m` (a Method, or a
MethodInstance's), or nothing: the one answer to whether the code generator lowers a call at its site.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:1966 abstract_call_builtin)" "Julia decides by the callee whether a call is a builtin's, answered without a body; the table decides whether a method is one the code generator lowers" Core.Method function lowered_primitive(m::Core.Method)::Union{LoweredPrimitive,Nothing}
    for p in LOWERED_PRIMITIVES
        p.method === m && return p
    end
    return nothing
end
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:1966 abstract_call_builtin)" "Julia decides by the callee whether a call is a builtin's; a MethodInstance's is its method's" Core.MethodInstance lowered_primitive(mi::Core.MethodInstance)::Union{LoweredPrimitive,Nothing} =
    mi.def isa Core.Method ? lowered_primitive(mi.def) : nothing

"""
    nir_intrinsified(mi) -> Bool

Whether `mi` is a member the code generator's intrinsifier lowers at its call: a row of the table of them
(`lowered_primitive`), dart's `external` member, whose call the intrinsifier meets and which has no body
of its own. The closed world never infers its body (a leaf, lib/WasmInterpreter), so its NIR never
collects one; a call the intrinsifier then declines finds no body and rejects, located (nir_body_of).

precedent(dart: an external member, which TFA records at its call and compiles no body for; LLVM: an
intrinsic declaration, a call with no definition). Julia's differs: every callee Julia infers has a
body, so the table names the ones the intrinsifier lowers.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:1966 abstract_call_builtin)" "an intrinsified member has no body of its own, as dart's external member: its call is recorded, its body never collected" Core.MethodInstance nir_intrinsified(mi::Core.MethodInstance)::Bool =
    lowered_primitive(mi) !== nothing

"""
    build_nir(world::ClosedWorld, at::String) -> NirWorld

Every function of the closed world Julia's trim verifier accepted, in NIR, in Julia's order, but a
member the intrinsifier lowers at its call, whose body is never collected (nir_intrinsified): each
statement its kind of `NirStmt`, each operand of `NirValue`, each type Julia's. A form outside the
census rejects with `Unquarantined`, located at the compile `at` names.

formal(dev/formal/NirHandoff.tla) RejectsOnlyGaps, OneBodyPerCI, Aligned: a record no body, one body per CodeInstance, each statement at its position
formal(dev/formal/FirstListing.tla) EveryCIBuilt, FirstWins, OneBody: a body per CodeInstance from its first listing, a repeat skipped by identity

NirWorld's one constructor is this conversion; build_nir is its spelling.
"""
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the closed world Julia inferred comes as CodeInstance and CodeInfo pairs at one world, as julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel returns them, read once" WasmTarget.NirWorld function build_nir(world::ClosedWorld, at::String)::NirWorld
    return NirWorld(world, at)
end

# the typestate's assertion, run when the package loads: NirWorld has one constructor method, in this file, the
# conversion of a verified world, taking the ClosedWorld and the compile's location and never the fields (K6.1, L220)
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the typestate's assertion, run when the package loads: the NIR is made from the closed world Julia inferred and verified alone, its CodeInstance and CodeInfo pairs as julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel returns them" Base.Val construction_check(::Val{:NirWorld})::Int =
    check_verifying_constructor(NirWorld, @__FILE__, Tuple{ClosedWorld,String})

# the two closed sums' assertions, run when the package loads
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the operand sum NirValue's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:NirValue})::Int = check_sum_matched(@__MODULE__, :NirValue)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the statement sum NirStmt's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:NirStmt})::Int = check_sum_matched(@__MODULE__, :NirStmt)

# ---- what the code generator reads from a body (code_generator.jl), Julia's answers ----------------
"""
    TreeNode_no_offset

A NIR statement's file offset: dart's Kernel `TreeNode.noOffset` (-1), the offset of a node with no
position, which stops the source mapping; NIR carries no statement position until it reads Julia's
debuginfo.
"""
@quarantine pin"pkg/kernel/lib/src/ast/misc.dart:61 TreeNode.noOffset" "a node with no position, offset -1, as dart's Kernel TreeNode.noOffset, which stops the source mapping; Julia differs: a NIR statement carries no position until NIR reads Julia's debuginfo" Core.Int const TreeNode_no_offset = Int(-1)

# ---- where a statement was written: the one reader of Julia's debuginfo (C1, K1.6) -----------------------------------
"""
    nir_statement_frames(ci, k, parents) -> Vector{StackFrame}

Where statement `k` of the CodeInstance `ci` was written: Julia's own stack frames for it, read from its debuginfo by
Julia's trim verifier (julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes), the statement's inline chain
innermost first, each inlined frame marked, the method's own last, then each caller `parents` maps `ci` to, as a
rejection's stack trace carries them. The one reader of where a statement was written in WasmTarget (C1, K1.6): a
rejection's frames (src/julia/subset.jl _trim_error), a fatal's statement location (src/intrinsics.jl
generate_static_intrinsic(::Val{:statement_location})) and an inline JS site's frame (src/julia/runtime/rtutils.jl
nir_statement_frame) each read it here, and no other method of WasmTarget reads Julia's debuginfo
(LOCATION_READERS, checked when the package loads).

precedent(rust: rustc's `SourceMap`, the one owner of span-to-location lookups every diagnostic asks). Julia differs:
its debuginfo is a public field of every CodeInstance and CodeInfo, readable from any method, so the load reads every
WasmTarget method's lowered code for a second reader.
"""
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "where a statement was written is Julia's answer from its debuginfo, the frames its trim verifier builds for a statement (julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes), read in one place" Core.Compiler.TrimVerifier.verify_create_stackframes function nir_statement_frames(ci::Core.CodeInstance, k::Int, parents::Core.Compiler.TrimVerifier.ParentMap)::Vector{Base.StackTraces.StackFrame}
    return Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, parents)
end

"""
    LOCATION_READERS

Every reader of where a statement was written, by what it reads (C1, K1.6): Julia's functions over a debuginfo, and
the fields that hold one (`debuginfo`, `codelocs`, `linetable`), each => the WasmTarget functions whose methods read
it, exactly. Julia's trim verifier's frames are read by `nir_statement_frames` alone; `inflate_owned_ir!` hands a body's
debuginfo back to Julia's inliner with its owner and reads no location from it; every other row has no reader.
A method that reads a row's callee or field and is not its row's is a second reader, and a row's reader that no
longer reads it is a stale row; both refuse the load (`construction_check(::Val{:one_location_reader})`): the table
is exact, never a floor (D20).
"""
@quarantine pin"julia/Compiler/src/ssair/show.jl:405 buildLineInfoNode" "Julia's readers of a statement's debuginfo (julia/Compiler/src/ssair/show.jl:405 buildLineInfoNode, :382 append_scopes!, julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes), each named with the one WasmTarget function that may call it" Base.IRShow.buildLineInfoNode const LOCATION_READERS = (
    Core.Compiler.TrimVerifier.verify_create_stackframes => (nir_statement_frames,),
    Core.Compiler.TrimVerifier.verify_print_stmt => (),
    Core.Compiler.TrimVerifier.verify_print_error => (),
    Base.IRShow.buildLineInfoNode => (),
    Base.IRShow.append_scopes! => (),
    Base.IRShow.debuginfo_file1 => (),
    Base.IRShow.debuginfo_firstline => (),
    Base.IRShow.DILineInfoPrinter => (),
    Core.Compiler.getdebugidx => (),
    :debuginfo => (inflate_owned_ir!,),
    :codelocs => (),
    :linetable => (),
)

"""
    one_location_reader_faults(root, table, reflection = (parity.jl, construction.jl)) -> Vector{String}

The faults of `table` (`LOCATION_READERS`'s form) over the methods of `root`, read in each method's lowered code: a
method that calls one of the table's functions (a keyword call through Core.kwcall too), or reads one of its fields by
`getproperty` or `getfield` of a literal name on a value that is no module, and is no method of that row's readers (a
second reader); a method outside `reflection` whose code escapes lowered inspection (`@generated`, `eval`, `include`,
`include_string`, or a module lookup by a computed name via `_code_escapes`); and a row's reader none of whose methods
reads it (a stale row).
"""
@quarantine pin"julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!" "every method's code read for its reads of a statement's debuginfo, as Julia's trim verifier reads each code instance for the calls it cannot resolve (julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!); Julia differs: Julia has no module privacy, so WasmTarget's own lowered code is read when the package loads" Base.uncompressed_ast function one_location_reader_faults(root::Module, table::Tuple, reflection::Tuple = (joinpath(@__DIR__, "parity.jl"), joinpath(@__DIR__, "construction.jl")))::Vector{String}
    local out = String[]
    local found = IdDict{Union{Function,Symbol},Vector{Method}}(first(r) => Method[] for r in table)
    Base.visit(Core.methodtable) do m
        (m isa Method && _within(m.module, root)) || return
        local in_reflection = any(f -> normpath(string(m.file)) == normpath(f), reflection)
        if Base.hasgenerator(m)
            in_reflection || push!(out, "@generated $(m.name) ($(m.file):$(m.line)) escapes lowered inspection")
            return
        end
        isdefined(m, :source) || return
        local code = Base.uncompressed_ast(m).code
        !in_reflection && _code_escapes(code) &&
            push!(out, "$(m.name) ($(m.file):$(m.line)) escapes lowered inspection (eval, include, or dynamic module lookup)")
        local walk(x) = begin
            local b = _binding(code, x)
            b isa Function && haskey(found, b) && (m in found[b] || push!(found[b], m))
            if x isa Expr
                if x.head === :call && length(x.args) >= 3 && x.args[3] isa QuoteNode &&
                   x.args[3].value isa Symbol && haskey(found, x.args[3].value) && !(_binding(code, x.args[2]) isa Module)
                    local f = _binding(code, x.args[1])
                    if f === getproperty || f === getfield
                        local key = x.args[3].value
                        m in found[key] || push!(found[key], m)
                    end
                end
                foreach(walk, x.args)
            end
        end
        foreach(walk, code)
    end
    for (key, readers) in table
        local what = key isa Symbol ? "the field $key" : string(parentmodule(key), ".", nameof(key))
        local allowed = Method[m for r in readers for m in methods(r)]
        for m in found[key]
            m in allowed || push!(out, "$(m.name) ($(m.file):$(m.line)) reads $what, whose one reader is $(isempty(readers) ? "none" : join(map(nameof, readers), ", "))")
        end
        for r in readers
            any(m -> m in found[key], methods(r)) || push!(out, "$what's row names $(nameof(r)), which does not read it")
        end
    end
    return out
end

# the one location reader's assertion, run when the package loads (src/WasmTarget.jl calls it once every definition exists)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the one location reader's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val function construction_check(::Val{:one_location_reader})::Int
    local out = one_location_reader_faults(@__MODULE__, LOCATION_READERS)
    isempty(out) || throw(ConstructionViolation("one_location_reader", join(out, "; ")))
    return 0
end

"""
    nir_used_statements(stmts) -> BitSet

The statements of a body, `stmts`, whose value some operand reads, by SSAValue: Julia's SSA form names
a value where dart's Kernel nests it in its one use, so the code generator declares a used statement's
value as a variable and translates an unused one as an expression statement, and the registers
FixIrreducibleControlFlow's addImplicitDefs defines are those with a use.
"""
@quarantine pin"precedent(julia: Compiler/src/ssair/ir.jl:668 scan_ssa_use!)" "Julia's SSA form names a statement's value by SSAValue, its uses the SSAValues each statement reads, as Julia's compiler collects them; dart's Kernel nests an expression in its use" Base.BitSet function nir_used_statements(stmts::Vector{NirStmt})::BitSet
    local used = BitSet()
    local use!(v) = v isa NirSSA && push!(used, v.id)
    for st in stmts
        if st isa Union{NirCall, NirInvoke, NirNew, NirForeignCall, NirBoundscheck, NirGCPreserveBegin, NirGCPreserveEnd,
                        NirLeave, NirPopException, NirTheException, NirLoopInfo, NirThrowUndefIfNot, NirCFunction, NirInvokeModify}
            foreach(use!, st.args)
        elseif st isa NirGotoIfNot
            use!(st.cond)
        elseif st isa NirReturn
            use!(st.val)
        elseif st isa NirPhi
            foreach(use!, st.values)
        elseif st isa NirPi
            use!(st.val)
        elseif st isa NirEnter
            use!(st.scope)
        elseif st isa NirUpsilon
            use!(st.val)
        elseif st isa NirPhiC
            foreach(use!, st.values)
        end
    end
    return used
end

"""
    NirVarargPacking

How a varargs method's trailing arguments reach its body, which always sees them as one tuple, its
argument `first` (the method's `nargs`), of type `packed` (Julia's own, Core.Compiler's
va_process_argtypes over the specialization). `at_entry`: the specialization fixes the argument count
(specTypes ends in no Vararg), so Julia's codegen passes each argument as a parameter of its own
(specsig) and the callee packs the trailing ones into the tuple at entry; otherwise (a trailing
Vararg, the count open) Julia passes the arguments in one array the callee packs from (jlcall), and a
wasm function, of a fixed arity, takes the tuple itself, which the caller packs.

precedent(julia: codegen.cpp's specsig, which passes a count-specialized varargs call's arguments one
by one and builds the vararg tuple in the callee, and its jlcall ABI for an open count). dart has no
varargs.
"""
@quarantine pin"julia/src/codegen.cpp:2792 uses_specsig" "Julia passes a varargs method's trailing arguments as one tuple its body reads, packed at entry by a specialized signature or from the call's arguments otherwise (julia/src/codegen.cpp:2792 uses_specsig)" Core.Type struct NirVarargPacking
    first::Int
    packed::Type
    at_entry::Bool
end

"""
    nir_vararg_packing(mi) -> Union{NirVarargPacking,Nothing}

The packing of `mi`'s trailing arguments (NirVarargPacking), or nothing for a method with no varargs.
"""
@quarantine pin"julia/src/codegen.cpp:2792 uses_specsig" "Julia's inference packs a varargs method's trailing argument types into one tuple type, va_process_argtypes, and its codegen packs at entry where the count is bound (julia/src/codegen.cpp:2792 uses_specsig)" Core.Compiler.va_process_argtypes function nir_vararg_packing(mi::Core.MethodInstance)::Union{NirVarargPacking,Nothing}
    local m = mi.def
    m isa Method && m.isva || return nothing
    local argtypes = Core.Compiler.va_process_argtypes(Core.Compiler.fallback_lattice,
        Core.Compiler.most_general_argtypes(m, mi.specTypes), UInt(m.nargs), true)
    local packed = Core.Compiler.widenconst(argtypes[m.nargs])
    local ps = Base.unwrap_unionall(mi.specTypes).parameters
    return NirVarargPacking(Int(m.nargs), packed, !(last(ps) isa Core.TypeofVararg))
end

"""
    nir_vararg_call_tuple(body, node) -> Union{Type,Nothing}

The tuple an invoke of a varargs specialization of an open count packs from its trailing operands
(NirVarargPacking): the tuple of their inferred types, the type Julia's jl_f_tuple gives the tuple of
those values (julia/src/codegen.cpp:2792 uses_specsig sends such a call through the argument array
it packs from); nothing for any other invoke.
"""
@quarantine pin"julia/src/codegen.cpp:2792 uses_specsig" "Julia packs an open count's trailing arguments into the tuple of their values' types, jl_f_tuple over the call's arguments (julia/src/codegen.cpp:2792 uses_specsig)" Core.Tuple function nir_vararg_call_tuple(body::NirBody, node::NirInvoke)::Union{Type,Nothing}
    local va = nir_vararg_packing(nir_invoke_target(node))
    (va === nothing || va.at_entry) && return nothing
    return Tuple{(nir_value_type(body, a) for a in node.args[va.first:end])...}
end

"""
    nir_parameter_types(mi) -> Vector{Type}

The types of the parameters `mi`'s function takes, the callee's first: its specialization's argument
types, each its own parameter (a varargs specialization of a fixed count among them, which packs at
entry), but for a varargs specialization of an open count, whose trailing arguments are one parameter,
the packed tuple (NirVarargPacking).
"""
@quarantine pin"julia/src/codegen.cpp:2792 uses_specsig" "a function's parameters are its specialization's argument types, a varargs tail of open count one packed tuple, as Julia's codegen passes each argument of a specialized signature (julia/src/codegen.cpp:2792 uses_specsig)" Core.MethodInstance function nir_parameter_types(mi::Core.MethodInstance)::Vector{Type}
    local ps = Type[p for p in Base.unwrap_unionall(mi.specTypes).parameters if !(p isa Core.TypeofVararg)]
    local va = nir_vararg_packing(mi)
    (va === nothing || va.at_entry) && return ps
    return Type[ps[1:va.first-1]..., va.packed]
end

# the callee of a body, its argument 1, where its type alone says which value it is: a singleton's instance, a Type{T}'s T
@quarantine pin"julia/Compiler/src/typeutils.jl:9 isconstType" "a function or a type called is a value its own type names, which no body takes as a parameter" Core.Compiler.isconstType function nir_known_callee(mi::Core.MethodInstance)::Union{NirConst,Nothing}
    local T = nir_argument_type(mi, NirArgument(1))
    return Base.issingletontype(T) ? NirConst(Core.Const(T.instance)) : Core.Compiler.isconstType(T) ? NirConst(Core.Const(T.parameters[1])) : nothing
end

"""
    nir_argument_type(mi, a) -> Type

The type of argument `a` of `mi`'s body: its MethodInstance's signature, the type Julia specialized it
for (`Argument(1)` the callee itself), a varargs method's last argument the packed tuple
(NirVarargPacking).
"""
@quarantine pin"julia/Compiler/src/inferenceresult.jl:146 most_general_argtypes" "an argument's type, its MethodInstance's specialization, as Julia's most_general_argtypes reads each argument's type from specTypes; Julia differs: a varargs method's last argument is the packed tuple, and an argument outside the signature is a located rejection" Core.MethodInstance function nir_argument_type(mi::Core.MethodInstance, a::NirArgument)::Type
    local va = nir_vararg_packing(mi)
    va === nothing || a.n != va.first || return va.packed
    local ps = Base.unwrap_unionall(mi.specTypes).parameters
    1 <= a.n <= (va === nothing ? length(ps) : va.first - 1) && ps[a.n] isa Type && !(ps[a.n] isa Core.TypeofVararg) ||
        reject!(Unquarantined("src/julia/nir.jl: argument $(a.n) of $(rejection_text(mi)), outside its signature $(julia_text(mi.specTypes))"), rejection_text(mi))
    return ps[a.n]
end

"""
    nir_carries_data(T) -> Bool

Whether a value of type `T` exists at run time, so a callee of that type is a parameter, dart's `this`:
Julia's codegen passes no value for a singleton type (a function's type, `isdefined(T, :instance)`) nor for
`Type{X}` with `X` free of type variables, the type of one type object (a constructor's callee), which it
treats as a constant (`Core.Compiler.isconstType`). The one source every receiver test reads.
"""
@quarantine pin"julia/Compiler/src/typeutils.jl:9 isconstType" "whether a value exists at run time, as Julia's codegen passes no value for a singleton type nor for a constant Type{X}, which isconstType tests; Julia differs: dart's receiver is always passed, so the one test every receiver reads decides whether a callee is a parameter" Core.Compiler.isconstType nir_carries_data(@nospecialize(T))::Bool =
    !(Base.issingletontype(T) || Core.Compiler.isconstType(T))

@quarantine pin"precedent(julia: base/runtime_internals.jl:421 isconst)" "Base.isconst(::Module, ::Symbol) is this ccall (base/runtime_internals.jl:421), called here so no generic dispatch runs in the program's world" Base.Cint _binding_is_const(m::Module, s::Symbol)::Bool =
    ccall(:jl_is_const, Cint, (Any, Any), m, s) != 0
@quarantine pin"precedent(julia: base/runtime_internals.jl:181 isdeprecated)" "Base.isdeprecated(::Module, ::Symbol) is this ccall (base/runtime_internals.jl:181), called here so no generic dispatch runs in the program's world" Base.Cint _binding_is_deprecated(m::Module, s::Symbol)::Bool =
    ccall(:jl_is_binding_deprecated, Cint, (Any, Any), m, s) != 0

"""
    nir_binding!(bindings, ref) -> NirBinding

The binding `ref` at `bindings`' world: read the first time a conversion to NIR meets it (NirBinding's one constructor), the same
NirBinding every later time.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)" "a binding's facts are read once per world, as Julia's inference resolves a GlobalRef's binding partition once at its world" Base.get! function nir_binding!(bindings::NirBindings, ref::GlobalRef)::NirBinding
    local r = nir_owner_ref(bindings.world, ref)
    return get!(() -> NirBinding(bindings.world, r), bindings.table, r)
end

# the global a module's name stands for: its own, or another module's that it imports, under that one's name or another (`using ..A: x as y`),
# followed to its owner as Julia's inference follows it. One global is one static field, whichever module names it, so what one assigns
# another reads (an UndefVarError of it names the owner). A constant stays the binding named: its value is the same
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:3617 walk_binding_partition" "the binding that holds an imported global's value, by Julia's own walk of the partitions, without the worlds it is valid in" Base.binding_kind function nir_owner_ref(world::UInt, ref::GlobalRef)::GlobalRef
    local read = nir_stream_ref(ref)
    local owner = convert(Core.Binding, read)
    local partition = Base.lookup_binding_partition(world, owner)
    while Base.is_some_binding_imported(Base.binding_kind(partition))
        owner = Base.partition_restriction(partition)::Core.Binding
        partition = Base.lookup_binding_partition(world, owner)
    end
    return Base.binding_kind(partition) in (Base.PARTITION_KIND_GLOBAL, Base.PARTITION_KIND_DECLARED) ? nir_stream_ref(owner.globalref) : read
end

"""
    nir_binding(world, ref) -> NirBinding

The binding `ref` as the closed world `world` read it, for a reader that holds the binding's name alone (a static
field, dart's Field reference: globals.dart, the static field initializer, typeOfField), never a world. A binding no
body of `world` names is WasmTarget's own defect, an Internal rejection located at it.
"""
@quarantine pin"precedent(julia: base/runtime_internals.jl:241 convert)" "a static field is named by its binding alone, dart's Field reference, whose facts its closed world read once and keeps by the name, as Julia finds the binding a GlobalRef names" Base.get function nir_binding(world::NirWorld, ref::GlobalRef)::NirBinding
    local b = get(world.bindings.table, nir_owner_ref(world.world, ref), nothing)
    b === nothing && reject!(Internal("src/julia/nir.jl nir_binding: the binding $ref, which no body of the closed world names"), "the binding $ref")
    return b
end

"""
    nir_binding_is_constant(binding) -> Bool

Whether the module binding is defined and constant at the program's world, so a read of it is its one value: Julia's
`isdefinedglobal` and `isconst` there (NirBinding). The one test of a binding's constancy, which the operand's type
(nir_value_type), the callee's value and globals.dart's constant initializer each read.
"""
@quarantine pin"precedent(julia: base/runtime_internals.jl:421 isconst)" "a binding is constant when Julia defines it const, at the program's world (NirBinding)" Core.Bool nir_binding_is_constant(binding::NirBinding)::Bool =
    binding.defined && binding.constant

"""
    runtime_module(m) -> Bool

Whether the module `m` is the runtime's: its parentmodule chain reaches Core or Base, whose
`__init__` set up the host process (stdio, the depot and load paths, the logger; base/Base.jl:368 at
Julia v1.12.7), the setup dart's embedder does outside the compiled program (dev/MODULE_INIT.md).
"""
@quarantine pin"julia/base/Base.jl:368 __init__" "a module of the runtime, its parent chain reaching Core or Base, whose __init__ sets up the host process; Julia differs: dart's runtime is set up by its embedder outside the compiled program, so a module of Core or Base is the host's" Base.parentmodule function runtime_module(m::Module)::Bool
    while !(m === Core || m === Base)
        local p = parentmodule(m)
        p === m && return false
        m = p
    end
    return true
end

"""
    nir_binding_value(binding, at) -> NirConst

The value a binding starts the program with, the one source: its value in this session at the program's world (NirBinding), which has
run every module's `__init__` (src/toplevel.c:215-240 when a definition finishes, base/loading.jl:1443
when a package loads, at Julia v1.12.7), juliac's heap after its startup has run them, so WasmTarget
compiles no `__init__` (dev/MODULE_INIT.md). A binding of a runtime module (`runtime_module`) that no
const holds is host state: one a runtime initializer's closed world touches (stdout, the logger), and
every other, since that closed world holds dynamic calls whose callees it does not follow, any of which
may set it (A77S1); a const object an initializer passes to a call Julia infers may write, directly or
through a field read, a PiNode or a PhiNode (DEPOT_PATH), or to any dynamic call, is host state too
(runtime_init_bindings, Julia's trim over juliac's init list and its effects analysis): each a located
rejection naming that `__init__`. A const free of mutation (a type, Sys.WORD_SIZE) is Julia's own value.
Every other binding, a const table such as base36digits among them, starts at its session value, as a
juliac image holds it.
"""
@quarantine pin"julia/src/init.c:563 _finish_jl_init_" "a binding starts at its session value, past every __init__, which julia/src/init.c:563 _finish_jl_init_ runs at a juliac executable's startup; a value an __init__ derived from the host (a dlopen handle, a time, Random's seed) is baked at compile time, where juliac computes it at startup (dev/MODULE_INIT.md)" Base.ismutationfree function nir_binding_value(binding::NirBinding, at::String)::NirConst
    local ref = binding.ref
    binding.defined ||
        reject!(Unquarantined("src/julia/nir.jl nir_binding_value: the binding $ref has no value, whose read Julia answers with an UndefVarError"), at)
    local value = binding.value
    local constant = binding.constant
    # a const of the runtime free of mutation (a type, Sys.WORD_SIZE) is Julia's own value, whatever reads it
    if runtime_module(ref.mod) && !(constant && Base.ismutationfree(typeof(value)))
        local host = runtime_init_bindings(binding.world)   # the program's world, the binding's
        # (a) a binding no const holds is what the runtime's initializer left in it; (b) a const object
        # is host state where an initializer passes it to a call Julia infers may write
        local init = constant ? get(host.mutated, ref, nothing) : get(host.touched, ref, nothing)
        init === nothing ||
            reject!(Unquarantined("src/julia/nir.jl nir_binding_value: the binding $ref, host state $(parentmodule(init)).__init__ (the runtime's) $(constant ? "mutates" : "sets or reads")"), at)
        # (a) untouched by the closed world, yet no binding is proved untouched while it holds dynamic
        # calls, whose callees juliac's verifier would enumerate (typeinfer.jl:1567 verify_typeinf_trim)
        local dynamic = filter(p -> last(p) > 0, host.dynamic)
        constant || isempty(dynamic) ||
            reject!(Unquarantined("src/julia/nir.jl nir_binding_value: the binding $ref, which no const holds, unproved host state: the runtime's initializers' closed world holds dynamic calls whose callees may set it ($(join(("$(parentmodule(f)).__init__ $n" for (f, n) in dynamic), ", ")))"), at)
    end
    return NirConst(Core.Const(value))
end

"""
    nir_binding_initializer(binding, at) -> Vector{Any}

The constants a binding's lazy initializer instantiates (src/code_generator.jl
StaticFieldInitializerCodeGenerator), the one list of them, which the class meet of a binding read as a
statement (src/julia/classes.jl) reads too: its session value (nir_binding_value) where it has one; for a
binding declared with no value (`global x::T`), the name and the module of the UndefVarError its read
raises before any write (julia/src/codegen.cpp:5587 emit_checked_var, julia/src/cgutils.cpp:1596
undef_var_error_ifnot, the runtime's jl_undefined_var_error), in that order.
"""
@quarantine pin"julia/src/cgutils.cpp:1596 undef_var_error_ifnot" "a binding with no value is read as Julia's codegen reads it, raising UndefVarError of the GlobalRef's name in its module (julia/src/cgutils.cpp:1596 undef_var_error_ifnot); its initializer instantiates those two" Core.GlobalRef function nir_binding_initializer(binding::NirBinding, at::String)::Vector{Any}
    binding.defined && return Any[nir_binding_value(binding, at).c.val]
    local ref::GlobalRef = binding.ref
    return Any[ref.name, ref.mod]
end

# One analysis of the runtime's initializers (runtime_init_bindings: the bindings they touch, the const objects among
# them they pass to a call that may write, each with the first initializer whose closed world does so) and what Julia
# says it rests on: the world it was inferred at, the initializers that world holds, every CodeInstance their closed
# worlds were inferred from, and every binding the analysis read with its partition at that world (spec v13 R8)
@quarantine pin"precedent(julia: src/julia.h:494 jl_code_instance_t)" "an inference result is Julia's to reuse at a world inside its CodeInstance's [min_world, max_world] (src/gf.c:3150 _jl_rettype_inferred), which a method that invalidates it narrows (base/invalidation.jl:81), and a binding read is the same at a world inside its partition (base/runtime_internals.jl:233 lookup_binding_partition); Julia keeps one result a MethodInstance, this one a whole analysis, valid where every CodeInstance and binding partition it rests on is" Core.CodeInstance struct RuntimeInitAnalysis
    world::UInt
    inits::Vector{Function}
    cis::Vector{Core.CodeInstance}
    bindings::Vector{Pair{GlobalRef,Core.BindingPartition}}
    result::@NamedTuple{touched::IdDict{GlobalRef,Function}, mutated::IdDict{GlobalRef,Function}, dynamic::Vector{Pair{Function,Int}}}
end
# every analysis this process made, the oldest first: one is reused at a world while it holds there (_analysis_holds),
# so a process compiling at many worlds (a unit's labels each at its own) recomputes only when a method or a binding a
# unit added invalidated what it rests on
@quarantine pin"precedent(julia: src/gf.c:3150 _jl_rettype_inferred)" "Julia's code cache keeps each inference result with its world range and serves it at a world inside it" Base.Vector const _RUNTIME_INIT_ANALYSES = Vector{RuntimeInitAnalysis}()
# each world's answer, once found (spec v14 V7): exact, since whether an analysis holds at a world that exists never
# changes (an invalidation narrows a CodeInstance's max_world to the invalidating world less one, at or above every
# world that exists then, base/invalidation.jl:81; a later binding partition starts past every existing world), and
# the runtime's module tree a world holds is Base's and Core's, which no program changes; so the walk of that tree and
# the search of the analyses run once a world, not once a call
@quarantine pin"precedent(julia: src/gf.c:3150 _jl_rettype_inferred)" "Julia's code cache serves a world the result it found for it, its range fixed for every world that exists" Base.Dict const _RUNTIME_INIT_AT = Dict{UInt,RuntimeInitAnalysis}()

"""
    _analysis_holds(a, world, inits) -> Bool

Julia's own answer to whether analysis `a` holds at `world`: the initializers `world` holds are `a`'s, every
CodeInstance `a` was inferred from serves `world` (`world in Core.Compiler.world_range(ci)`, Compiler/src/
abstractinterpretation.jl:3596, the range Julia's code cache serves a CodeInstance in, src/gf.c:3150
_jl_rettype_inferred: `min_world <= world <= max_world`; a method that invalidates it narrows its max_world,
base/invalidation.jl:81), and every binding `a` read is at `world` in the partition it read where `a` was inferred
(base/runtime_internals.jl:233 lookup_binding_partition finds a binding's partition by the same range: src/julia.h:771
jl_binding_partition_t's min_world and max_world, which a later partition of the binding narrows).
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3596 world_range)" "an inference result is reused at a world inside its CodeInstance's world range, Julia's own validity, and a binding read at a world inside its partition" Core.Compiler.world_range function _analysis_holds(a::RuntimeInitAnalysis, world::UInt, inits::Vector{Function})::Bool
    length(a.inits) == length(inits) && all(i -> a.inits[i] === inits[i], eachindex(inits)) || return false
    all(ci -> world in Core.Compiler.world_range(ci), a.cis) || return false
    # (a partition serves the worlds of its range, src/julia.h:771; a later one for the binding narrows its max_world)
    return all(p -> p.second.min_world <= world <= p.second.max_world, a.bindings)
end

"""
    runtime_init_bindings(world) -> (; touched, mutated)

The bindings the runtime's module initializers touch (runtime_initializers: Base.__init__ and its
submodules'), each mapped to the first initializer whose closed world does so: the closed world Julia's
own trim infers for an entrypoint (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel, as juliac
makes each module of the init list one, julia/src/precompile.c:98 jl_write_compiler_output), unverified
(TRIM_NO: Base's initializers are trimmed only once juliac stubs their host setup). `touched`: every
GlobalRef its statements name. `mutated`: each one whose value an initializer passes, directly or through
SSA values (the binding read, a field read of it, a PiNode or a PhiNode of one), to a call Julia's effects
analysis does not infer effect_free (julia/Compiler/src/effects.jl:119 Effects, the callee's ipo effects; a
builtin's or an intrinsic's by Julia's own builtin_effects and intrinsic_effects; a call Julia did not
resolve, a dynamic call, counted as one that may write). `dynamic`: each initializer's count of dynamic
calls (a call of no builtin, Julia's dispatch at run time, or a special builtin calling another function),
whose callees the closed world does not hold (compile! follows `:invoke` edges, typeinfer.jl:1451).
A juliac executable starts from the heap before any __init__ (julia/src/toplevel.c defers them, the image
saved by jl_write_compiler_output) and runs them at startup (julia/src/init.c:563 _finish_jl_init_), so a
binding no initializer sets, and a const object none mutates, holds the same value in the image, after
startup and in this session. Inferred at `world`, the compile's program world (as juliac infers them in the
program's world), by the ClosedWorld made at that world (`runtime_init_analysis!`, which its one constructor calls,
src/julia/subset.jl: the one place a program's inference runs, K1.1), and read here; a world no ClosedWorld was made
at has none, WasmTarget's own defect, an Internal rejection.
"""
@quarantine pin"julia/src/precompile.c:98 jl_write_compiler_output" "the runtime initializers' closed worlds, inferred as juliac's trim infers the init list's entrypoints (julia/src/precompile.c:98 jl_write_compiler_output) by the ClosedWorld made at the world, read here" Core.GlobalRef function runtime_init_bindings(world::UInt)::@NamedTuple{touched::IdDict{GlobalRef,Function}, mutated::IdDict{GlobalRef,Function}, dynamic::Vector{Pair{Function,Int}}}
    # the analysis the ClosedWorld at `world` made (runtime_init_analysis!), read: no inference runs here (K1.1)
    local a = get(_RUNTIME_INIT_AT, world, nothing)
    a === nothing && reject!(Internal("src/julia/nir.jl runtime_init_bindings: no ClosedWorld was made at world $world, whose constructor analyses the runtime's initializers"), "runtime_init_bindings")
    return a.result
end

"""
    runtime_init_analysis!(world) -> RuntimeInitAnalysis

The runtime's initializers' analysis at `world` (`runtime_init_bindings` reads its result): the one an earlier world
made while Julia says it holds at `world` (_analysis_holds: every CodeInstance it rests on serves that world, every
binding it read has the same partition), else made now (init_world_bindings) and kept, so a process recomputes it only
after a method or a binding invalidated it; measured 5.5 G of instructions cold, about 3 G recomputed in a warm
process. Called by `ClosedWorld`'s one constructor alone (src/julia/subset.jl), the one place a program's inference
runs (K1.1), checked when the package loads (construction_check(::Val{:one_inference})).

precedent(rust: rustc's query system, each query one provider in `Providers`, memoised). Julia differs: Core.Compiler is
callable from any method, so the load reads WasmTarget's lowered code for every caller of Julia's inference.
"""
@quarantine pin"precedent(julia: src/gf.c:3150 _jl_rettype_inferred)" "an analysis is reused at a world inside the ranges of what it rests on, as Julia's code cache serves an inference result at a world inside its CodeInstance's range (precedent(julia: src/gf.c:3150 _jl_rettype_inferred)); Julia differs: one analysis rests on many CodeInstances and binding partitions, each checked" Base.invoke_in_world function runtime_init_analysis!(world::UInt)::RuntimeInitAnalysis
    # a world asked before: its analysis, with no walk and no search (_RUNTIME_INIT_AT)
    local seen = get(_RUNTIME_INIT_AT, world, nothing)
    seen === nothing || return seen
    # the runtime's module tree walked at `world` too, its initializers the ones that world holds
    local inits = Base.invoke_in_world(world, runtime_initializers)
    for a in _RUNTIME_INIT_ANALYSES
        _analysis_holds(a, world, inits) && return (_RUNTIME_INIT_AT[world] = a)
    end
    local a = init_world_bindings(inits, world)
    push!(_RUNTIME_INIT_ANALYSES, a)
    _RUNTIME_INIT_AT[world] = a
    return a
end

# runtime_init_bindings' analysis over the closed worlds of `inits`, each a function of no argument, with what it rests
# on: the CodeInstances Julia's inference inferred them from (_infer_initializer, src/julia/subset.jl, the one place a
# program's inference runs: its result holds each beside its source, typeinfer.jl:1520) and each binding it read with
# its partition at `world`
@quarantine pin"julia/Compiler/src/effects.jl:297 is_effect_free" "julia/Compiler/src/effects.jl:297 is_effect_free judges each call an initializer's closed world holds, the closed world inferred by src/julia/subset.jl's _infer_initializer" Core.Compiler.is_effect_free function init_world_bindings(inits::Vector{Function}, world::UInt)::RuntimeInitAnalysis
    local touched = IdDict{GlobalRef,Function}()
    local mutated = IdDict{GlobalRef,Function}()
    local dynamic = Pair{Function,Int}[]
    local cis = Core.CodeInstance[]
    local read = IdDict{GlobalRef,Core.BindingPartition}()
    # a binding's value at `world`, the world the initializers are inferred at (NirBinding's one constructor), or nothing; its partition
    # there kept, which the analysis then rests on
    local value_at(r::GlobalRef) = begin
        local b = NirBinding(world, r)
        haskey(read, r) || (read[r] = b.partition)
        b.defined ? b.value : nothing
    end
    local collect_refs!(x, init::Function) = begin
        if x isa GlobalRef
            local ref = nir_owner_ref(world, x)
            haskey(touched, ref) || (touched[ref] = init)
        elseif x isa Expr
            # an assignment of a global is setglobal!(module, :name, value) in Julia's optimized IR, a read
            # by getglobal: the binding they name
            # (the callee and the module each a literal or a binding naming one, Base.setglobal! Core's)
            local value_of(v) = v isa GlobalRef ? value_at(v) : v
            if x.head === :call && length(x.args) >= 3 && (value_of(x.args[1]) === Core.setglobal! || value_of(x.args[1]) === Core.getglobal) &&
                    value_of(x.args[2]) isa Module && (x.args[3] isa QuoteNode || x.args[3] isa Symbol)
                local r = GlobalRef(value_of(x.args[2]), x.args[3] isa QuoteNode ? x.args[3].value : x.args[3])
                # (an assignment is of the module's own global, Base's own stdout too)
                value_of(x.args[1]) === Core.getglobal && (r = nir_owner_ref(world, r))
                haskey(touched, r) || (touched[r] = init)
            end
            foreach(a -> collect_refs!(a, init), x.args)
        end
        nothing
    end
    # the callee of a `:call` statement, a builtin read through its binding
    local callee_of(st::Expr) = (local f = st.args[1]; f isa GlobalRef ? value_at(f) : f)
    # whether a builtin is a special builtin that dispatches another function (1.12's _SPECIAL_BUILTINS; removed in 1.13)
    local is_special_builtin(@nospecialize(f))::Bool = @static if VERSION >= v"1.13-"
        f === Core._apply_iterate
    else
        Core.Compiler.contains_is(Core.Compiler._SPECIAL_BUILTINS, f)
    end
    # whether a call is dynamic: Julia dispatches it at run time, or a special builtin calls another function
    local is_dynamic(st::Expr)::Bool = st.head === :call &&
        (local f = callee_of(st); !(f isa Core.Builtin) || is_special_builtin(f))
    # whether a call statement may write what it is passed, by Julia's effects
    local may_write(st::Expr, src::Core.CodeInfo)::Bool = begin
        if st.head === :invoke
            local callee = st.args[1]
            callee isa Core.CodeInstance || return true
            return !Core.Compiler.is_effect_free(Core.Compiler.decode_effects(callee.ipo_purity_bits))
        end
        local f = st.args[1]
        f isa GlobalRef && (f = value_at(f))
        # each operand's type as the verifier types one, an argument's by the body's slottypes
        local slottypes = src.slottypes === nothing ? Any[] : src.slottypes
        # (an operand that is itself an expression, in a body Julia left unoptimized, typed Any)
        local argtypes = Any[(a isa Expr || (a isa Core.Argument && a.n > length(slottypes))) ? Any :
            Core.Compiler.argextype(a, src, Core.Compiler.VarState[], slottypes) for a in st.args[2:end]]
        f isa Core.IntrinsicFunction && return !Core.Compiler.is_effect_free(Core.Compiler.intrinsic_effects(f, argtypes))
        # a special builtin (invoke, _apply_iterate, ...) calls another function: one that may write
        f isa Core.Builtin && is_special_builtin(f) && return true
        f isa Core.Builtin && return !Core.Compiler.is_effect_free(Core.Compiler.builtin_effects(Core.Compiler.fallback_lattice, f, argtypes, Any))
        return true
    end
    for init in inits
        local mi = Core.Compiler.specialize_method(only(methods(init, ())), Tuple{typeof(init)}, Core.svec())
        local ndynamic = 0
        for x in _infer_initializer(mi, world)
            x isa Core.CodeInstance && push!(cis, x)
            x isa Core.CodeInfo || continue
            foreach(st -> collect_refs!(st, init), x.code)
            ndynamic += count(st -> st isa Expr && is_dynamic(st), x.code)
            # the SSA values that may hold a binding's object or a part of it: the binding read, a field
            # read of one, a PiNode or a PhiNode of one, to a fixed point over the PhiNodes' back edges;
            # then each call passing one, or a binding itself
            local holds = Dict{Int,Base.IdSet{GlobalRef}}()
            local refs_of(a) = a isa GlobalRef ? Base.IdSet{GlobalRef}((a,)) :
                a isa Core.SSAValue ? get(holds, a.id, Base.IdSet{GlobalRef}()) : Base.IdSet{GlobalRef}()
            local changed = true
            while changed
                changed = false
                for (k, st) in enumerate(x.code)
                    local from = st isa GlobalRef ? refs_of(st) :
                        st isa Core.PiNode ? refs_of(st.val) :
                        st isa Core.PhiNode ? reduce(union, (refs_of(st.values[i]) for i in eachindex(st.values) if isassigned(st.values, i)); init = Base.IdSet{GlobalRef}()) :
                        Meta.isexpr(st, :call) && length(st.args) >= 2 && callee_of(st) === Core.getfield ? refs_of(st.args[2]) :
                        Base.IdSet{GlobalRef}()
                    isempty(from) && continue
                    local held = get!(() -> Base.IdSet{GlobalRef}(), holds, k)
                    issubset(from, held) && continue
                    union!(held, from)
                    changed = true
                end
            end
            for st in x.code
                Meta.isexpr(st, (:call, :invoke)) || continue
                local operands = st.head === :invoke ? st.args[3:end] : st.args[2:end]
                local refs = reduce(union, (refs_of(a) for a in operands); init = Base.IdSet{GlobalRef}())
                isempty(refs) && continue
                (is_dynamic(st) || may_write(st, x)) || continue
                foreach(r -> haskey(mutated, r) || (mutated[r] = init), refs)
            end
        end
        push!(dynamic, init => ndynamic)
    end
    return RuntimeInitAnalysis(world, inits, cis, collect(Pair{GlobalRef,Core.BindingPartition}, read), (; touched, mutated, dynamic))
end

"""
    nir_value_type(body, v) -> Type

The type Julia inferred for the operand `v` of `body`: a statement's its `ssavaluetypes` entry, an
argument's its MethodInstance's signature (nir_argument_type), a literal's its value's type, a
constant binding's its value's (a binding no assignment can rebind), and a mutable binding's its
declared binding type (`g.binding.type`, `Core.get_binding_type`, matching `Translator.typeOfField` and
`StaticFieldImplicitAccessorCodeGenerator._generateGetter`). The one source of an operand's type: the
code generator's static type of an expression (dartTypeOf) and the closed world's classes
(closed_world_classes) both read it.
"""
# a literal's type is its value's own, read with no body (a static field's initializer, a constant)
@quarantine pin"julia/Compiler/src/typelattice.jl:688 widenconst" "a literal's type is its value's type, as Julia's widenconst of a Const gives its value's type; Julia differs: the literal is read with no body, a static field's initializer or a constant, and a Type value is its own type object's type, Core.Typeof" Core.Typeof nir_const_type(c::NirConst)::Type = Core.Typeof(c.c.val)

# a tuple type of any length is written two ways, NTuple{N,T} where N and Tuple{Vararg{T}}, one type by Julia's `==`: the second
# here, a DataType, whose elements are read by its parameters
@quarantine pin"julia/src/jltypes.c:2019 normalize_unionalls" "the one form of a tuple type of any length, whose two are equal" Base.unwrapva function nir_tuple_of_any_length(@nospecialize(T))::Type
    T isa UnionAll && T.body isa DataType && T.body <: Tuple && T.var.lb === Union{} && T.var.ub === Any && !isempty(T.body.parameters) || return T
    local ps = T.body.parameters
    local last_ = ps[end]
    last_ isa Core.TypeofVararg && isdefined(last_, :N) && last_.N === T.var || return T
    any(p -> Base.has_typevar(p, T.var), Any[ps[1:end-1]..., Base.unwrapva(last_)]) && return T
    return Tuple{ps[1:end-1]...,Vararg{Base.unwrapva(last_)}}
end

@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)" "a Julia operand's type is its statement's inferred type, its argument's specialization or its value's type, a constant binding's its value's or a mutable binding's declared type at the program's world (NirBinding)" Core.Typeof function nir_value_type(body::NirBody, v::NirValue)::Type
    @exhaustive v::NirValue begin
        (s::NirSSA) => nir_tuple_of_any_length(body.types[s.id])
        (a::NirArgument) => nir_tuple_of_any_length(nir_argument_type(body.ci.def, a))
        (c::NirConst) => nir_const_type(c)
        (g::NirGlobal) => nir_binding_is_constant(g.binding) ? Core.Typeof(g.binding.value) : g.binding.type
    end
end

"""
    nir_tuple_type(body, st) -> Type

The class of the tuple `st`, a call of `Core.tuple`, builds: Julia's own answer, its tuple inference
of the operands' types (`Core.Compiler.tuple_tfunc`, widened), so `tuple(Int, 1)` is a
`Tuple{DataType, Int64}`. A statement's inferred type can be wider than the tuple it builds (Julia
widens `tuple(x, y)` to `Tuple{Any, Any}` where the result flows to a wider place), while the
object's class is always its operands' runtime types: the one source of that class, read by the
closed world's classes and by the code generator's record literal.
"""
@quarantine pin"julia/Compiler/src/tfuncs.jl:1992 tuple_tfunc" "a tuple's class, Julia's tuple inference of its operands' types, as tuple_tfunc infers it; Julia differs: the result is widened to a class, and a statement's widened type, which can be wider than the tuple built, is not read" Core.Compiler.tuple_tfunc function nir_tuple_type(body::NirBody, st::NirCall)::Type
    return Core.Compiler.widenconst(Core.Compiler.tuple_tfunc(Core.Compiler.fallback_lattice, Any[nir_value_type(body, a) for a in st.args[2:end]]))
end

"""
    nir_method_nargs(mi) -> Int

How many arguments `mi`'s method's body takes, the callee `Argument(1)` among them, a varargs
method's trailing ones its one packed tuple (NirVarargPacking).
"""
@quarantine pin"julia/src/julia.h:396 jl_method_t" "a Julia method's arity is its Method's nargs, with isva for a varargs tail, the fields of julia/src/julia.h:396 jl_method_t" Core.Method function nir_method_nargs(mi::Core.MethodInstance)::Int
    local m = mi.def
    m isa Method || reject!(Unquarantined("src/julia/nir.jl: $(rejection_text(mi)) instantiates no method"), rejection_text(mi))
    return Int(m.nargs)
end

"""
    nir_body_of(world, mi) -> NirBody

The body in `world` (the closed world's NIR) Julia inferred for `mi`: dart's member's
`function.body`; a method the closed world lacks rejects, located.
"""
@quarantine pin"julia/Compiler/src/typeinfer.jl:1212 typeinf_ext" "a MethodInstance's body, the CodeInstance Julia inferred for it, as typeinf_ext infers one; Julia differs: the body is found in the closed world already inferred, and a method the closed world lacks is a located rejection" Core.MethodInstance function nir_body_of(world::NirWorld, mi::Core.MethodInstance)::NirBody
    for nb in world
        nb.ci.def === mi && return nb
    end
    nir_intrinsified(mi) &&
        reject!(Internal("src/julia/nir.jl nir_body_of: $(rejection_text(mi)), a member the intrinsifier lowers at its call, reached by a call it did not lower (its body is never collected, nir_intrinsified)"), rejection_text(mi))
    reject!(Internal("src/julia/nir.jl: the closed world holds no body for $(rejection_text(mi))"), rejection_text(mi))
end

"""
    nir_reads_exception_stack(world) -> Bool

Whether any function of the closed world reads Julia's task exception stack: a try region with a catch,
whose enter records the stack's depth and whose catch reads its top (julia/src/codegen.cpp:9359
jl_excstack_state, :6675 jl_current_exception), or a call of Base.rethrow, which reads the top or finds
the stack empty (julia/src/task.c:801 jl_rethrow, :810 jl_rethrow_other). Where none does, the stack is
never read, so an export's entry that records and restores it (src/functions.jl, JL_TRY and JL_CATCH)
changes no answer, and the export is the function itself.
"""
# Cut any cycle in TrimVerifier's ParentMap (when recursion reaches a root) before passing to
# nir_statement_frames / verify_create_stackframes, which otherwise loops forever. Shared by
# _trim_error (src/julia/subset.jl) and _exception_mode_location (dev/CHARTER.md C1: one path).
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "acyclic parent-chain slice from a CodeInstance for verify_create_stackframes, preventing infinite loops on recursive roots" Core.Compiler.TrimVerifier.ParentMap function _acyclic_parent_chain(ci::Core.CodeInstance, parents::Core.Compiler.TrimVerifier.ParentMap)::Core.Compiler.TrimVerifier.ParentMap
    local chain = Core.Compiler.TrimVerifier.ParentMap()
    local seen = Base.IdSet{Core.CodeInstance}((ci,))
    local cur = ci
    while true
        local p = get(parents, cur, nothing)
        (p === nothing || p[1] in seen) && break
        chain[cur] = p
        push!(seen, p[1])
        cur = p[1]
    end
    return chain
end

@quarantine pin"julia/src/task.c:801 jl_rethrow" "format a statement's source call-chain provenance via nir_statement_frames for compile-time diagnostics" Base.join function _exception_mode_location(ci::Core.CodeInstance, k::Int, parents::Core.Compiler.TrimVerifier.ParentMap)::String
    local frames = nir_statement_frames(ci, k, _acyclic_parent_chain(ci, parents))
    isempty(frames) && return "$(julia_text(ci)) (statement %$k)"
    return join(String["$(f.func) at $(f.file):$(f.line)" for f in frames], " <- ")
end

@quarantine pin"julia/src/task.c:801 jl_rethrow" "compile-time soundness gate for Config.exception_mode = :none (rejects try/catch and rethrow) and :control (rejects exception-payload reads via the_exception, current_exceptions, or rethrow(e)); implements formal(dev/formal/ExceptionMode.tla) ControlNoPayload, NoneNoCatch" Base.rethrow function _verify_exception_mode(bodies::Vector{NirBody}, mode::Symbol, parents::Core.Compiler.TrimVerifier.ParentMap, at::String)::Nothing
    local rethrow_methods = methods(Base.rethrow)
    local curr_exc_methods = methods(Base.current_exceptions)
    for b in bodies
        if mode === :none
            for (k, st) in enumerate(b.stmts)
                if st isa NirEnter && st.catch_dest != 0
                    local loc = _exception_mode_location(b.ci, k, parents)
                    reject!(ProgramError("Config.exception_mode = :none cannot compile reachable try/catch at $loc; use exception_mode = :control or :values"), at)
                elseif st isa NirInvoke
                    local d = nir_invoke_target(st).def
                    if d isa Method && (d in rethrow_methods || d in curr_exc_methods || (d.module === (@__MODULE__) && d.name === :jl_get_excstack))
                        local loc = _exception_mode_location(b.ci, k, parents)
                        reject!(ProgramError("Config.exception_mode = :none cannot compile reachable $(d.name === :jl_get_excstack ? :current_exceptions : d.name) at $loc; use exception_mode = :control or :values"), at)
                    end
                end
            end
        elseif mode === :control
            local used_ssa = Set{Int}()
            for st in b.stmts
                for op in nir_operands(st)
                    op isa NirSSA && push!(used_ssa, op.id)
                end
            end
            for (k, st) in enumerate(b.stmts)
                if st isa NirTheException && k in used_ssa
                    local loc = _exception_mode_location(b.ci, k, parents)
                    reject!(ProgramError("Config.exception_mode = :control cannot read the caught exception value at $loc; use exception_mode = :values"), at)
                elseif st isa NirInvoke
                    local d = nir_invoke_target(st).def
                    if d isa Method && (d in curr_exc_methods || (d.module === (@__MODULE__) && d.name in (:jl_current_exception, :jl_get_excstack)) || (d in rethrow_methods && length(st.args) >= 2))
                        local loc = _exception_mode_location(b.ci, k, parents)
                        reject!(ProgramError("Config.exception_mode = :control cannot inspect or replace exception values via $(d.name === :jl_get_excstack ? :current_exceptions : d.name) at $loc; use exception_mode = :values"), at)
                    end
                end
            end
        end
    end
    return nothing
end

# whether a program enters a dynamic scope: it holds the ports a scope region's enter reaches (libjulia_ports)
@quarantine pin"julia/src/codegen.cpp:6818 get_scope_field" "a program with no scope region never reads a task's scope, so saves and restores none" Core.current_scope function nir_enters_scope(world::NirWorld)::Bool
    isempty(libjulia_ports(Core.current_scope)) && return false
    local port = only(methods(jl_set_scope))
    return any(b -> b.ci.def.def === port, world)
end
@quarantine pin"julia/src/task.c:801 jl_rethrow" "only a catch, a rethrow or current_exceptions in :values mode reads Julia's task exception stack; a program with none of them (or in :control/:none mode, formal(dev/formal/ExceptionMode.tla) NoExcStackOutsideValues) never observes it" Base.rethrow function nir_reads_exception_stack(world::NirWorld)::Bool
    world.exception_mode === :values || return false
    for b in world, st in b.stmts
        st isa NirEnter && st.catch_dest != 0 && return true
        st isa NirInvoke && (let d = nir_invoke_target(st).def; d isa Method && (d in methods(Base.rethrow) || d.module === (@__MODULE__) && d.name === :jl_get_excstack) end) && return true
    end
    return false
end

"""
    nir_invoke_target(node) -> MethodInstance

The MethodInstance an invoke calls: its target, or the MethodInstance its CodeInstance instantiates.
"""
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:2227 get_ci_mi" "an invoke's target MethodInstance, given directly or as the MethodInstance a CodeInstance instantiates, as Julia's get_ci_mi reads it; Julia differs: dart's invocation names its member, where Julia's invoke names an instance" Core.MethodInstance function nir_invoke_target(node::NirInvoke)::Core.MethodInstance
    local t = node.target
    t isa Core.MethodInstance && return t
    local d = t.def
    d isa Core.MethodInstance && return d
    reject!(Unquarantined("src/julia/nir.jl: an invoke of a CodeInstance of a $(typeof(d))"), rejection_text(t))
end

"""
    nir_callee(node) -> Any

The value a call's callee operand names: a binding's value, or a literal; a callee Julia computes at
run time rejects, located.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)" "a call's callee is Julia's value of its operand, a constant binding's at the program's world (NirBinding) or a literal of any type" Core.isa function nir_callee(node::NirCall)::Any
    local f = node.args[1]
    f isa NirConst && return f.c.val
    f isa NirGlobal && nir_binding_is_constant(f.binding) && return f.binding.value
    reject!(Unquarantined("src/julia/nir.jl: a call whose callee $(f) is computed at run time"), "nir_callee")
end

"""
    nir_compile_time_operand(a, at) -> Union{Some{Any},Nothing}

An operand's value where compile time knows it, Julia's Const of it: a literal, or a constant binding's
value at the program's world (nir_binding_value, abstract_eval_globalref's Const); `nothing` where only
run time knows it. The one reading of such an operand: the apply_type, applicable and jl_types_equal arms
key their caches by it (src/intrinsics.jl Val(:cache_operands)) and emit no such operand.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)" "an operand's value is known at compile time where Julia's inference holds its Const: a literal, or a constant binding's value at the program's world (NirBinding)" Base.Some function nir_compile_time_operand(a::NirValue, at::String)::Union{Some{Any},Nothing}
    a isa NirConst && return Some{Any}(a.c.val)
    a isa NirGlobal && nir_binding_is_constant(a.binding) && return Some{Any}(nir_binding_value(a.binding, at).c.val)
    return nothing
end

"""
    jl_get_atomic_order(order, loading, storing) -> Symbol

Julia's memory order of the Symbol `order` for an access that loads, stores or both (julia/src/builtins.c:967
jl_get_atomic_order): `:notatomic`, `:unordered` (a load or a store, not both), `:monotonic`, `:acquire` (loading),
`:release` (storing), `:acq_rel` (loading and storing), `:seq_cst`, or `:invalid`, which Julia's builtins and codegen
raise as ConcurrencyViolationError("invalid atomic ordering") (jl_get_atomic_order_checked, emit_atomic_error).
"""
@quarantine pin"julia/src/builtins.c:967 jl_get_atomic_order" "Julia's memory order of an access, read from its order Symbol by the runtime's one table; WasmTarget reads it at compile time from the literal" Core.Symbol function jl_get_atomic_order(order::Symbol, loading::Bool, storing::Bool)::Symbol
    order === :not_atomic && return :notatomic
    order === :unordered && (loading ⊻ storing) && return :unordered
    order === :monotonic && (loading || storing) && return :monotonic
    order === :acquire && loading && return :acquire
    order === :release && storing && return :release
    order === :acquire_release && loading && storing && return :acq_rel
    order === :sequentially_consistent && return :seq_cst
    return :invalid
end

"""
    atomic_access_plain(mo) -> Bool

Whether an access of the valid memory order `mo` (jl_get_atomic_order's, never `:invalid`) is the plain access in a
WasmTarget module: always. A WasmGC module runs on one thread, so no other thread observes an access between its
parts or reorders around it, and LLVM's WebAssembly backend lowers every atomic load and store to the plain one where
the target has no threads (llvm/lib/Target/WebAssembly/WebAssemblyTargetMachine.cpp:353
CoalesceFeaturesAndStripAtomics::stripAtomics, LowerAtomicPass over each function). The one place an atomic order's
access is decided: a pointer's load and store (src/intrinsics.jl's pointer arm) and a global's read
(nir_getglobal_ref) ask it; an operation whose meaning a thread's absence changes (none of those) would not.
"""
@quarantine pin"llvm/lib/Target/WebAssembly/WebAssemblyTargetMachine.cpp:353 CoalesceFeaturesAndStripAtomics::stripAtomics" "a single-threaded WasmGC module's atomic load or store is the plain access, as LLVM's WebAssembly backend strips atomics with no threads; Julia's memory orders are the threads' contract" Core.Symbol function atomic_access_plain(mo::Symbol)::Bool
    mo === :invalid && throw(ArgumentError("atomic_access_plain: an invalid order is jl_get_atomic_order's error, never an access"))
    return mo in (:notatomic, :unordered, :monotonic, :acquire, :release, :acq_rel, :seq_cst)
end

"""
    nir_getglobal_ref(node) -> Union{GlobalRef,Nothing}

The binding a `getglobal(mod, name[, order])` call reads, or nothing. Julia's codegen emits the call as
the read of the GlobalRef it names (its getglobal arm, codegen.cpp:4650, calls emit_globalref) when the
module and the name are constants (a literal, or a constant binding's value) and the order is none
(monotonic) or a constant one jl_get_atomic_order admits for a load other than :not_atomic
(julia/src/builtins.c:967); any other is the builtin's call at run time, and any other call nothing. The
conversion to NIR (`_nir_stmt`) makes the call a NirGlobalRead of that binding, its facts read there as
a literal GlobalRef statement's, so every reader of a binding meets it in that one form.

A deliberate difference from Julia: the arm passes `from_literal_globalref=false`, so emit_globalref
(codegen.cpp:3247) reads a constant binding the CodeInstance has no edge to at run time
(emit_globalref_runtime) instead of baking its value. WT reads a constant binding in place
(get_constant_initializer, as for a GlobalRef): its closed world is one world in which no constant is
redefined, so the run-time read and the value at that world are the same.
"""
@quarantine pin"precedent(julia: src/codegen.cpp:4064 emit_builtin_call)" "Julia's getglobal of a constant module and name is the read of the binding it names, a GlobalRef's; dart's StaticGet names its field in the tree" Core.GlobalRef function nir_getglobal_ref(node::NirCall)::Union{GlobalRef,Nothing}
    length(node.args) in (3, 4) || return nothing
    local constant(v::NirValue) = v isa NirConst ? Some(v.c.val) :
        v isa NirGlobal && nir_binding_is_constant(v.binding) ? Some(v.binding.value) : nothing
    # (getfield of a module is getglobal, julia/src/builtins.c:1023 jl_f_getfield)
    local f = constant(node.args[1])
    f == Some(Core.getglobal) || f == Some(Core.getfield) && length(node.args) == 3 || return nothing
    local mod, name = constant(node.args[2]), constant(node.args[3])
    mod !== nothing && something(mod) isa Module && name !== nothing && something(name) isa Symbol || return nothing
    if length(node.args) == 4
        local order = constant(node.args[4])
        # an atomic order a load may take is the plain read (atomic_access_plain); :not_atomic and an invalid one
        # are the builtin's call, which raises
        order !== nothing && something(order) isa Symbol || return nothing
        local mo = jl_get_atomic_order(something(order), true, false)
        (mo === :notatomic || mo === :invalid) && return nothing
        atomic_access_plain(mo) || return nothing
    end
    return GlobalRef(something(mod), something(name))
end

"""
    nir_operands(st) -> Vector{NirValue}

The operands a NIR statement reads, in Julia's order: a call's, an allocation's and every other
Expr form's arguments, a branch's condition, a return's value, a phi's incoming values (the ones
assigned), a pi's value, a try region's scope, an upsilon's value; a jump, an unreachable, an emptied
statement and a binding read (whose GlobalRef is no operand) read none. One @exhaustive match, the
one place a pass over every operand of the NIR reads them.
"""
@quarantine pin"julia/Compiler/src/ssair/ir.jl:643 userefs" "every operand a statement reads, in Julia's order, as Julia's userefs walks a statement's uses; Julia differs: one @exhaustive match over the closed statement sum reads them, a jump, an emptied statement and a binding read reading none" Base.isnothing function nir_operands(st::NirStmt)::Vector{NirValue}
    local some(xs) = NirValue[x for x in xs if !isnothing(x)]   # the assigned ones
    @exhaustive st::NirStmt begin
        (x::NirCall) => x.args
        (x::NirInvoke) => x.args
        (x::NirNew) => x.args
        (x::NirForeignCall) => x.args
        (x::NirBoundscheck) => x.args
        (x::NirGCPreserveBegin) => x.args
        (x::NirGCPreserveEnd) => x.args
        (x::NirLeave) => x.args
        (x::NirPopException) => x.args
        (x::NirTheException) => x.args
        (x::NirLoopInfo) => x.args
        (x::NirThrowUndefIfNot) => x.args
        (x::NirCFunction) => x.args
        (x::NirInvokeModify) => x.args
        NirGoto => NirValue[]
        (x::NirGotoIfNot) => NirValue[x.cond]
        (x::NirReturn) => NirValue[x.val]
        NirUnreachable => NirValue[]
        (x::NirPhi) => some(x.values)
        (x::NirPi) => NirValue[x.val]
        (x::NirEnter) => some((x.scope,))
        (x::NirUpsilon) => some((x.val,))
        (x::NirPhiC) => x.values
        NirNothing => NirValue[]
        NirGlobalRead => NirValue[]
    end
end

"""
    _builtin_name_operands(f) -> Tuple{Vararg{Int}}

The positions, counted after the callee, at which the Core builtin `f` takes a name rather than data:
a field's (its name or index), a module binding's (the module and the name together), a memory
ordering's, or the class an allocation makes (memorynew's memory type, as `%new`'s type is its class,
never a value: `memorynew_tfunc(𝕃, memtype, m)`), each the parameter of that name in the
builtin's tfunc (Compiler/src/tfuncs.jl: `getfield_tfunc(𝕃, s00, name, order, boundscheck)`,
`setfield!_tfunc(𝕃, o, f, v, order)`, `memoryrefget_tfunc(𝕃, mem, order, boundscheck)`,
`atomic_pointerreplace_tfunc(𝕃, ptr, x, v, success_order, failure_order)`, ...; the global
builtins' arities at its add_tfunc calls, `getglobal(module, name, order)`, and
`get_binding_type(module, name)`). Every other builtin takes data alone, and a call of a generic
function (Base's getproperty among them, left unresolved) passes each argument as a value.
"""
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "the operands a builtin takes as a name, a field's, a binding's or an ordering's, as Julia's getfield takes its field name and ordering apart from its object; Julia differs: each is the parameter of that name in the builtin's tfunc, and every other builtin takes data alone" Core.getfield function _builtin_name_operands(@nospecialize(f))::Tuple{Vararg{Int}}
    f === Core.getfield && return (2, 3)
    f === Core.setfield! && return (2, 4)
    f === Core.isdefined && return (2, 3)
    f === Core.fieldtype && return (2,)
    f === Core.swapfield! && return (2, 4)
    f === Core.modifyfield! && return (2, 5)
    f === Core.replacefield! && return (2, 5, 6)
    f === Core.setfieldonce! && return (2, 4, 5)
    f === Core.getglobal && return (1, 2, 3)
    f === Core.setglobal! && return (1, 2, 4)
    f === Core.isdefinedglobal && return (1, 2, 4)
    f === Core.swapglobal! && return (1, 2, 4)
    f === Core.modifyglobal! && return (1, 2, 5)
    f === Core.replaceglobal! && return (1, 2, 5, 6)
    f === Core.setglobalonce! && return (1, 2, 4, 5)
    f === Core.get_binding_type && return (1, 2)
    f === Core.memorynew && return (1,)
    f === Core.memoryrefget && return (2,)
    f === Core.memoryrefset! && return (3,)
    f === Core.memoryref_isassigned && return (2,)
    f === Core.memoryrefswap! && return (3,)
    f === Core.memoryrefmodify! && return (4,)
    f === Core.memoryrefreplace! && return (4, 5)
    f === Core.memoryrefsetonce! && return (3, 4)
    f === Core.Intrinsics.atomic_fence && return (1,)
    f === Core.Intrinsics.atomic_pointerref && return (2,)
    f === Core.Intrinsics.atomic_pointerset && return (3,)
    f === Core.Intrinsics.atomic_pointerswap && return (3,)
    f === Core.Intrinsics.atomic_pointermodify && return (4,)
    f === Core.Intrinsics.atomic_pointerreplace && return (4, 5)
    return ()
end

"""
    nir_bytes_read(b, k) -> Union{Nothing,Vector{UnitRange{Int}}}

The bytes of statement `k`'s value, a struct or tuple of bits, that the body reads: where every use of it is a
`getfield` of a field the code names, here or past a phi node of its type, those fields' places in Julia's layout (and of a field that is a struct
itself, its own that are read); `nothing` where any use takes the value whole. A load of the value then needs those
bytes alone, as LLVM rewrites a load of an aggregate that only an extractvalue uses to a load of that part.
"""
@quarantine pin"precedent(llvm: llvm/lib/Transforms/InstCombine/InstructionCombining.cpp:4756 InstCombinerImpl::visitExtractValueInst)" "Julia leaves it to LLVM to load only the fields of an element that are used; Binaryen and V8 keep each array.get, which may trap" Core.getfield function nir_bytes_read(b::NirBody, k::Int)::Union{Nothing,Vector{UnitRange{Int}}}
    local out = UnitRange{Int}[]
    local work = Tuple{Int,DataType,Int}[(k, b.types[k]::DataType, 0)]
    local seen = Set{Tuple{Int,Int}}()
    while !isempty(work)
        local (v, T, offset) = pop!(work)
        (v, offset) in seen && continue
        push!(seen, (v, offset))
        for (j, st) in enumerate(b.stmts)
            any(op -> op isa NirSSA && op.id == v, nir_operands(st)) || continue
            # the same value where paths meet (a loop's element) or its type is narrowed
            (st isa NirPhi || st isa NirPi) && b.types[j] === T && (push!(work, (j, T, offset)); continue)
            st isa NirCall && length(st.args) >= 3 && st.args[2] isa NirSSA && st.args[2].id == v && st.args[3] isa NirConst && nir_callee(st) === Core.getfield &&
                count(op -> op isa NirSSA && op.id == v, st.args) == 1 || return nothing
            local name = st.args[3].c.val
            local i = name isa Int ? name : name isa Symbol ? Base.fieldindex(T, name, false) : 0
            1 <= i <= fieldcount(T) || return nothing
            local F = fieldtype(T, i)::DataType
            local at = offset + Int(fieldoffset(T, i))
            isprimitivetype(F) || b.types[j] !== F ? push!(out, at:at + sizeof(F) - 1) : push!(work, (j, F, at))
        end
    end
    return out
end

"""
    nir_value_operands(st) -> Vector{NirValue}

The operands of a NIR statement that are values of the program, dart's expressions: its operands
(nir_operands) less those that name what the statement acts on or only annotate it, as Kernel names a
node's target rather than evaluating it. A call's callee and an invoke's are its target (dart's
Member), but an invoke's callee a statement computes (a closure the body made, its receiver, which
visitInstanceInvocation reads) is a value, as Julia's emit_invoke evaluates it as its first argument
(julia/src/codegen.cpp:5282 emit_invoke); an allocation's type is its class (a ConstructorInvocation's target); a foreigncall's name,
return type, argument types, required count and calling convention precede its arguments, and a
cfunction's operands are all such (Julia's Expr(:foreigncall) and Expr(:cfunction) forms); a literal a
builtin takes where it names a field, a module binding or a memory ordering (_builtin_name_operands)
is that name, as an InstanceGet names its Field and a StaticSet its static Field, and a literal
anywhere else is data (`x === :a`, `tuple(:k, x)`); an undefined
variable check names the variable before its condition; and a loop hint, a bounds-check flag, a try
region's leave, an exception pop and a preservation region's end hold no value (the end's token is no
value of the program: Julia's codegen reads it only as an LLVM token, which LateLowerGCFrame erases with
the end, julia/src/llvm-late-gc-lowering.cpp:2010 LateLowerGCFrame::CleanupIR).
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)" "Julia's IR passes a call's target, a builtin's names and a statement's annotations as operands; dart's Kernel names them in the node" Core.Builtin function nir_value_operands(st::NirStmt)::Vector{NirValue}
    local ops = nir_operands(st)
    @exhaustive st::NirStmt begin
        (x::NirCall) => let f = x.args[1],
                callee = f isa NirConst ? f.c.val : f isa NirGlobal && nir_binding_is_constant(f.binding) ? f.binding.value : nothing
            names = callee isa Core.Builtin ? _builtin_name_operands(callee) : ()
            NirValue[ops[i] for i in 2:length(ops) if !(i - 1 in names && ops[i] isa NirConst)]
        end
        NirInvoke => let f = ops[1]
            (f isa NirSSA ||
             (f isa NirConst && nir_carries_data(Core.Typeof(f.c.val))) ||
             (f isa NirGlobal && nir_binding_is_constant(f.binding) && nir_carries_data(Core.Typeof(f.binding.value)))) ? ops : ops[2:end]
        end
        NirNew => ops[2:end]
        NirForeignCall => ops[6:end]
        NirCFunction => NirValue[]
        NirThrowUndefIfNot => ops[2:end]
        NirLoopInfo => NirValue[]
        NirBoundscheck => NirValue[]
        NirLeave => NirValue[]
        NirPopException => NirValue[]
        NirGCPreserveBegin => ops
        NirGCPreserveEnd => NirValue[]
        NirTheException => ops
        NirInvokeModify => ops
        NirGoto => ops
        NirGotoIfNot => ops
        NirReturn => ops
        NirUnreachable => ops
        NirPhi => ops
        NirPi => ops
        NirEnter => ops
        NirUpsilon => ops
        NirPhiC => ops
        NirNothing => ops
        NirGlobalRead => ops
    end
end

# each body's caller on the shortest path of calls from an entry, one walk of the program in the order of its calls
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "the caller of each body, the parents Julia's verifier keeps as it walks" Core.MethodInstance function _entry_callers(component::NirWorld, entry_mis::Vector{Core.MethodInstance})::IdDict{Core.MethodInstance,Core.MethodInstance}
    local body_by_mi = IdDict{Core.MethodInstance,NirBody}()
    for b in component.bodies
        get!(body_by_mi, b.ci.def::Core.MethodInstance, b)
    end
    local parent = IdDict{Core.MethodInstance,Core.MethodInstance}()
    local queue = copy(entry_mis)
    local visited = Base.IdSet{Core.MethodInstance}(entry_mis)
    local head = 1
    while head <= length(queue)
        local cur = queue[head]
        head += 1
        haskey(body_by_mi, cur) || continue
        for st in body_by_mi[cur].stmts
            st isa Union{NirInvoke,NirInvokeModify} || continue
            local callee = st.target isa Core.CodeInstance ? st.target.def : st.target
            callee isa Core.MethodInstance && !(callee in visited) || continue
            push!(visited, callee)
            parent[callee] = cur
            push!(queue, callee)
        end
    end
    return parent
end

"""
    locate_rejection(member, body, stmt_idx, node, value_type) -> String

Format rich Julia code provenance for a codegen `RejectionError`: the enclosing `MethodInstance`,
the inline source stack frames read through `nir_statement_frames` (C1, K1.6), the NIR statement
index/form, and `value_type` when known. Marked `@nospecializeinfer` so error-path formatting never
specializes or invalidates callers (C6, C10).
"""
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "computes shortest entry-to-target NIR call chain via BFS on the rejection slow path (zero compile-time fast-path overhead, C6, C10)" Core.MethodInstance @nospecializeinfer function _rejection_call_chain(component::NirWorld, target::Core.MethodInstance)::String
    local entry_mis = Core.MethodInstance[first(e) for e in component.entries]
    target in entry_mis && return ""
    local known = component.callers[]
    local parent = known === nothing ? (component.callers[] = _entry_callers(component, entry_mis)) : known
    haskey(parent, target) || return ""
    local path = Core.MethodInstance[target]
    local cur = target
    while haskey(parent, cur) && length(path) < 64
        cur = parent[cur]
        pushfirst!(path, cur)
    end
    local short_name(mi::Core.MethodInstance) = mi.def isa Method ? string((mi.def::Method).name) : julia_text(mi)
    local names = if length(path) > 10
        String[short_name(path[1]), short_name(path[2]), "...($(length(path) - 8) frames)...", (short_name(mi) for mi in path[end-5:end])...]
    else
        String[short_name(mi) for mi in path]
    end
    return "via " * join(names, " -> ")
end

@quarantine pin"julia/src/rtutils.c:1496 jl_static_show" "formats a NirForeignCall callee cleanly as symbol and library name on the rejection slow path (C6, C10)" Core.String @nospecializeinfer function format_foreign_call(node::NirForeignCall)::String
    isempty(node.args) && return "<unknown>"
    local a1 = node.args[1]
    if a1 isa NirConst
        local v = a1.c.val
        if v isa Tuple{Symbol,String}
            return ":$(v[1]) in $(basename(v[2]))"
        elseif v isa Tuple{String,String}
            return ":$(v[1]) in $(basename(v[2]))"
        elseif v isa Symbol || v isa String
            return ":$(v)"
        end
    end
    return string(a1)
end

@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "formats Julia code provenance (enclosing member, inline stack frames via nir_statement_frames, NIR statement, value type, and entry-to-callee call chain) on the rejection slow path (C6, C10)" Core.String @nospecializeinfer function locate_rejection(@nospecialize(member), @nospecialize(body), stmt_idx::Int, @nospecialize(node), @nospecialize(value_type); @nospecialize(component = nothing), at::String = "")::String
    local mtext = julia_text(member)
    local parts = String[]
    (isempty(at) || !startswith(at, mtext)) && push!(parts, "in $(mtext)")
    if body isa NirBody && 1 <= stmt_idx <= length(body.stmts)
        local frames = nir_statement_frames(body.ci, stmt_idx, Core.Compiler.TrimVerifier.ParentMap())
        if !isempty(frames)
            local chain = String[]
            for fr in frames
                local fstr = fr.file === Symbol("") ? "<unknown>" : basename(string(fr.file))
                local fn = fr.func === Symbol("") ? "<top>" : string(fr.func)
                local inl = fr.inlined ? " [inlined]" : ""
                push!(chain, "$(fn)@$(fstr):$(fr.line)$(inl)")
            end
            push!(parts, "at " * join(chain, " <- "))
        end
        push!(parts, "stmt %$(stmt_idx) ($(nameof(typeof(body.stmts[stmt_idx]))))")
    elseif node !== nothing
        push!(parts, "node $(nameof(typeof(node)))")
    end
    if value_type !== nothing
        push!(parts, "type $(julia_text(value_type))")
    end
    if component isa NirWorld && member isa Core.MethodInstance
        local via = _rejection_call_chain(component, member)
        isempty(via) || push!(parts, via)
    end
    return join(parts, " | ")
end

"""
    constant_provenance(visiting, detail = "") -> String

Format the live constant-graph provenance stack from `ConstantCreator._visiting` (outermost to
innermost constant) plus an optional leaf `detail` (such as a field name), so host-pointer, cycle,
and constant-layout rejections pinpoint the exact Julia object graph immediately (C6, C10).
"""
@quarantine pin"julia/src/rtutils.c:1496 jl_static_show" "formats the constant-graph provenance chain from ConstantCreator._visiting on the rejection slow path without specializing callers (C6, C10)" Core.String @nospecializeinfer function constant_provenance(visiting::Vector{NirConst}, detail::String = "")::String
    local items = String[]
    for c in visiting
        local v = c.c.val
        local t = typeof(v)
        local tag = v isa Module ? "Module($(nameof(v)))" :
                    v isa Symbol ? ":$(v)" :
                    v isa Type ? "Type{$(julia_text(v))}" :
                    julia_text(t)
        push!(items, tag)
    end
    isempty(detail) || push!(items, detail)
    isempty(items) && return ""
    return "constant path: " * join(items, " -> ")
end

# Slow-path provenance helper for global/const initializer rejections (src/globals.jl): finds the first NIR
# statement in `component` that references `field::GlobalRef` and formats its source + entry-to-callee call chain.
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "finds the first NIR statement referencing a GlobalRef and formats its source provenance via locate_rejection on the rejection slow path (C6, C10)" Core.GlobalRef @nospecializeinfer function global_reference_provenance(component::NirWorld, field::GlobalRef)::String
    for b in component.bodies
        for (k, st) in enumerate(b.stmts)
            local hit = false
            for op in nir_operands(st)
                if op isa NirGlobal && op.ref.mod === field.mod && op.ref.name === field.name
                    hit = true
                    break
                end
            end
            if !hit && st isa NirGlobalRead && st.ref.mod === field.mod && st.ref.name === field.name
                hit = true
            end
            if hit
                local loc = locate_rejection(b.ci.def, b, k, st, b.types[k]; component = component)
                return "global $(field) (referenced $(loc))"
            end
        end
    end
    return "global $(field)"
end
