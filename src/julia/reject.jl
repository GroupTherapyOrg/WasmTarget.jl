# The rejections: every construct WasmTarget cannot compile ends here, located, never in a plausible
# value (dev/CHARTER.md C6). A closed sum of kinds; the compile's caller receives it as a
# RejectionError. Dart throws at the site, an exception the driver reports (compile.dart:216
# compile); Julia has no checked exceptions, so the kinds are one closed sum carried by one exception
# type, Rust's Result<_, E> over a sealed E.

"""A path reached a dart definition not yet ported; `anchor` is `<file>.dart:<line> <Symbol>`."""
@quarantine pin"sdk/lib/core/errors.dart:595 UnimplementedError" "a path reached a dart definition not yet ported, as dart throws UnimplementedError where a member is not yet implemented; Julia differs: Julia has no checked exceptions, so a rejection's kind is a struct of the closed sum Rejection, thrown inside one RejectionError, its anchor naming the dart definition" Core.String struct Unported
    anchor::String
end

"""A path reached a Julia-only definition (src/julia/) not yet written; `row` names it."""
@quarantine pin"sdk/lib/core/errors.dart:595 UnimplementedError" "a path reached a Julia-only definition not yet written, as dart throws UnimplementedError where a member is not yet implemented; Julia differs: Julia has no checked exceptions, so a rejection's kind is a struct of the closed sum Rejection, thrown inside one RejectionError, its row naming the definition" Core.String struct Unquarantined
    row::String
end

"""
    TrimErrorKind

What Julia's trim verifier found at a statement: one member per description its `CallMissing` and
`CCallableMissing` carry (Compiler/src/verifytrim.jl, Julia 1.12 and 1.13), and the two ways an
entry has nothing to verify, no unique method or no compileable specialization.

precedent(rust: a fieldless enum; dart: enum). Julia's differs: an @enum is closed by its type, and
the verifier states each kind only as text, which `TRIM_ERROR_KINDS` (src/julia/subset.jl) reads
into a member; a text with no member is an Internal rejection, never a guess.
"""
@quarantine pin"julia/Compiler/src/verifytrim.jl:110 verify_print_error" "the kinds of error Julia's trim verifier reports, each printed by its verify_print_error as text; Julia differs: the verifier states each kind only as text, so an @enum closes the set and a text with no member is an Internal rejection, never a guess" Base.var"@enum" @enum TrimErrorKind begin
    unresolved_invoke
    unresolved_builtin_call
    unresolved_function_call
    unresolved_call_argument
    unresolved_finalizer
    unimplemented_apply
    unimplemented_call_in_world_total
    unimplemented_invoke
    unimplemented_invoke_in_world
    unimplemented_invokelatest
    unimplemented_modifyfield
    unimplemented_modifyglobal
    unimplemented_memoryrefmodify
    unresolved_call
    unresolved_cfunction
    runtime_ccall
    nonconstant_ccall
    unresolved_opaque_closure
    unresolved_ccallable
    ccallable_return_mismatch
    no_unique_method
    no_compileable_specialization
end

"""A verifier error at a statement: Julia's own `CallMissing` record, its CodeInstance, CodeInfo and
sptypes, the statement index and the description."""
@quarantine pin"julia/Compiler/src/verifytrim.jl:27 CallMissing" "the verifier's CallMissing record, its CodeInstance, CodeInfo and sptypes, the statement index and the description, kept as Julia gives it; Julia differs: the record is held in a struct of WasmTarget's closed sum TrimCause rather than thrown into the verifier's error list" Core.Compiler.TrimVerifier.CallMissing struct TrimCallMissing
    record::Core.Compiler.TrimVerifier.CallMissing
end

"""A verifier error at a ccallable: Julia's own `CCallableMissing` record, its types and description."""
@quarantine pin"julia/Compiler/src/verifytrim.jl:35 CCallableMissing" "the verifier's CCallableMissing record, its types and description, kept as Julia gives it; Julia differs: the record is held in a struct of WasmTarget's closed sum TrimCause rather than thrown into the verifier's error list" Core.Compiler.TrimVerifier.CCallableMissing struct TrimCCallableMissing
    record::Core.Compiler.TrimVerifier.CCallableMissing
end

"""An entry with nothing to verify: Julia's own text for it (its `which` error, or that it names no
compileable specialization)."""
@quarantine pin"julia/base/boot.jl:440 MethodError" "an entry the verifier never sees, described by Julia's own text, its which MethodError or that the call has no compileable specialization; Julia differs: the text is kept as a kind of TrimCause beside the verifier's records, where Julia throws the MethodError" Core.String struct TrimEntryText
    text::String
end

"""The cause of a TrimError, one of the verifier's two records or the entry's text: a closed sum."""
@quarantine pin"julia/Compiler/src/verifytrim.jl:27 CallMissing" "the cause of a TrimError, one of the verifier's two records, CallMissing or CCallableMissing, or the entry's text; Julia differs: a closed sum is a Union, since Julia has no sealed classes or enums, and its matches are checked exhaustive when the package loads" Core.Union @closed const TrimCause = Union{TrimCallMissing, TrimCCallableMissing, TrimEntryText}

"""
    TrimError(kind, codeinst, stmtidx, frames, cause)

One error Julia's trim verifier reports, as Julia gives it: `kind`; `cause`, Julia's own record
(TrimCause: a TrimVerifier `CallMissing`, a `CCallableMissing`, or, for an entry with nothing to
verify, Julia's text); `codeinst` and `stmtidx` the statement, nothing and 0 where there is none; and
`frames`, Julia's stack frames for it, the inline chain innermost first and then each caller
(TrimVerifier.verify_create_stackframes), empty where there is no statement.
"""
@quarantine pin"julia/base/stacktraces.jl:51 StackFrame" "the verifier's error with its stack frames, the inline chain innermost first and then each caller, as Julia's StackFrame records each; Julia differs: the kind, statement and cause are held beside the frames in one record, where the verifier prints them" Base.StackTraces.StackFrame struct TrimError
    kind::TrimErrorKind
    codeinst::Union{Nothing,Core.CodeInstance}
    stmtidx::Int
    frames::Vector{Base.StackTraces.StackFrame}
    cause::TrimCause
end

"""Julia's trim verifier rejects the program: `errors`, each it reports, in its order."""
@quarantine pin"julia/Compiler/src/verifytrim.jl:42 ErrorList" "Julia's trim verifier rejects the program with the errors it reports, in its order, as its ErrorList holds them; Julia differs: Julia has no checked exceptions, so a rejection's kind is a struct of the closed sum Rejection, thrown inside one RejectionError" Base.Vector struct OutsideSubset
    errors::Vector{TrimError}
    ci_to_ir::IdDict{Core.CodeInstance,Core.CodeInfo}
    parents::IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}}
    OutsideSubset(
        errors::Vector{TrimError},
        ci_to_ir::IdDict{Core.CodeInstance,Core.CodeInfo} = IdDict{Core.CodeInstance,Core.CodeInfo}(),
        parents::IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}} = IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}}(),
    ) = new(errors, ci_to_ir, parents)
end

# A value of a verifier record as text, built with no read of a program binding and no program `show` (spec v14 V7: the
# verifier's statement and frames printed by Base at the program's world ran a unit's `show` inside the compiler, and
# read program bindings): a type, a type variable, a Vararg or a module by julia_text; a generic function by its name
# (show.jl's show_signature_function port); a value Base prints by itself (a number, a string, a symbol); any other by
# its type's text. precedent(julia: Compiler/src/verifytrim.jl:103 verify_print_stmt prints Julia's statement): Julia
# differs in that its printer is Base's show at the current world, which a program's methods extend
@quarantine pin"precedent(julia: base/show.jl:2552 show_signature_function)" "a record's value prints by its kind's text: a type's julia_text, a function's name, Base's own value" Core.MethodInstance function _trim_value_text(@nospecialize(x))::String
    x isa Union{Type,TypeVar,Core.TypeofVararg,Module} && return julia_text(x)
    x isa Core.MethodInstance && return replace(julia_text(x), r"^MethodInstance for " => "")
    x isa Function && Base.issingletontype(typeof(x)) && return sprint(_jt_show_signature_function, typeof(x))
    x isa GlobalRef && return string(julia_text(x.mod), ".", x.name)
    _trim_base_value(x) && return repr(x)
    # a program's own immutable Number (its show a program method): its type and its fields, as Base's show_default
    # prints a struct (base/show.jl:487), each field Base's own value or its type's text (spec v16 X5); a mutable one, as
    # any other value, by its type's text
    x isa Number && !ismutabletype(typeof(x)) && return julia_text(typeof(x)) * "(" * join((isdefined(x, i) ? (y = getfield(x, i); _trim_base_value(y) ? repr(y) :
        "::" * julia_text(typeof(y))) : "#undef" for i in 1:nfields(x)), ", ") * ")"
    return "::" * julia_text(typeof(x))
end
# a value Base prints by itself: a number, a string, a symbol, a char or nothing of a type of Core's or Base's, never a
# mutable Number (BigInt, BigFloat: their digits lie behind a pointer, their show reads MPFR's process-global
# precision): the corpus loader's _plain rule (test/corpus_loader.jl _plain_type), which a program's own subtype of
# Number fails, so no show of a program's runs where a record is printed (spec v16 X5)
@quarantine pin"precedent(julia: base/runtime_internals.jl:32 moduleroot)" "a value's type is Base's own when its module's root is Core or Base" Base.moduleroot function _trim_base_value(@nospecialize(x))::Bool
    x isa Union{Number,String,Symbol,Char,Nothing} || return false
    local T = typeof(x)
    return T isa DataType && Base.moduleroot(T.name.module) in (Core, Base) && !(x isa Number && ismutabletype(T))
end
# a statement's text holder: printed as its text, so Base's statement printer prints a program's value through it
@quarantine pin"precedent(julia: base/docs/utils.jl:87 Text)" "a text that prints as itself, Julia's Docs.Text, where Base's statement printer prints a value" Core.String struct _TrimText
    text::String
end
@quarantine pin"precedent(julia: base/docs/utils.jl:93 show)" "a text prints as itself, as Julia's Docs.Text shows" Base.show Base.show(io::IO, t::_TrimText)::Nothing = print(io, t.text)
# the statement verify_print_stmt prints (julia/Compiler/src/verifytrim.jl:53 mapssavaluetypes and
# :72 mapssavalues, ported because Julia 1.13.4 removed mapssavaluetypes from TrimVerifier), each value
# not itself syntax replaced by its text so Base's printer never invokes a program's show (spec v14 V7, X5)
@quarantine pin"julia/Compiler/src/verifytrim.jl:103 verify_print_stmt" "the statement verify_print_stmt prints, as Julia's verify_print_stmt and its mapssavaluetypes/mapssavalues build and print an SSA statement with its types; Julia differs: Julia 1.13.4 removed mapssavaluetypes from TrimVerifier, and Base's printer runs a program's show, so each non-syntax value is replaced by _TrimText(_trim_value_text(x))" Core.Compiler.argextype function _trim_print_stmt(io::IO, codeinfo::Core.CodeInfo, sptypes::Vector{Core.Compiler.VarState}, stmtidx::Int; max_depth::Int = typemax(Int))::Nothing
    function map_values(@nospecialize(stmt), depth::Int)
        if stmt isa Core.SSAValue
            depth >= max_depth && return stmt
            return map_values(codeinfo.code[stmt.id], depth + 1)
        elseif stmt isa Core.PiNode
            return map_values(stmt.val, depth)
        elseif stmt isa Expr
            stmt.head in (:quote, :inert) && return stmt
            local newstmt = Expr(stmt.head)
            if stmt.head === :foreigncall
                return Expr(:call, :ccall, map_values(stmt.args[1], depth + 1))
            elseif !(stmt.head in (:new, :method, :toplevel, :thunk))
                newstmt.args = Any[map_types(arg, depth + 1) for arg in stmt.args]
                if newstmt.head === :invoke
                    popfirst!(newstmt.args)
                    newstmt.head = :call
                end
            end
            return newstmt
        elseif stmt isa Core.PhiNode || stmt isa Core.PhiCNode
            return Core.PhiNode()
        end
        return stmt
    end
    function map_types(@nospecialize(stmt), depth::Int)
        local newstmt = map_values(stmt, depth)
        local typ = Core.Compiler.widenconst(Core.Compiler.argextype(stmt, codeinfo, sptypes))
        if newstmt isa Expr
            if newstmt.head in (:quote, :inert)
                return newstmt
            end
        elseif newstmt isa GlobalRef && Core.Compiler.isdispatchelem(typ)
            return newstmt
        elseif newstmt isa Union{Int,UInt8,UInt16,UInt32,UInt64,Float16,Float32,Float64,String,QuoteNode}
            return newstmt
        elseif newstmt isa Base.Callable
            return newstmt
        end
        return Expr(:(::), newstmt, typ)
    end
    function sanitize(@nospecialize(x))
        x isa Expr && return Expr(x.head, Any[sanitize(a) for a in x.args]...)
        x isa QuoteNode && return QuoteNode(sanitize(x.value))
        x isa Union{Symbol,Core.SSAValue,Core.SlotNumber,Core.Argument,LineNumberNode,Core.PhiNode} && return x
        # a name of Julia's own modules prints as Base prints it; a program module's by its bare name (an operator infix)
        x isa GlobalRef && return Base.moduleroot(x.mod) === Core || Base.moduleroot(x.mod) === Base ? x : x.name
        return _TrimText(_trim_value_text(x))
    end
    local ctx = codeinfo.slotnames === nothing ? io :
        IOContext(io, :SOURCE_SLOTNAMES => Base.sourceinfo_slotnames(codeinfo))
    print(ctx, sanitize(map_types(Core.SSAValue(stmtidx), 0)))
    return nothing
end
# Julia's stack frames, as show_backtrace prints them (its numbered frames, each the call and its file and line), each
# frame's call by julia_text
@quarantine pin"precedent(julia: base/errorshow.jl:815 show_backtrace)" "a stack trace prints each frame numbered, its call and where" Base.StackTraces.StackFrame function _trim_frames(io::IO, frames::Vector{Base.StackTraces.StackFrame})::Nothing
    isempty(frames) && return nothing
    print(io, "\nStacktrace:")
    for (i, f) in enumerate(frames)
        local li = f.linfo
        li isa Core.CodeInstance && (li = li.def)
        local call = li isa Core.MethodInstance ? _trim_value_text(li) :
            li isa Method ? sprint(_jt_show_tuple_as_call, li.name, li.sig) : string(f.func)
        print(io, "\n [", i, "] ", call, f.inlined ? " [inlined]" : "", "\n   @ ", f.file, ":", f.line)
    end
    return nothing
end

# Backward SSA/slot origin tracer for TrimVerifier rejections (dev/CHARTER.md C6, C10): walks abstract/non-concrete
# operands of the offending statement back to their first root cause inside `codeinfo` — an unspecialized Function/Type
# parameter, an abstract struct field read, a non-const GlobalRef, a type-widening PhiNode, or an earlier SSA call that
# first produced the abstract type — without ever invoking a program's show (V7).
@quarantine pin"julia/Compiler/src/verifytrim.jl:103 verify_print_stmt" "backward SSA provenance for TrimVerifier rejections: traces abstract operands of the rejected statement (including upward caller hops, abstract-element container birth sites, pass-through PhiNode suppression, Union-in-Tuple/Struct tracing, and downward callee returns) with source file:line via nir_statement_frames" Core.Compiler.argextype function _trim_origin_provenance(
    io::IO,
    codeinst::Union{Nothing,Core.CodeInstance},
    codeinfo::Core.CodeInfo,
    sptypes::Vector{Core.Compiler.VarState},
    stmtidx::Int,
    ci_to_ir::IdDict{Core.CodeInstance,Core.CodeInfo} = IdDict{Core.CodeInstance,Core.CodeInfo}(),
    parents::IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}} = IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}}(),
)::Nothing
    local nstmts = length(codeinfo.code)
    (1 <= stmtidx <= nstmts) || return nothing
    local is_abstract(@nospecialize(t))::Bool = begin
        t === Union{} && return false
        Core.Compiler.isdispatchelem(t) && return false
        t isa Union && length(Base.uniontypes(t)) <= 4 && all(Core.Compiler.isdispatchelem, Base.uniontypes(t)) && return false
        return true
    end
    local abstract_param(@nospecialize(t), depth::Int = 0)::Union{Nothing,Type} = begin
        depth > 4 && return nothing
        t isa DataType || return nothing
        local ps = t.parameters
        for k in 1:length(ps)
            local p = ps[k]
            if p isa Type && p !== Union{}
                (p isa DataType && p <: Tuple && any(x -> !(x isa Type), p.parameters)) && continue
                if is_abstract(p)
                    return t
                end
                local nested = abstract_param(p, depth + 1)
                nested !== nothing && return nested
            end
        end
        return nothing
    end
    local ir_for_ci(ci::Core.CodeInstance)::Union{Nothing,Core.CodeInfo} = try
        local inf = get(ci_to_ir, ci, ci.inferred)
        inf isa Core.CodeInfo ? inf :
            ((inf isa String || inf isa Vector{UInt8}) ? Core.Compiler._uncompressed_ir(ci, inf) : nothing)
    catch
        nothing
    end
    local safe_type_in(ir::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(x)) = try
        Core.Compiler.widenconst(Core.Compiler.argextype(x, ir, sp))
    catch
        try
            if x isa Core.SSAValue && ir.ssavaluetypes isa Vector{Any} && 1 <= x.id <= length(ir.ssavaluetypes)
                Core.Compiler.widenconst(ir.ssavaluetypes[x.id])
            elseif x isa Core.Argument && ir.slottypes isa Vector{Any} && 1 <= x.n <= length(ir.slottypes)
                Core.Compiler.widenconst(ir.slottypes[x.n])
            elseif x isa Core.SlotNumber && ir.slottypes isa Vector{Any} && 1 <= x.id <= length(ir.slottypes)
                Core.Compiler.widenconst(ir.slottypes[x.id])
            elseif x isa QuoteNode
                typeof(x.value)
            elseif x isa GlobalRef
                Any
            else
                typeof(x)
            end
        catch
            Union{}
        end
    end
    local safe_type(@nospecialize(x)) = safe_type_in(codeinfo, sptypes, x)
    local stmt_operands(@nospecialize(st))::Vector{Any} = begin
        if st isa Expr
            if st.head === :invoke
                return length(st.args) >= 2 ? Any[st.args[2:end]...] : Any[]
            elseif st.head in (:call, :new, :splatnew)
                return Any[st.args...]
            end
        elseif st isa Core.PiNode
            return Any[st.val]
        end
        return Any[]
    end
    local stmt_loc_in(ci::Union{Nothing,Core.CodeInstance}, k::Int)::String = try
        ci === nothing && return ""
        local frs = nir_statement_frames(ci, k, Core.Compiler.TrimVerifier.ParentMap())
        isempty(frs) && return ""
        local f = frs[1]
        local fstr = f.file === Symbol("") ? "<unknown>" : basename(string(f.file))
        return " (@ $(fstr):$(f.line))"
    catch
        ""
    end
    local stmt_loc(k::Int)::String = stmt_loc_in(codeinst, k)
    local notes = String[]
    local seen_notes = Set{String}()
    local fallback_phi_notes = String[]
    local max_notes = 6
    local add_note!(msg::String) = begin
        if !(msg in seen_notes) && length(notes) < max_notes
            push!(seen_notes, msg)
            push!(notes, msg)
        end
        return nothing
    end

    local is_tainted_foldable(ci::Core.CodeInstance)::Bool = try
        ci.def isa Core.MethodInstance || return false
        local m = (ci.def::Core.MethodInstance).def
        m isa Method || return false
        local eo = Core.Compiler.decode_effects_override(m.purity)
        (eo.consistent && eo.effect_free && (eo.terminates_globally || eo.terminates_locally) && !eo.consistent_overlay) || return false
        return Core.Compiler.decode_effects(ci.ipo_purity_bits).nonoverlayed === Core.Compiler.ALWAYS_FALSE
    catch
        false
    end

    # Upward interprocedural walker for direct abstract Argument(n) or abstract-element container birth-site discovery
    local trace_upward_arg!(start_ci::Core.CodeInstance, start_arg::Int) = begin
        local cur_ci = start_ci
        local cur_arg = start_arg
        local visited_up = Base.IdSet{Core.CodeInstance}()
        for _ in 1:12
            cur_ci in visited_up && break
            push!(visited_up, cur_ci)
            local p = get(parents, cur_ci, nothing)
            p === nothing && break
            local caller_ci, call_idx = p
            local caller_ir = ir_for_ci(caller_ci)
            caller_ir isa Core.CodeInfo || break
            (1 <= call_idx <= length(caller_ir.code)) || break
            local call_st = caller_ir.code[call_idx]
            call_st isa Expr || break
            local arg_offset = call_st.head === :invoke ? 1 : 0
            local op_idx = arg_offset + cur_arg
            (1 <= op_idx <= length(call_st.args)) || break
            local op = call_st.args[op_idx]
            local sp_empty = Core.Compiler.VarState[]
            if op isa Core.Argument
                cur_ci = caller_ci
                cur_arg = op.n
                continue
            elseif op isa Core.SSAValue
                local op_t = safe_type_in(caller_ir, sp_empty, op)
                local txt = try
                    sprint(io2 -> _trim_print_stmt(io2, caller_ir, sp_empty, op.id; max_depth = 2))
                catch
                    "%$(op.id)"
                end
                length(txt) > 180 && (txt = first(txt, 177) * "...")
                add_note!("caller `$(julia_text(caller_ci.def))` passes %$(op.id) :: $(julia_text(op_t)) from `$(txt)`$(stmt_loc_in(caller_ci, op.id))")
                break
            else
                break
            end
        end
        return nothing
    end

    local trace_container_birth!(start_ci::Core.CodeInstance, container_t::Type) = begin
        local cname = julia_text(container_t)
        local cur_ci = start_ci
        local visited_up = Base.IdSet{Core.CodeInstance}()
        for _ in 1:12
            cur_ci in visited_up && break
            push!(visited_up, cur_ci)
            local p = get(parents, cur_ci, nothing)
            p === nothing && break
            local caller_ci, call_idx = p
            local spec = caller_ci.def isa Core.MethodInstance ? (caller_ci.def::Core.MethodInstance).specTypes : nothing
            local in_caller_sig = spec isa Type && occursin(cname, julia_text(spec))
            if in_caller_sig
                cur_ci = caller_ci
                continue
            end
            # First ancestor whose signature does not already contain container_t -> birth frame!
            local caller_ir = ir_for_ci(caller_ci)
            if caller_ir isa Core.CodeInfo && 1 <= call_idx <= length(caller_ir.code)
                local sp_empty = Core.Compiler.VarState[]
                local birth_k = 0
                local lo = max(1, call_idx - 80)
                for k in call_idx:-1:lo
                    local kt = safe_type_in(caller_ir, sp_empty, Core.SSAValue(k))
                    if kt isa DataType && (kt === container_t || occursin(cname, julia_text(kt)))
                        local st_k = caller_ir.code[k]
                        if st_k isa Expr && (st_k.head === :invoke || st_k.head === :new || st_k.head === :call)
                            birth_k = k
                        end
                    end
                end
                if birth_k > 0
                    local btxt = try
                        sprint(io2 -> _trim_print_stmt(io2, caller_ir, sp_empty, birth_k; max_depth = 2))
                    catch
                        "%$(birth_k)"
                    end
                    length(btxt) > 180 && (btxt = first(btxt, 177) * "...")
                    add_note!("container `$(cname)` first created in `$(julia_text(caller_ci.def))` at `$(btxt)`$(stmt_loc_in(caller_ci, birth_k))")
                else
                    add_note!("container `$(cname)` introduced in `$(julia_text(caller_ci.def))`$(stmt_loc_in(caller_ci, call_idx))")
                end
            else
                add_note!("container `$(cname)` introduced in `$(julia_text(caller_ci.def))`$(stmt_loc_in(caller_ci, call_idx))")
            end
            break
        end
        return nothing
    end

    local root_ops = stmt_operands(codeinfo.code[stmtidx])
    local work = Any[]
    for op in root_ops
        is_abstract(safe_type(op)) && push!(work, op)
    end
    if codeinst !== nothing
        local cur_f = codeinst
        local seen_f = Base.IdSet{Core.CodeInstance}()
        for _ in 1:8
            cur_f in seen_f && break
            push!(seen_f, cur_f)
            if is_tainted_foldable(cur_f)
                add_note!("`@assume_effects :foldable` method `$(julia_text(cur_f.def))` lost compile-time concrete-eval because `nonoverlayed` was tainted under WasmTarget's overlay table — add a `@consistent_overlay` delegating via `Core._call_in_world_total`")
                break
            end
            local pf = get(parents, cur_f, nothing)
            pf === nothing && break
            cur_f = pf[1]
        end
    end
    isempty(work) && isempty(notes) && return nothing
    local visited_ssa = Set{Int}()
    local visited_arg = Set{Int}()
    local traced_containers = Set{String}()
    local steps = 0
    while !isempty(work) && steps < 64 && length(notes) < max_notes
        steps += 1
        local cur = popfirst!(work)
        if cur isa Core.Argument || cur isa Core.SlotNumber
            local idx = cur isa Core.Argument ? cur.n : cur.id
            (idx in visited_arg) && continue
            push!(visited_arg, idx)
            local ct = safe_type(cur)
            local cparam = is_abstract(ct) ? nothing : abstract_param(ct)
            if is_abstract(ct)
                local sname = (codeinfo.slotnames !== nothing && 1 <= idx <= length(codeinfo.slotnames)) ?
                    string(codeinfo.slotnames[idx]) : "arg#$(idx)"
                local m_va = (codeinst !== nothing && codeinst.def isa Core.MethodInstance &&
                              (codeinst.def::Core.MethodInstance).def isa Method) ?
                              ((codeinst.def::Core.MethodInstance).def::Method) : nothing
                local is_va_param = m_va !== nothing && m_va.isva && idx == m_va.nargs &&
                                    ct isa DataType && ct <: Tuple && !isconcretetype(ct)
                if ct === Function
                    add_note!("unspecialized Function parameter `$(sname)` (specialize with `$(sname)::F where {F}` or a `@wasm_overlay`)")
                elseif ct === DataType || ct === Type || (ct isa UnionAll && ct <: Type)
                    add_note!("unspecialized $(julia_text(ct)) parameter `$(sname)` (specialize with `::Type{T} where {T}` or a `@wasm_overlay`)")
                elseif is_va_param
                    local va_detail = ""
                    local p = codeinst !== nothing ? get(parents, codeinst, nothing) : nothing
                    if p !== nothing
                        local caller_ci, call_idx = p
                        local caller_ir = ir_for_ci(caller_ci)
                        if caller_ir isa Core.CodeInfo && 1 <= call_idx <= length(caller_ir.code)
                            local call_st = caller_ir.code[call_idx]
                            if call_st isa Expr && (call_st.head === :invoke || call_st.head === :call)
                                local arg_offset = call_st.head === :invoke ? 1 : 0
                                local va_start = arg_offset + idx
                                if va_start <= length(call_st.args)
                                    local n_va = length(call_st.args) - va_start + 1
                                    local sp_empty = Core.Compiler.VarState[]
                                    local va_types = String[]
                                    for j in va_start:length(call_st.args)
                                        local vt = julia_text(safe_type_in(caller_ir, sp_empty, call_st.args[j]))
                                        vt in va_types || (length(va_types) < 4 && push!(va_types, vt))
                                    end
                                    if n_va > 1 && length(va_types) > 1
                                        va_detail = " (caller `$(julia_text(caller_ci.def))` passed $(n_va) mixed-type arguments: $(join(va_types, ", "))$(stmt_loc_in(caller_ci, call_idx)))"
                                    elseif n_va > 1
                                        va_detail = " (caller `$(julia_text(caller_ci.def))` passed $(n_va) varargs$(stmt_loc_in(caller_ci, call_idx)))"
                                    end
                                end
                            end
                        end
                    end
                    add_note!("varargs parameter `$(sname)::$(julia_text(ct))` widened by Julia's varargs specialization limit$(va_detail) — unify literal/argument types or pass a homogeneous tuple/array")
                else
                    add_note!("abstract parameter `$(sname)::$(julia_text(ct))`")
                end
                if !is_va_param && cur isa Core.Argument && codeinst !== nothing && !isempty(parents)
                    trace_upward_arg!(codeinst, idx)
                end
            elseif cparam !== nothing && codeinst !== nothing && !isempty(parents)
                local cname = julia_text(cparam)
                if !(cname in traced_containers)
                    push!(traced_containers, cname)
                    trace_container_birth!(codeinst, cparam)
                end
            end
        elseif cur isa Core.PiNode
            push!(work, cur.val)
        elseif cur isa GlobalRef
            local gt = safe_type(cur)
            is_abstract(gt) && add_note!("non-const global `$(_trim_value_text(cur))` :: $(julia_text(gt))")
        elseif cur isa Core.SSAValue
            local id = cur.id
            (1 <= id <= nstmts) || continue
            (id in visited_ssa) && continue
            push!(visited_ssa, id)
            local def = codeinfo.code[id]
            local dt = safe_type(cur)
            if def isa Core.PhiNode || def isa Core.PhiCNode
                local bts = String[]
                local branch_types = Any[]
                for j in eachindex(def.values)
                    isassigned(def.values, j) || continue
                    local bv = def.values[j]
                    local bty = safe_type(bv)
                    push!(branch_types, bty)
                    local bt = julia_text(bty)
                    bt in bts || push!(bts, bt)
                    if is_abstract(bty) || abstract_param(bty) !== nothing
                        push!(work, bv)
                    end
                end
                local dt_txt = julia_text(dt)
                local thint = (dt isa DataType && dt <: Tuple && !isconcretetype(dt)) ? " (runtime-length tuple; use fixed-length ntuple or Val(N))" : ""
                local kind_name = def isa Core.PhiNode ? "PhiNode" : "PhiCNode"
                local pmsg = "$(kind_name) %$(id) :: $(dt_txt) merges ($(join(bts, ", ")))$(stmt_loc(id))$thint"
                # Suppress pass-through PhiNodes (single identical abstract branch type) so they don't starve real roots
                local is_passthrough = length(bts) == 1 && bts[1] == dt_txt && any(is_abstract, branch_types)
                if !is_passthrough
                    add_note!(pmsg)
                elseif length(fallback_phi_notes) < 2
                    push!(fallback_phi_notes, pmsg)
                end
            elseif def isa Core.UpsilonNode
                isdefined(def, :val) && push!(work, def.val)
            elseif def isa GlobalRef
                add_note!("non-const global `$(_trim_value_text(def))` :: $(julia_text(dt)) at %$(id)$(stmt_loc(id))")
            elseif def isa Core.PiNode
                push!(work, def.val)
            elseif def isa Core.Argument || def isa Core.SlotNumber || def isa Core.SSAValue
                push!(work, def)
            elseif def isa Expr
                local is_getfield = def.head === :call && length(def.args) >= 3 &&
                    (def.args[1] === Core.getfield || (def.args[1] isa GlobalRef && def.args[1].name === :getfield &&
                        (def.args[1].mod === Core || def.args[1].mod === Base)))
                local is_mem_read = def.head === :call && length(def.args) >= 2 &&
                    (def.args[1] === Core.memoryrefget || def.args[1] === Core.memoryrefnew ||
                     (def.args[1] isa GlobalRef && def.args[1].name in (:memoryrefget, :memoryrefnew, :arrayref)))
                if is_getfield
                    local obj_t = safe_type(def.args[2])
                    local fld = def.args[3] isa QuoteNode ?
                        (def.args[3].value isa Symbol ? string(def.args[3].value) : _trim_value_text(def.args[3].value)) :
                        _trim_value_text(def.args[3])
                    if obj_t === Module
                        add_note!("non-const global `$(_trim_value_text(def.args[2])).$(fld)` :: $(julia_text(dt)) at %$(id)$(stmt_loc(id))")
                    elseif !is_abstract(obj_t)
                        local cparam = abstract_param(obj_t)
                        if cparam !== nothing
                            push!(work, def.args[2])
                            local cname = julia_text(cparam)
                            if codeinst !== nothing && !isempty(parents) && !(cname in traced_containers)
                                push!(traced_containers, cname)
                                trace_container_birth!(codeinst, cparam)
                            end
                        else
                            add_note!("abstract struct field `$(julia_text(obj_t)).$(fld)` :: $(julia_text(dt)) at %$(id)$(stmt_loc(id))")
                        end
                    else
                        push!(work, def.args[2])
                    end
                elseif is_mem_read
                    local container_op = def.args[2]
                    local ct = safe_type(container_op)
                    local cparam = abstract_param(ct)
                    if is_abstract(ct) || cparam !== nothing
                        push!(work, container_op)
                    else
                        local txt = try
                            sprint(io2 -> _trim_print_stmt(io2, codeinfo, sptypes, id; max_depth = 2))
                        catch
                            string(def.head)
                        end
                        length(txt) > 220 && (txt = first(txt, 217) * "...")
                        add_note!("stmt %$(id) :: $(julia_text(dt)) originates at `$(txt)`$(stmt_loc(id))")
                    end
                else
                    local sub_ops = stmt_operands(def)
                    local abs_subs = Any[a for a in sub_ops if is_abstract(safe_type(a))]
                    if isempty(abs_subs)
                        # Check for abstract-element containers passed into non-builtin helpers
                        local container_subs = Any[a for a in sub_ops if abstract_param(safe_type(a)) !== nothing]
                        # Check for Union-in-Tuple/Struct (e.g. Core.tuple with Union{Slice, Int64} from Core.ifelse)
                        local is_tuple_or_new = (def.head === :new) ||
                            (def.head === :call && length(def.args) >= 1 && (def.args[1] === Core.tuple ||
                                (def.args[1] isa GlobalRef && def.args[1].name === :tuple && def.args[1].mod === Core)))
                        local union_subs = is_tuple_or_new ? Any[a for a in sub_ops[2:end] if (local ut = safe_type(a); ut isa Union && !Core.Compiler.isdispatchelem(ut))] : Any[]
                        if !isempty(union_subs)
                            local ut_names = String[]
                            local src_hint = ""
                            for uo in union_subs
                                local un = julia_text(safe_type(uo))
                                un in ut_names || push!(ut_names, un)
                                if isempty(src_hint) && uo isa Core.SSAValue && 1 <= uo.id <= nstmts
                                    local utxt = try
                                        sprint(io2 -> _trim_print_stmt(io2, codeinfo, sptypes, uo.id; max_depth = 2))
                                    catch
                                        "%$(uo.id)"
                                    end
                                    length(utxt) > 120 && (utxt = first(utxt, 117) * "...")
                                    src_hint = " via `$(utxt)`$(stmt_loc(uo.id))"
                                end
                            end
                            add_note!("non-concrete $(julia_text(dt)) at %$(id) built from union operand(s) ($(join(ut_names, ", ")))$(src_hint) — specialize dim/index with Val(N) or branch before tuple construction")
                        elseif !isempty(container_subs) && !is_abstract(dt)
                            for cs in container_subs
                                push!(work, cs)
                            end
                        else
                            if id != stmtidx
                                local txt = try
                                    sprint(io2 -> _trim_print_stmt(io2, codeinfo, sptypes, id; max_depth = 2))
                                catch
                                    string(def.head)
                                end
                                length(txt) > 220 && (txt = first(txt, 217) * "...")
                                add_note!("stmt %$(id) :: $(julia_text(dt)) originates at `$(txt)`$(stmt_loc(id))")
                            end
                            for cs in container_subs
                                push!(work, cs)
                            end
                            # Downward 1-hop callee-return provenance: when a concrete-argument :invoke returns an abstract
                            # type, inspect the callee's ReturnNodes to expose the exact divergent/abstract return branches.
                            if def.head === :invoke && length(def.args) >= 1 && def.args[1] isa Core.CodeInstance
                                local callee_ci = def.args[1]::Core.CodeInstance
                                if is_tainted_foldable(callee_ci)
                                    add_note!("`@assume_effects :foldable` callee `$(julia_text(callee_ci.def))` lost compile-time concrete-eval because `nonoverlayed` was tainted under WasmTarget's overlay table — add a `@consistent_overlay` delegating via `Core._call_in_world_total`")
                                end
                                local callee_ir = ir_for_ci(callee_ci)
                                if callee_ir isa Core.CodeInfo
                                    local sp_empty = Core.Compiler.VarState[]
                                    local ret_types = String[]
                                    local ret_locs = String[]
                                    for (ridx, rst) in enumerate(callee_ir.code)
                                        rst isa Core.ReturnNode && isdefined(rst, :val) || continue
                                        local rty = safe_type_in(callee_ir, sp_empty, rst.val)
                                        local rt_s = julia_text(rty)
                                        rt_s in ret_types || push!(ret_types, rt_s)
                                        local rframes = try
                                            nir_statement_frames(callee_ci, ridx, Core.Compiler.TrimVerifier.ParentMap())
                                        catch
                                            Base.StackTraces.StackFrame[]
                                        end
                                        if !isempty(rframes) && length(ret_locs) < 3
                                            local rf = rframes[1]
                                            local rloc = "$(basename(string(rf.file))):$(rf.line)"
                                            rloc in ret_locs || push!(ret_locs, rloc)
                                        end
                                    end
                                    if !isempty(ret_types)
                                        local loc_str = isempty(ret_locs) ? "" : " at $(join(ret_locs, ", "))"
                                        add_note!("callee `$(julia_text(callee_ci.def))` returns $(julia_text(dt)) via ReturnNode(s): ($(join(ret_types, ", ")))$(loc_str)")
                                    end
                                end
                            end
                        end
                    else
                        for a in abs_subs
                            push!(work, a)
                        end
                    end
                end
            end
        end
    end
    if isempty(notes) && !isempty(fallback_phi_notes)
        append!(notes, fallback_phi_notes)
    end
    isempty(notes) && return nothing
    print(io, "\nProvenance (origin of abstract type):")
    for n in notes
        print(io, "\n  - ", n)
    end
    return nothing
end

# what the generator of a @generated function said, where it raised and so left the call with no code: Julia's inference catches the error and
# says nothing of it, and the call is then only one it could not resolve
@quarantine pin"julia/Compiler/src/utilities.jl:83 get_staged" "the error of a generator, which Julia's inference catches and ignores" Core.Compiler.call_get_staged function _generator_error(io::IO, @nospecialize(st), world::UInt)::Nothing
    st isa Core.PiNode && (st = st.val)
    st isa Expr && st.head === :(=) && (st = st.args[2])
    Meta.isexpr(st, :invoke) || return nothing
    local mi = st.args[1] isa Core.CodeInstance ? Core.Compiler.get_ci_mi(st.args[1]) : st.args[1]
    mi isa Core.MethodInstance && mi.def isa Method && isdefined(mi.def, :generator) && Base.may_invoke_generator(mi) || return nothing
    try
        Core.Compiler.call_get_staged(mi, world, nothing)
    catch e
        print(io, "\nThe generated function `", mi.def.name, "` raised an error as its code was made:\n  ", replace(first(sprint(showerror, e), 2000), "\n" => "\n  "))
    end
    return nothing
end

# one verifier error in Julia's own words, as juliac prints it (verify_print_error): its description, the statement
# and the stack frames, from the records the error keeps, each value by its text (_trim_value_text)
@quarantine pin"precedent(julia: Compiler/src/verifytrim.jl:110 verify_print_error)" "the verifier's text, from its own records" Base.sprint function _trim_text(
    e::TrimError,
    ci_to_ir::IdDict{Core.CodeInstance,Core.CodeInfo} = IdDict{Core.CodeInstance,Core.CodeInfo}(),
    parents::IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}} = IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}}(),
)::String
    return sprint() do io
        @exhaustive e.cause::TrimCause begin
            (c::TrimCallMissing) => begin
                print(io, c.record.desc, " from statement ")
                _trim_print_stmt(io, c.record.codeinfo, c.record.sptypes, c.record.stmtidx)
                _generator_error(io, c.record.codeinfo.code[c.record.stmtidx], e.codeinst === nothing ? Base.get_world_counter() : min(Base.get_world_counter(), e.codeinst.max_world))
                _trim_origin_provenance(io, e.codeinst, c.record.codeinfo, c.record.sptypes, c.record.stmtidx, ci_to_ir, parents)
                _trim_frames(io, e.frames)
            end
            (c::TrimCCallableMissing) => print(io, c.record.desc, " for ", _trim_value_text(c.record.sig), " => ", _trim_value_text(c.record.rt))
            (c::TrimEntryText) => print(io, c.text)
        end
    end
end

# Check whether a later TrimCallMissing reads either (a) an earlier error's SSA result in the same
# CodeInstance, or (b) an :invoke into a callee CodeInstance that already reported a fatal error.
@quarantine pin"julia/Compiler/src/verifytrim.jl:361 verify_typeinf_trim" "intra-procedural and callee-error SSA reachability check grouping cascading TrimVerifier errors caused by an earlier error while keeping OutsideSubset.errors intact" Base.Set function _trim_cascade_root(
    e::TrimError,
    prior_by_ci::IdDict{Core.CodeInstance,Vector{Tuple{Int,Int}}},
    errored_cis::IdDict{Core.CodeInstance,Int} = IdDict{Core.CodeInstance,Int}(),
)::Tuple{Int,Bool}
    local c = e.cause
    c isa TrimCallMissing || return (0, false)
    e.codeinst === nothing && return (0, false)
    local priors = get(prior_by_ci, e.codeinst, nothing)
    local prior_stmt_to_idx = (priors !== nothing && !isempty(priors)) ? Dict{Int,Int}(st => idx for (idx, st) in priors) : Dict{Int,Int}()
    local ci = c.record.codeinfo
    local nstmts = length(ci.code)
    (1 <= c.record.stmtidx <= nstmts) || return (0, false)
    local work = Any[]
    local push_ops!(@nospecialize(st)) = begin
        if st isa Expr
            local start = st.head === :invoke ? 2 : 1
            for j in start:length(st.args)
                push!(work, st.args[j])
            end
        elseif st isa Core.PiNode
            push!(work, st.val)
        end
        return nothing
    end
    push_ops!(ci.code[c.record.stmtidx])
    local seen = Set{Int}()
    local steps = 0
    local callee_hit = 0
    while !isempty(work) && steps < 64
        steps += 1
        local cur = popfirst!(work)
        if cur isa Core.PiNode
            push!(work, cur.val)
        elseif cur isa Core.SSAValue
            local id = cur.id
            local hit = get(prior_stmt_to_idx, id, 0)
            hit != 0 && return (hit, false)
            (1 <= id <= nstmts && !(id in seen)) || continue
            push!(seen, id)
            local st = ci.code[id]
            if callee_hit == 0 && st isa Expr && st.head === :invoke && length(st.args) >= 1 && st.args[1] isa Core.CodeInstance
                local ch = get(errored_cis, st.args[1]::Core.CodeInstance, 0)
                ch != 0 && (callee_hit = ch)
            end
            push_ops!(st)
        end
    end
    return callee_hit != 0 ? (callee_hit, true) : (0, false)
end

@quarantine pin"julia/Compiler/src/verifytrim.jl:361 verify_typeinf_trim" "the verifier's errors numbered as juliac prints them, as Julia's verify_typeinf_trim prints each; Julia differs: the text is returned as one String for the rejection, cascading same-function/callee errors and duplicate specializations at the same root site collapse to compact 1-line notes, and an entry with nothing to verify gives Julia's own text alone" Base.join function _trim_texts(
    errors::Vector{TrimError},
    ci_to_ir::IdDict{Core.CodeInstance,Core.CodeInfo} = IdDict{Core.CodeInstance,Core.CodeInfo}(),
    parents::IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}} = IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}}(),
)::String
    local prior_by_ci = IdDict{Core.CodeInstance,Vector{Tuple{Int,Int}}}()
    local errored_cis = IdDict{Core.CodeInstance,Int}()
    local seen_sites = Dict{Tuple{Symbol,Symbol,Int,String},Int}()
    local parts = String[]
    local n_roots = 0
    local n_siblings = 0
    local n_cascades = 0
    for (i, e) in enumerate(errors)
        local root, is_callee_cascade = _trim_cascade_root(e, prior_by_ci, errored_cis)
        if root != 0 && e.cause isa TrimCallMissing
            n_cascades += 1
            local c = e.cause::TrimCallMissing
            local stmt_s = sprint(io2 -> _trim_print_stmt(io2, c.record.codeinfo, c.record.sptypes, c.record.stmtidx; max_depth = 2))
            local kind_s = is_callee_cascade ? "cascading from callee #$root" : "cascading from #$root"
            push!(parts, "Verifier error #$i ($kind_s): $(c.record.desc) from statement $stmt_s")
            if e.codeinst !== nothing && !haskey(errored_cis, e.codeinst)
                errored_cis[e.codeinst] = root
            end
        elseif e.cause isa TrimCallMissing && !isempty(e.frames) && e.frames[1].file !== Symbol("") && e.frames[1].line > 0
            local c = e.cause::TrimCallMissing
            local fr1 = e.frames[1]
            local skey = (fr1.func, fr1.file, Int(fr1.line), c.record.desc)
            local first_i = get(seen_sites, skey, 0)
            if first_i != 0
                n_siblings += 1
                push!(parts, "Verifier error #$i (same root site as #$first_i: $(fr1.func) @ $(basename(string(fr1.file))):$(fr1.line)): $(c.record.desc)")
                if e.codeinst !== nothing
                    push!(get!(prior_by_ci, e.codeinst, Tuple{Int,Int}[]), (i, e.stmtidx))
                    haskey(errored_cis, e.codeinst) || (errored_cis[e.codeinst] = first_i)
                end
            else
                n_roots += 1
                seen_sites[skey] = i
                push!(parts, "Verifier error #$i: " * _trim_text(e, ci_to_ir, parents))
                if e.codeinst !== nothing
                    push!(get!(prior_by_ci, e.codeinst, Tuple{Int,Int}[]), (i, e.stmtidx))
                    haskey(errored_cis, e.codeinst) || (errored_cis[e.codeinst] = i)
                end
            end
        else
            n_roots += 1
            local prefix = @exhaustive e.cause::TrimCause begin
                TrimCallMissing => "Verifier error #$i: "
                TrimCCallableMissing => "Verifier error #$i: "
                TrimEntryText => ""
            end
            push!(parts, prefix * _trim_text(e, ci_to_ir, parents))
            if e.cause isa TrimCallMissing && e.codeinst !== nothing
                push!(get!(prior_by_ci, e.codeinst, Tuple{Int,Int}[]), (i, e.stmtidx))
                haskey(errored_cis, e.codeinst) || (errored_cis[e.codeinst] = i)
            end
        end
    end
    if length(errors) > 3 && (n_siblings > 0 || n_cascades > 0)
        pushfirst!(parts, "TrimVerifier summary: $(length(errors)) errors from $(n_roots) distinct root site(s) ($(n_siblings) sibling specialization(s), $(n_cascades) cascade(s))")
    end
    return rstrip(join(parts, "\n\n"))
end

"""
The program is Julia's, and Julia's verifier accepts it, but it cannot be built as written: a
judgment of WasmTarget's about the program, never Julia's verifier's, the user's to fix. `text` says
what and how (two exports sharing one name: rename one).

precedent(c: a linker refusing two definitions of one symbol, the program's error, not the
compiler's). Julia's differs: Julia accepts both definitions, and only the image they are compiled
into holds one name once.
"""
@quarantine pin"dart2wasm/lib/compile.dart:132 CFECompileTimeErrors" "the program cannot be built as written, the user's error to fix, as dart2wasm reports a program's compile-time errors apart from a crash; Julia differs: Julia accepts the program and its verifier passes it, so the judgment is WasmTarget's, and Julia has no checked exceptions, so a rejection's kind is a struct of the closed sum Rejection, thrown inside one RejectionError" Core.String struct ProgramError
    text::String
end

"""The module WasmTarget built is not valid wasm; `site` names where it was found."""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:20 ValidationError" "the module built is not valid wasm, found where it was, as wasm_builder's ValidationError reports an instruction that does not validate; Julia differs: Julia has no checked exceptions, so a rejection's kind is a struct of the closed sum Rejection, thrown inside one RejectionError" Core.String struct InvalidModule
    site::String
end

"""WasmTarget broke its own invariant; `site` names where."""
@quarantine pin"dart2wasm/lib/compile.dart:113 CFECrashError" "WasmTarget broke its own invariant, as dart2wasm reports a crash of its compiler apart from a program's errors; Julia differs: Julia has no checked exceptions, so a rejection's kind is a struct of the closed sum Rejection, thrown inside one RejectionError, naming the site" Core.String struct Internal
    site::String
end

"""
    Rejection

Why a compile stops: `Unported` and `Unquarantined` (a path that reaches a definition not yet
written: the dart definition it mirrors, or the Julia-only row it implements), `OutsideSubset`
(Julia's own trim verifier rejects the program), `ProgramError` (WasmTarget's judgment that the
program, which Julia accepts, cannot be built as written, the user's to fix), `InvalidModule` and
`Internal` (a defect of WasmTarget itself).

A closed sum by construction: a `@closed` `Union` of six concrete structs that subtype nothing,
so no other module can add a kind; a seventh kind is an edit of this line, and every `@exhaustive`
match over it, `_reason` first, then refuses the load until it has the seventh arm.

precedent(rust: enum + exhaustive match; dart: sealed class + exhaustive switch). Julia's differs:
a `Union` of concrete types where Rust declares an enum and dart a sealed hierarchy, and its
exhaustiveness checked when the package loads, since Julia checks no match at compile time.
"""
@quarantine pin"dart2wasm/lib/compile.dart:108 CompilationError" "the closed sum of a compile's rejections, as dart2wasm's CompilationError is the base of its compile's error results; Julia differs: a closed sum is a Union, since Julia has no sealed classes or enums, and its matches are checked exhaustive when the package loads" Core.Union @closed const Rejection = Union{Unported, Unquarantined, OutsideSubset, ProgramError, InvalidModule, Internal}

"""
    RejectionError(rejection, at)

The one exception a compile raises: its `Rejection` and `at`, the compile it stopped (the function
and argument types; the statement and its inline chain once code is generated, dev/MARCH.md 1.D).
"""
@quarantine pin"julia/base/boot.jl:369 ErrorException" "the one exception a compile raises, carrying its rejection and where it stopped, as Julia's ErrorException carries its message; Julia differs: Julia has no checked exceptions, so one exception type carries the closed sum" Core.Exception struct RejectionError <: Exception
    rejection::Rejection
    at::String
end

# why a rejection stops the compile: one arm per kind (dart's switch over a sealed class)
@quarantine pin"julia/Compiler/src/verifytrim.jl:110 verify_print_error" "why a rejection stops the compile, one text per kind, as the verifier's verify_print_error has one method per record it prints; Julia differs: the kinds are a closed sum matched by one @exhaustive switch, as dart switches over a sealed class, where the verifier dispatches" Base.string function _reason(r::Rejection)::String
    @exhaustive r::Rejection begin
        (u::Unported) => "unported: the dart definition $(u.anchor)"
        # the reason first, and last the part of WasmTarget that lacks it
        (q::Unquarantined) => (m = match(r"^(\S+ \S+): (.+)$"s, q.row); m === nothing ? "unported: the Julia-only definition $(q.row)" : "$(m[2]) (unported: the Julia-only definition $(m[1]))")
        (o::OutsideSubset) => "outside the strict subset: $(_trim_texts(o.errors, o.ci_to_ir, o.parents))"
        (p::ProgramError) => "the program's error: $(p.text)"
        (i::InvalidModule) => "invalid module at $(i.site)"
        (n::Internal) => "internal error at $(n.site)"
    end
end

@quarantine pin"julia/base/errorshow.jl:164 showerror" "the rejection's text, Julia's error display, as showerror prints an ErrorException's message; Julia differs: the text names the compile it stopped and the rejection's reason" Base.showerror Base.showerror(io::IO, e::RejectionError)::Nothing = print(io, "WasmTarget rejects ", e.at, ": ", _reason(e.rejection))

"""
    reject!(rejection, at) -> Union{}

Stop the compile `at` names with `rejection`.
"""
@quarantine pin"julia/base/error.jl:44 error" "a rejection stops the compile by throwing, as Julia's error throws its exception where it is called; Julia differs: the exception is RejectionError carrying a kind of the closed sum, never an ErrorException, and the function's type is Union{}" Core.throw reject!(r::Rejection, at::String)::Union{} = throw(RejectionError(r, at))

"""
    rejection_text(x) -> String

`x`'s text in a rejection, Julia's own text of it (src/julia/show.jl julia_text: `string(x)`, a program's binding never
read), inferred once over every value: a site that
interpolates a MethodInstance compiles Base's show of it (show_mi, and in it Compiler's
IRShow.debuginfo_firstline with its `linetable != nothing` on an untyped value), so a package's new
`==` method invalidated that site, and every compiled caller of it, though the text is built only on
the rejection's path (a `==(::T, ::Any)` re-compiled 1196 MethodInstances through nir_body_of and
nir_argument_type alone).

precedent(julia: src/rtutils.c:1496 jl_static_show, the runtime's printing of a value on an error
path, which no method's inference sees). Julia's differs: the text is Julia's own `string(x)`, its
call made where the caller's inference cannot specialize it.
"""
@quarantine pin"julia/src/rtutils.c:1496 jl_static_show" "a rejection's text of a value, printed where no caller infers its printing, as julia/src/rtutils.c:1496 jl_static_show prints one on an error path" Core.String @nospecializeinfer rejection_text(@nospecialize(x))::String = julia_text(x)

# The sum's load-time check: Rejection is a @closed sum (its kinds concrete, subtyping nothing),
# `_reason` an @exhaustive match over it, and every match over it names every kind (check_closed).
# A violation refuses the package's load.
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the closed sum Rejection's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:Rejection})::Int = check_sum_matched(@__MODULE__, :Rejection)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the closed sum TrimCause's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:TrimCause})::Int = check_sum_matched(@__MODULE__, :TrimCause)
construction_check(Val(:Rejection))
