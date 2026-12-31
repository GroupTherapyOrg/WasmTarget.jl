# Julia's UnionAll constructor (julia/src/jltypes.c:907 jl_type_unionall), the foreign call Julia's inliner makes of
# every UnionAll(v, t) whose v is a TypeVar (Compiler/src/ssair/inlining.jl:1745), ported over WasmTarget's type
# values: its entry, jl_type_unionall, is in src/julia/runtime/rtutils.jl's section of Julia's runtime, which the
# code generator calls for that foreign call (src/intrinsics.jl), and its parts are here. A value that is neither a type nor a type variable raises Julia's TypeError, `T where T<:S` is
# S, a body in which the variable does not occur is the body itself, and a body that mentions it a new UnionAll,
# each Julia's own answer. A type value's kind is read by its tag (jl_typetagis) and its parts by its kind's fields
# (src/julia/classes.jl _kind_instance_fields), as the runtime's type code reads them (src/runtime/common/type.jl).
# The new UnionAll (:950 jl_new_struct) is allocated at run time (jl_new_unionall), its nullability Julia's
# `Nothing <: U` (jl_unionall_nothing_subtype) and its egal Julia's structural egal_types (julia/src/builtins.c:167,
# jl_egal_types, which the egal arm calls for two UnionAlls through jl_egal_unionall). A Vararg is a value of no
# class of a closed world (src/julia/classes.jl type_value_unmade), so the C's Vararg arms meet none. precedent(dart: sdk/lib/_internal/wasm/common/type.dart:930
# _TypeUniverse.substituteTypeArgument makes a generic function type, a binder with its type parameters' bounds, at
# run time, `_FunctionType(...)`, compared by its structural == (:464)). Julia's differs: its UnionAll binds one
# variable, and its egal of two UnionAlls compares them up to renaming of that variable, its name kept.

"""
    jl_has_bound_typevars(t, v, shadowed) -> Bool

Whether the type variable `v` occurs free in `t` (julia/src/jltypes.c:220 jl_has_bound_typevars over the
environment {v} jl_has_typevar gives it): a type variable is `v` itself, unless a UnionAll binding `v` encloses it
(the C's environment rebinds `v` to itself there, typeenv_has_ne, read here as `shadowed`); a UnionAll's bounds are
walked outside its binder, its body inside; a DataType's parameters, each value; a Union's members; a Vararg's N
and T where defined; any other value holds none. A DataType's parameters are walked whatever its
hasfreetypevars, the C's shortcut, a field WasmTarget's DataType value does not hold (a parameter with no free
variable has no free `v`). Past the UnionAll loop a type variable reaches no arm and answers false, as the C's.

formal(dev/formal/HasBoundTypevars.tla) Correct: the walk answers whether v occurs free, over every term two levels deep
"""
@quarantine pin"julia/src/jltypes.c:220 jl_has_bound_typevars" "Julia's runtime tests whether a type mentions a type variable bound by an environment, walking the type's parts; jl_has_typevar's environment holds one variable" Core.TypeVar function jl_has_bound_typevars(@nospecialize(t::Any), v::TypeVar, shadowed::Bool)::Bool
    while true
        jl_typetagis(t, TypeVar) && return !shadowed && t === v
        while jl_typetagis(t, UnionAll)
            local ua = Runtime.unsafe_cast(UnionAll, t)
            local var = ua.var
            var.lb !== Union{} && jl_has_bound_typevars(var.lb, v, shadowed) && return true
            var.ub !== Any && jl_has_bound_typevars(var.ub, v, shadowed) && return true
            # Temporarily remove this var from env if necessary (the C's newenv binding it to itself)
            var === v && !shadowed && (shadowed = true)
            t = ua.body
        end
        @static if VERSION >= v"1.14-"
            # (Julia 1.14's types of one type value, a kind of their own each)
            jl_typetagis(t, Core.TypeEq) && (t = Runtime.unsafe_cast(Core.TypeEq, t).T; continue)
            jl_typetagis(t, Core.TypeEgal) && (t = Runtime.unsafe_cast(Core.TypeEgal, t).T; continue)
        end
        if jl_typetagis(t, DataType)
            local ps = Runtime.unsafe_cast(DataType, t).parameters
            for i in 1:length(ps)
                jl_has_bound_typevars(ps[i], v, shadowed) && return true
            end
            return false
        elseif jl_typetagis(t, Union)
            local u = Runtime.unsafe_cast(Union, t)
            jl_has_bound_typevars(u.a, v, shadowed) && return true
            t = u.b
        else
            # any other value holds none; a Vararg (the C's last arm, its T and N) is a value of no class of a
            # closed world (src/julia/classes.jl type_value_unmade refuses a type holding one), so none is met
            return false
        end
    end
end

# jl_has_typevar (julia/src/jltypes.c:273): whether `v` occurs free in `t`, the environment {v}
@quarantine pin"julia/src/jltypes.c:273 jl_has_typevar" "Julia's runtime tests whether a type mentions a type variable by jl_has_bound_typevars over the environment holding it alone" Core.TypeVar jl_has_typevar(@nospecialize(t::Any), v::TypeVar)::Bool =
    jl_has_bound_typevars(t, v, false)

# has_free_typevars: whether a variable no UnionAll around it binds occurs in `v`; `env` the variables bound, a chain
# svec(var, outer) innermost first. A DataType's parameters are walked whatever its hasfreetypevars, as jl_has_bound_typevars does
@quarantine pin"julia/src/jltypes.c:109 has_free_typevars" "Julia's runtime walks a type's parts for a variable nothing binds" Core.TypeVar function has_free_typevars(@nospecialize(v::Any), env::Union{Nothing,Core.SimpleVector})::Bool
    while true
        if jl_typetagis(v, TypeVar)
            local bound = env
            while bound !== nothing
                bound[1] === v && return false
                bound = bound[2]::Union{Nothing,Core.SimpleVector}
            end
            return true
        end
        while jl_typetagis(v, UnionAll)
            local ua = Runtime.unsafe_cast(UnionAll, v)
            local var = ua.var
            var.lb !== Union{} && has_free_typevars(var.lb, env) && return true
            var.ub !== Any && has_free_typevars(var.ub, env) && return true
            env = Core.svec(var, env)
            v = ua.body
        end
        @static if VERSION >= v"1.14-"
            # (Julia 1.14's types of one type value, a kind of their own each)
            jl_typetagis(v, Core.TypeEq) && (v = Runtime.unsafe_cast(Core.TypeEq, v).T; continue)
            jl_typetagis(v, Core.TypeEgal) && (v = Runtime.unsafe_cast(Core.TypeEgal, v).T; continue)
        end
        if jl_typetagis(v, DataType)
            local ps = Runtime.unsafe_cast(DataType, v).parameters
            for i in 1:length(ps)
                has_free_typevars(ps[i], env) && return true
            end
            return false
        elseif jl_typetagis(v, Union)
            local u = Runtime.unsafe_cast(Union, v)
            has_free_typevars(u.a, env) && return true
            v = u.b
        elseif !jl_typetagis(v, TypeVar) && !jl_typetagis(v, UnionAll)
            return false
        end
    end
end

# the foreign call Core.Typeof of a value a closure captures makes, where the value may be a type
@quarantine pin"julia/src/jltypes.c:158 jl_has_free_typevars" "Julia's runtime answers whether a type has a variable nothing binds" Base.Cint jl_has_free_typevars(@nospecialize(v::Any))::Cint =
    has_free_typevars(v, nothing)

"""
    jl_new_unionall(v, body, nullable) -> UnionAll

The new UnionAll jl_type_unionall makes where its body mentions `v` (julia/src/jltypes.c:950,
jl_new_struct(jl_unionall_type, v, body)): natively the runtime's own allocation (its call reaches :950, every
earlier arm answered before), in a module the allocation of the UnionAll class's struct (src/intrinsics.jl, the
new_unionall arm), its `var` and `body` Julia's fields and its isDeclaredNullable, the field every kind's layout
holds before Julia's (src/julia/classes.jl _kind_instance_fields), `nullable`: Julia's `Nothing <: U`
(jl_unionall_nothing_subtype), as a constant's is (src/constants.jl, encoded_nullability). Its `===` is Julia's
structural egal of two UnionAlls (jl_egal_unionall), its typeof the UnionAll kind.
"""
@quarantine pin"julia/src/jltypes.c:907 jl_type_unionall" "Julia's runtime makes a new UnionAll where jl_type_unionall's body mentions its variable; in a module the UnionAll class's struct is allocated, as Julia's jl_new_struct allocates jl_unionall_type's" Core.UnionAll @noinline jl_new_unionall(v::TypeVar, @nospecialize(body::Any), nullable::Bool)::UnionAll =
    ccall(:jl_type_unionall, Any, (Any, Any), v, body)::UnionAll

"""
    jl_unionall_nothing_subtype(v, body) -> Bool

Julia's `Nothing <: (body where v)` (julia/src/subtype.c:1419 subtype, the UnionAll on the right an existential
variable, :831 var_gt), the made UnionAll's isDeclaredNullable, over the positions where Nothing can meet the
type: a DataType holds Nothing exactly where it is Nothing or Any (Nothing's supertypes), Union{} never, a Union
where either member does (each branch its own environment), a UnionAll on the right by its body with its variable
existential. An existential variable `w` holds Nothing where var_gt's checks pass: Nothing <: w.ub (subtype_ccheck)
and, at the variable's exit, its lower bound joined with Nothing below its upper bound, which for a lower bound
Union{} or Nothing is Nothing <: w.ub again; a variable no UnionAll of the walk binds is var_gt's free arm,
subtype_left_var(Nothing, w.lb). The two arms that need Julia's full subtyping, an existential variable's other
lower bound and a free variable's lower bound, are the fatal gap, named (jl_nothing_subtype_var_gap).
"""
@quarantine pin"julia/src/subtype.c:831 var_gt" "Julia's subtyping of Nothing against a UnionAll answers each position by its kind, a variable on the right existential; WasmTarget ports that question alone, the made UnionAll's nullability" Core.TypeVar jl_unionall_nothing_subtype(v::TypeVar, @nospecialize(body::Any))::Bool =
    jl_nothing_subtype(body, Core.svec(v, nothing))

# the walk: `bound` the existential variables of the enclosing UnionAlls, a chain svec(var, outer) innermost first
@quarantine pin"julia/src/subtype.c:1419 subtype" "Julia's subtyping of Nothing answers a Union by either member and a UnionAll on the right by its body, its variable existential" Core.TypeVar function jl_nothing_subtype(@nospecialize(x::Any), @nospecialize(bound::Any))::Bool
    if jl_typetagis(x, DataType)
        local d = Runtime.unsafe_cast(DataType, x)
        return d === Nothing || d === Any
    elseif jl_typetagis(x, Union)
        local u = Runtime.unsafe_cast(Union, x)
        return jl_nothing_subtype(u.a, bound) || jl_nothing_subtype(u.b, bound)
    elseif jl_typetagis(x, UnionAll)
        local ua = Runtime.unsafe_cast(UnionAll, x)
        return jl_nothing_subtype(ua.body, Core.svec(ua.var, bound))
    elseif jl_typetagis(x, TypeVar)
        local w = Runtime.unsafe_cast(TypeVar, x)
        local e = bound
        while e !== nothing
            local pair = Runtime.unsafe_cast(Core.SimpleVector, e)
            if pair[1] === w
                local lb = w.lb
                return lb === Union{} || lb === Nothing ? jl_nothing_subtype(w.ub, bound) : jl_nothing_subtype_var_gap(w, true)
            end
            e = pair[2]
        end
        return jl_nothing_subtype_var_gap(w, false)
    end
    # Union{}, and no other value is a type
    return false
end

"""
    jl_nothing_subtype_var_gap(w, existential) -> Bool

The arms of `Nothing <: w` that need Julia's full subtyping (julia/src/subtype.c:831 var_gt): an existential
variable whose lower bound is neither Union{} nor Nothing (its exit's lb <: ub), and a free variable
(subtype_left_var(Nothing, w.lb)). Natively Julia's answer; in a module the fatal gap, named (src/intrinsics.jl).
"""
@quarantine pin"julia/src/subtype.c:831 var_gt" "Julia's subtyping of Nothing against a type variable needs its bounds' subtyping, which the runtime does not port: natively Julia's answer, in a module the fatal gap" Core.TypeVar @noinline jl_nothing_subtype_var_gap(w::TypeVar, existential::Bool)::Bool =
    existential ? (Nothing <: w.ub && w.lb <: w.ub) : Nothing <: w.lb

"""
    jl_egal_types(a, b, env, tvar_names) -> Bool

Julia's egal of two types (julia/src/builtins.c:167 egal_types), which jl_egal answers two UnionAlls by
(jl_egal__bitstag's jl_unionall_tag arm, egal_types(a, b, NULL, 1)): two values of one type tag; two DataTypes
by identity, else by their TypeName (jl_datatype_same_name) and their parameters; a type variable by the
environment, the variable the other side's enclosing UnionAll binds at the same place (`env` a chain
svec(var, val, outer) innermost first), an unbound one only itself; two UnionAlls by their variables' names
(tvar_names), their bounds, and their bodies with the variables paired; two Unions by their members; any other
value by jl_egal (a Vararg, egal_types' last arm, is a value of no class of a closed world). Identity is tested per kind (a DataType's and a type
variable's `===` a reference compare), so no comparison here calls jl_egal on two type values again.

formal(dev/formal/TypesEgal.tla) Agrees, AgreesAlpha: the walk answers Julia's egal of two types, up to renaming of bound variables
formal(dev/formal/DataTypeEgal.tla): Agrees, Ends: with the DataType arm (the TypeName through the class-id table, as many parameters, each pair) the walk answers Julia's egal_types on every pair, with no gap
"""
@quarantine pin"julia/src/builtins.c:167 egal_types" "Julia's egal of two types compares them structurally, a type variable by the environment of the UnionAlls enclosing it" Core.UnionAll function jl_egal_types(@nospecialize(a::Any), @nospecialize(b::Any), @nospecialize(env::Any), tvar_names::Bool)::Bool
    local ta = typeof(a)
    ta === typeof(b) || return false
    if ta === DataType
        local da = Runtime.unsafe_cast(DataType, a)
        local db = Runtime.unsafe_cast(DataType, b)
        da === db && return true
        jl_datatype_same_name(da, db) || return false
        local pa = da.parameters
        local pb = db.parameters
        length(pa) == length(pb) || return false
        for i in 1:length(pa)
            jl_egal_types(pa[i], pb[i], env, tvar_names) || return false
        end
        return true
    elseif ta === TypeVar
        local va = Runtime.unsafe_cast(TypeVar, a)
        local vb = Runtime.unsafe_cast(TypeVar, b)
        va === vb && return true
        local pe = env
        while pe !== nothing
            local entry = Runtime.unsafe_cast(Core.SimpleVector, pe)
            entry[1] === va && return entry[2] === vb
            pe = entry[3]
        end
        return false
    elseif ta === UnionAll
        local ua = Runtime.unsafe_cast(UnionAll, a)
        local ub = Runtime.unsafe_cast(UnionAll, b)
        tvar_names && ua.var.name !== ub.var.name && return false
        jl_egal_types(ua.var.lb, ub.var.lb, env, tvar_names) && jl_egal_types(ua.var.ub, ub.var.ub, env, tvar_names) || return false
        return jl_egal_types(ua.body, ub.body, Core.svec(ua.var, ub.var, env), tvar_names)
    elseif ta === Union
        local xa = Runtime.unsafe_cast(Union, a)
        local xb = Runtime.unsafe_cast(Union, b)
        return jl_egal_types(xa.a, xb.a, env, tvar_names) && jl_egal_types(xa.b, xb.b, env, tvar_names)
    end
    @static if VERSION >= v"1.14-"
        ta === Core.TypeEq && return jl_egal_types(Runtime.unsafe_cast(Core.TypeEq, a).T, Runtime.unsafe_cast(Core.TypeEq, b).T, env, tvar_names)
        ta === Core.TypeEgal && return jl_egal_types(Runtime.unsafe_cast(Core.TypeEgal, a).T, Runtime.unsafe_cast(Core.TypeEgal, b).T, env, tvar_names)
    end
    # jl_egal__bitstag: any other value, by Julia's egal of its class. egal_types' Vararg arm (builtins.c:212) has no
    # counterpart: a Vararg is a value of no class of a closed world (src/julia/classes.jl type_value_unmade refuses
    # a type holding one, Core.TypeofVararg), so none reaches run time
    return wasm_egal(a, b)
end

"""
    jl_datatype_same_name(a, b) -> Bool

Whether two DataTypes share their TypeName (`dta->name == dtb->name`, julia/src/builtins.c:177): natively their
`name` fields, in a module the closed world's table of each class's TypeName, indexed by the class id each
DataType value holds (src/intrinsics.jl, the datatype_same_name arm), since a DataType value's layout holds no
TypeName (src/julia/classes.jl _kind_instance_fields).

formal(dev/formal/DataTypeEgal.tla): NameTable: two classes' table indices are equal exactly when their TypeNames are, in every order the numbering iterates the classes
"""
@quarantine pin"julia/src/builtins.c:167 egal_types" "Julia compares two DataTypes' TypeNames; a WasmTarget DataType value holds its class id, the closed world's table maps each class id to its TypeName's index" Core.DataType @noinline jl_datatype_same_name(a::DataType, b::DataType)::Bool =
    a.name === b.name

"""
    jl_type_text(x, mode) -> String

What Julia's `show` writes for the type `x`: natively that. In a module (src/intrinsics.jl, the type_text arm) the text
Julia's own `show` gave when the module was compiled: a constant for a type the program names, and for a DataType only
run time knows the closed world's table of the type values' texts, indexed by the class id a DataType value holds, as
dart prints a type from its table of class names. Julia's differs in what the table holds: the whole text, since show
finds an alias (`Vector{Int64}`) by reading every name of every module the type mentions, which a module does not carry.
A Union or UnionAll only run time knows is found among the program's constants by identity; one made as it runs is
the fatal arm. `mode` is what the stream says
of `:compact`, the key the text turns on: 0 where it has none, 1 where it is true, 2 where it is false. The modes past
those are the type's names, which a module holds as text too: 3 its TypeName's `name`, 4 its `singletonname`, 5 the type
as a message writes it in a call's place (julia/base/show.jl:2552 show_signature_function), 6 its name with its module, 7 and 8 its name, or a TypeName's, as
Base.show_type_name writes it, `:compact` not true and true, 9 the type without its parameters, 10 its fields as a FieldError's
hint lists them (julia/base/errorshow.jl:1122 fielderror_listfields_hint_handler).
"""
@quarantine pin"dart2wasm/lib/types.dart:1424 RuntimeTypeInformation._getTypeNames" "dart prints a type from a table of its classes' names; Julia's text also turns on the aliases of every module the type mentions, so the table holds the text Julia's show writes" Base.show @noinline function jl_type_text(@nospecialize(x::Union{Type,Core.TypeName}), mode::Int64)::String
    mode == 0 && return sprint(Base.show, x)
    mode <= 2 && return sprint(Base.show, x; context = :compact => (mode == 1))
    local d = Base.unwrap_unionall(x)
    if mode == 5
        local parens = x isa UnionAll && !(d isa DataType && x === d.name.wrapper)
        return string(parens ? "(" : "", x, parens ? ")" : "")
    end
    mode == 9 && return d isa DataType ? string(d.name.wrapper) : ""
    if mode == 10
        d isa DataType && Base.datatype_fieldcount(d) !== nothing || return ""
        local names = fieldnames(d)
        return isempty(names) ? string("; ", d.name.wrapper, " has no fields at all.") : string(", available fields: ", join(map(k -> "`$k`", names), ", "))
    end
    mode >= 7 && return sprint(Base.show_type_name, d isa Core.TypeName ? d : (d::DataType).name; context = :compact => (mode == 8))
    d isa DataType || return ""
    return mode == 3 ? String(d.name.name) : mode == 4 ? String(d.name.singletonname) : string(d.name.module, '.', d.name.name)
end

# whether the DataType `t` is of the TypeName `name`, a constant of the program: its class among the classes of that name
# (src/intrinsics.jl, the typename_is arm)
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads a type's TypeName; a module holds each type's class" Core.TypeName @noinline jl_typename_is(t::DataType, name::Core.TypeName)::Bool =
    getfield(t, :name) === name

# What a TypeName says of the types it names, for a type only run time knows: a module holds no TypeName, whose record
# reaches every type of its name, so each fact is a table over the module's types, read by the class id a DataType value
# holds (src/intrinsics.jl, the typename_field arm); natively the field itself
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads a type's flags through its TypeName" Core.TypeName @noinline jl_typename_flags(t::DataType)::UInt8 =
    getfield(getfield(t, :name)::Core.TypeName, :flags)
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads a type's n_uninitialized through its TypeName" Core.TypeName @noinline jl_typename_n_uninitialized(t::DataType)::Int32 =
    getfield(getfield(t, :name)::Core.TypeName, :n_uninitialized)
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads a type's names through its TypeName" Core.TypeName @noinline jl_typename_names(t::DataType)::Core.SimpleVector =
    getfield(getfield(t, :name)::Core.TypeName, :names)
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads a type's module through its TypeName" Core.TypeName @noinline jl_typename_module(t::DataType)::Module =
    getfield(getfield(t, :name)::Core.TypeName, :module)

# the names of a type's fields, a named tuple's its first parameter and any other's its TypeName's: a table as those above are
@quarantine pin"julia/src/julia.h:1504 jl_field_names" "a type's field names, of a type only run time knows" Core.TypeName @noinline jl_field_names(t::DataType)::Core.SimpleVector =
    t.name === NamedTuple.body.body.name && (names = t.parameters[1]) isa Tuple ? Core.svec(names...) : getfield(getfield(t, :name)::Core.TypeName, :names)
# the position of a field from 0, -1 where a type has none of the name; a named tuple's names are among jl_field_names'
@quarantine pin"julia/src/datatype.c:1781 jl_field_index" "a field's position by its name, of a type and a name only run time knows" Core.FieldError @noinline function jl_field_index(@nospecialize(t::Any), @nospecialize(fld::Any), err::Int32)::Int32
    local st, name = t::DataType, fld::Symbol
    local fn = jl_field_names(st)
    for i in 1:length(fn)
        fn[i] === name && return (i - 1) % Int32
    end
    err != 0 && throw(FieldError(st, name))
    return Int32(-1)
end

# `fieldtype` of a type and a position only run time knows (src/julia/wasm_interpreter.jl _open_builtins!): the type is a
# DataType the closed world lists, its fields' types its own `types`, a tuple's its parameters, the last of which may
# stand for every field past it. A Union or a UnionAll, whose answer is a new type, is refused
# a field's type as get_fieldtype reads it; a type variable, of a type whose parameters are free, is refused
@quarantine pin"julia/src/builtins.c:1179 get_fieldtype" "a field's type is a type or a variable, which only a type with free parameters holds" Core.throw function field_type(@nospecialize(T::Any))::Type
    T isa Type || throw(ArgumentError("WasmTarget does not answer fieldtype of a Union or a type with free parameters made at run time"))
    return T
end
@quarantine pin"julia/src/builtins.c:1179 get_fieldtype" "a field's type of a type only run time knows" Core.throw @noinline function jl_get_fieldtype(@nospecialize(t::Any), i::Int64)::Type
    t isa Type || jl_type_error(:fieldtype, DataType, t)
    t isa DataType || throw(ArgumentError("WasmTarget does not answer fieldtype of a Union or a type with free parameters made at run time"))
    local tuple = jl_is_tuple_type(t)
    local types = tuple ? t.parameters : t.types
    local n = length(types)
    if tuple && n > 0 && i >= n
        local last = types[n]
        last isa Core.TypeofVararg && return isdefined(last, :T) ? field_type(last.T) : Any
    end
    1 <= i <= n || throw(BoundsError(t, i))
    return field_type(types[i])
end

# Julia's `body where v` (julia/src/jltypes.c:907 jl_type_unionall), the foreign call Julia's inliner makes of every
# UnionAll(v, t) whose v is a TypeVar (Compiler/src/ssair/inlining.jl:1745), which the code generator calls for it
# (src/intrinsics.jl), arm for arm: a value that is neither a type nor a type variable, Julia's TypeError("UnionAll",
# Type, body) (jl_type_error); `v` itself, `T where T<:S` normalized to its upper bound; a body in which `v` does not
# occur (src/julia/runtime/jltypes.jl jl_has_typevar), the body itself; else a new UnionAll (jl_new_unionall), its
# nullability Julia's `Nothing <: U` (jl_unionall_nothing_subtype). The C's first arm, a Vararg wrapped directly
# (:909), meets none: a Vararg is a value of no class of a closed world (src/julia/classes.jl type_value_unmade). In
# a closed world exactly where a statement of the program holds that foreign call (src/julia/subset.jl
# reached_runtime_ports), as dart's runtime member is compiled where the program reaches it
@quarantine pin"julia/src/jltypes.c:907 jl_type_unionall" "Julia's runtime wraps a type in a UnionAll over a type variable, normalizing the forms that need no new object" Core.UnionAll @noinline function jl_type_unionall(v::TypeVar, @nospecialize(body::Any))::Any
    jl_typetagis(body, Type) || jl_typetagis(body, TypeVar) || jl_type_error(:UnionAll, Type, body)
    # normalize `T where T<:S` => S
    body === v && return v.ub
    # where var doesn't occur in body just return body
    jl_has_typevar(body, v) || return body
    return jl_new_unionall(v, body, jl_unionall_nothing_subtype(v, body))::UnionAll
end

# Julia's egal of two UnionAlls (julia/src/builtins.c jl_egal__bitstag's jl_unionall_tag arm, egal_types(a, b,
# NULL, 1)), which the egal arm calls for two values of the UnionAll class, jl_type_unionall making one at run time
# (src/julia/runtime/jltypes.jl jl_new_unionall, jl_egal_types). In a closed world exactly where jl_type_unionall is,
# the one maker of a UnionAll at run time (src/julia/subset.jl reached_runtime_ports); elsewhere every UnionAll is one
# canonical constant and the egal arm's reference compare is Julia's answer
@quarantine pin"julia/src/builtins.c:167 egal_types" "Julia's runtime compares two UnionAlls structurally, egal_types with their variables' names" Core.UnionAll @noinline jl_egal_unionall(@nospecialize(a::Any), @nospecialize(b::Any))::Bool =
    jl_egal_types(a::UnionAll, b::UnionAll, nothing, true)

"""
    jl_type_identity_premise(d) -> Bool

Whether every DataType equal to `d` is `d` itself (src/julia/classes.jl types_equal_identity_premise): natively that
function, Julia's answer, in a module the closed world's table of each class's answer, indexed by the class id a
DataType value holds (src/intrinsics.jl, the type_identity_premise arm), as jl_datatype_same_name reads its TypeName's.
"""
@quarantine pin"julia/src/subtype.c:436 obviously_unequal" "Julia decides two types' equality by identity where obviously_unequal answers; a WasmTarget DataType value holds its class id, the closed world's table maps each class id to its premise" Core.DataType @noinline jl_type_identity_premise(d::DataType)::Bool =
    types_equal_identity_premise(d)


# Julia's type equality (julia/src/subtype.c:2353 jl_types_equal), Base's == of two types, where no key the
# compile-time cache splits answers (src/julia/classes.jl types_equal_cache, nothing): Julia's own first answers,
# identity (`a == b`), and obviously_unequal's where it decides by identity, two DataTypes one of which has the
# identity premise (types_equal_identity_premise, read by the class id the DataType value holds,
# jl_type_identity_premise), and Union{}, a singleton, equal to itself alone. Any other pair is Julia's mutual
# subtyping, of which its remaining code is "an interleaved version of jl_subtype(a, b) && jl_subtype(b, a)"
# (subtype.c:2364), the run-time subtype walk (jl_subtype above), which reads a UnionAll's from the module's
# tables of Julia's own answers (src/julia/runtime/rtutils.jl open_subtype). The answer is the
# declared Cint.
# In a closed world where a statement of the program is the foreign call jl_types_equal (src/julia/subset.jl
# reached_runtime_ports), which the types_equal arm calls where no key splits the operands
# formal(dev/formal/TypesEqualRuntime.tla) Agrees, LoudOnlyUnionAll, PremiseSound
@quarantine pin"julia/src/subtype.c:2353 jl_types_equal" "Julia's runtime answers two types' equality by identity first and by obviously_unequal where it decides, the rest by mutual subtyping, the runtime's walk (jl_subtype)" Core.DataType @noinline function jl_types_equal(@nospecialize(a::Any), @nospecialize(b::Any))::Int32
    local ta = typeof(a)
    local tb = typeof(b)
    if ta === DataType && tb === DataType
        local da = Runtime.unsafe_cast(DataType, a)
        local db = Runtime.unsafe_cast(DataType, b)
        da === db && return Int32(1)
        (jl_type_identity_premise(da) || jl_type_identity_premise(db)) && return Int32(0)
    elseif ta === Core.TypeofBottom || tb === Core.TypeofBottom
        # Union{}, one object: equal to itself alone, and unequal to a DataType of the premise (obviously_unequal's
        # `b == jl_bottom_type` against a DataType, subtype.c:451)
        ta === tb && return Int32(1)
        ta === DataType && jl_type_identity_premise(Runtime.unsafe_cast(DataType, a)) && return Int32(0)
        tb === DataType && jl_type_identity_premise(Runtime.unsafe_cast(DataType, b)) && return Int32(0)
    end
    return Int32(jl_subtype(Runtime.unsafe_cast(Type, a), Runtime.unsafe_cast(Type, b)) &&
                 jl_subtype(Runtime.unsafe_cast(Type, b), Runtime.unsafe_cast(Type, a)))
end

"""
    jl_type_hash(v) -> UInt

Julia's hash of a type (julia/src/jltypes.c:1779 jl_type_hash, type_hash at :1742 with `failed` 0), Base's
`_jl_type_hash` (julia/base/hashing.jl:32), the foreign call jl_type_hash: a UnionAll by its body unwrapped; a
DataType its stored hash (`dt->hash`), and where that is 0 the 0 type_hash returns as it sets `failed`; a type
variable its upper bound's; a Union the 0 type_hash returns as it sets `failed`. The DataType's stored hash is read
from the closed world's table by the class id the DataType value holds (jl_datatype_hash_of), the compiling process's
hash (src/julia/runtime/hashing.jl datatype_hash's reading). Its last arm, jl_object_id of any other value, Union{} alone
reaches (jl_object_id_of_type). In a closed world where
a statement of the program is the foreign call jl_type_hash (src/julia/subset.jl reached_runtime_ports), which the
code generator lowers to a call of this port (src/intrinsics.jl, the type_hash arm).
"""
@quarantine pin"julia/src/jltypes.c:1779 jl_type_hash" "Julia's runtime hashes a type by its DataType's stored hash, a Union as failed, any other value by its object id" Core.DataType @noinline function jl_type_hash(@nospecialize(v::Any))::UInt
    local uw = v
    while typeof(uw) === UnionAll
        uw = Runtime.unsafe_cast(UnionAll, uw).body
    end
    local tu = typeof(uw)
    tu === DataType && return UInt(jl_datatype_hash_of(Runtime.unsafe_cast(DataType, uw)))
    tu === TypeVar && return jl_type_hash(Runtime.unsafe_cast(TypeVar, uw).ub)
    tu === Union && return UInt(0)
    @static if VERSION >= v"1.14-"
        tu === Core.TypeEq || tu === Core.TypeEgal ? jl_error("WasmTarget: the hash of a type of one type value, made as the program ran") : nothing
    end
    # Union{}, type_hash's last arm: its jl_object_id, of which the C function's `unsigned` keeps the low half
    return UInt(jl_object_id_of_type(v) % UInt32)
end

"""
    jl_datatype_hash_of(d) -> UInt32

A DataType's stored hash (julia/src/julia.h jl_datatype_t's `hash`): in a module the closed world's table of each
class's hash, the compiling process's (src/julia/runtime/hashing.jl datatype_hash), indexed by the class id a
DataType value holds (src/intrinsics.jl, the datatype_hash_of arm); natively the field itself.
"""
@quarantine pin"julia/src/jltypes.c:1742 type_hash" "Julia reads a DataType's stored hash; a WasmTarget DataType value holds its class id, the closed world's table maps each class id to its hash" Core.DataType @noinline jl_datatype_hash_of(d::DataType)::UInt32 =
    reinterpret(UInt32, getfield(d, :hash))

"""
    jl_object_id_of_type(v) -> UInt

The object id of a type, and of a SimpleVector, a type's parameters among them (julia/src/builtins.c:489 jl_object_id_): a DataType's
is read from the closed world's table by the class id its value holds, the compiling process's answer; a Union's and Union{}'s that
of an immutable (immut_id_), its type's hash mixed with each field's id; a UnionAll's that of its body with its variables counted from
the inside (type_object_id_), as `===` compares two; a TypeVar's its identity's; a SimpleVector's its elements' in turn
(:335 hash_svec). The port of the foreign call jl_object_id, which jl_object_id (src/julia/runtime/hashing.jl) and Base make of these.
"""
@quarantine pin"julia/src/builtins.c:489 jl_object_id_" "a type's object id is made of its hash and its parts' ids, a SimpleVector's of its elements'" Core.SimpleVector @noinline function jl_object_id_of_type(@nospecialize(v::Any))::UInt
    local kind = typeof(v)
    if kind === DataType
        local d = Runtime.unsafe_cast(DataType, v)
        return UInt(jl_object_id_low(d)) | UInt(jl_object_id_high(d)) << 32
    elseif kind === Union
        local u = Runtime.unsafe_cast(Union, v)
        return bitmix(bitmix(datatype_hash(Union), jl_object_id_of_type(u.a)), jl_object_id_of_type(u.b))
    elseif kind === UnionAll
        return type_object_id_(v, nothing)
    elseif kind === TypeVar
        return jl_object_id_identity(Runtime.unsafe_cast(TypeVar, v))
    elseif kind === Core.SimpleVector
        local s = Runtime.unsafe_cast(Core.SimpleVector, v)
        local h = UInt(0)
        for i in 1:length(s)
            h = bitmix(h, isassigned(s, i) ? jl_object_id(s[i]) : UInt(0))
        end
        return h
    end
    @static if VERSION >= v"1.14-"
        # Julia 1.14's types of one type value, immutable structs of one field
        kind === Core.TypeEq && return bitmix(datatype_hash(Core.TypeEq), jl_object_id_of_type(Runtime.unsafe_cast(Core.TypeEq, v).T))
        kind === Core.TypeEgal && return bitmix(datatype_hash(Core.TypeEgal), jl_object_id_of_type(Runtime.unsafe_cast(Core.TypeEgal, v).T))
    end
    kind === Core.TypeofBottom || jl_error("the object id of a value of the runtime's own")
    return ~datatype_hash(Core.TypeofBottom)
end

# a variable of a UnionAll around the type being hashed, and those around it
@quarantine pin"julia/src/builtins.c:352 jl_varidx_t" "the variables a type's hash counts from the inside" Core.TypeVar struct VarIdx
    var::TypeVar
    prev::Union{Nothing,VarIdx}
end
# the hash of a type inside a UnionAll: a variable bound there by its place, so two that differ in their variables' objects alone hash alike
@quarantine pin"julia/src/builtins.c:354 type_object_id_" "a UnionAll's object id counts its variables from the inside" Core.UnionAll function type_object_id_(@nospecialize(v::Any), env::Union{Nothing,VarIdx})::UInt
    local kind = typeof(v)
    if kind === TypeVar
        local pe = env
        local i = 0
        while pe !== nothing
            pe.var === v && return UInt((i << 8) + 42)
            i += 1
            pe = pe.prev
        end
        return jl_object_id_identity(Runtime.unsafe_cast(TypeVar, v))
    elseif kind === Union
        local u = Runtime.unsafe_cast(Union, v)
        return bitmix(bitmix(datatype_hash(Union), type_object_id_(u.a, env)), type_object_id_(u.b, env))
    elseif kind === UnionAll
        local w = Runtime.unsafe_cast(UnionAll, v)
        local h = bitmix(bitmix(wasm_symbol_hash(w.var.name), type_object_id_(w.var.lb, env)), type_object_id_(w.var.ub, env))
        return bitmix(h, type_object_id_(w.body, VarIdx(w.var, env)))
    elseif kind === DataType
        local d = Runtime.unsafe_cast(DataType, v)
        isconcretetype(d) && return jl_object_id_of_type(d)
        local h = ~(UInt(jl_typename_hash_low(d)) | UInt(jl_typename_hash_high(d)) << 32)
        local ps = d.parameters
        for i in 1:length(ps)
            h = bitmix(h, type_object_id_(ps[i], env))
        end
        return h
    elseif kind === Core.TypeofVararg
        local va = Runtime.unsafe_cast(Core.TypeofVararg, v)
        return bitmix(type_object_id_(isdefined(va, :T) ? va.T : Any, env), type_object_id_(isdefined(va, :N) ? va.N : nothing, env))
    end
    return jl_object_id(v)
end
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads the low word of a type's name's hash through its TypeName" Core.TypeName @noinline jl_typename_hash_low(t::DataType)::UInt32 =
    (getfield(getfield(t, :name)::Core.TypeName, :hash) % UInt) % UInt32
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "Julia reads the high word of a type's name's hash through its TypeName" Core.TypeName @noinline jl_typename_hash_high(t::DataType)::UInt32 =
    ((getfield(getfield(t, :name)::Core.TypeName, :hash) % UInt) >> 32) % UInt32
@quarantine pin"julia/src/builtins.c:489 jl_object_id_" "the low word of a DataType's object id, of a type only run time knows" Base.objectid @noinline jl_object_id_low(d::DataType)::UInt32 = objectid(d) % UInt32
@quarantine pin"julia/src/builtins.c:489 jl_object_id_" "the high word of a DataType's object id, of a type only run time knows" Base.objectid @noinline jl_object_id_high(d::DataType)::UInt32 = (objectid(d) >> 32) % UInt32

# ---- Julia's union decisions (julia/src/subtype.c:28-215, :1817-1860) ------------------------------------------------
# jl_subtype decides each Union it meets at a covariant position (a side's top, a tuple's field, recursively) by one
# member, the left side's for every choice and the right side's for some (forall_exists_subtype over exists_subtype),
# each decision a bit of its side's stack, so Tuple{Union{A,B}} <: Union{Tuple{A},Tuple{B}} holds. The run-time subtype
# test walks under them (src/runtime/common/type.jl _TypeUniverse_is_subtype); dart's isSubtype meets no Union (a
# nullable type is no union of members), so the decisions and their loops are Julia's, ported here.
# formal(dev/formal/TypeSubtype.tla): Agrees, Fueled

"""
    JlUnionState(depth, more, used, stack)

One side's union decisions in a subtype walk (julia/src/subtype.c:53 jl_unionstate_t): `depth` the decisions the walk
has read, `more` the deepest one read as 0 (a choice left to try, 0 for none), `used` the decisions the stack holds,
`stack` their bits, a Union's `b` member where set. Julia's stack is 32-bit words chained past 512 bits; here one
vector, grown as Julia chains a word.
"""
@quarantine pin"julia/src/subtype.c:53 jl_unionstate_t" "Julia's subtyping decides each Union it meets by a bit of one stack per side, which dart's isSubtype, meeting no union, has no counterpart of" Base.Vector mutable struct JlUnionState
    depth::Int32
    more::Int32
    used::Int32
    stack::Vector{Bool}
end

"""
    JlStEnv(Lunions, Runions)

A subtype walk's environment (julia/src/subtype.c:119 jl_stenv_t), its sides' union decisions: `Lunions` the left's,
`Runions` the right's. Julia's holds the type variables' bindings too, which this walk never needs:
a UnionAll's answers are Julia's own, from the module's tables (src/julia/runtime/rtutils.jl open_subtype).
"""
@quarantine pin"julia/src/subtype.c:119 jl_stenv_t" "Julia's subtype walk carries its two sides' union decisions in its environment, where dart's isSubtype carries its type parameters' environments" WasmTarget.JlUnionState struct JlStEnv
    Lunions::JlUnionState
    Runions::JlUnionState
end

@quarantine pin"julia/src/subtype.c:140 statestack_get" "a union decision is one bit of its side's stack" Base.getindex statestack_get(st::JlUnionState, i::Int32)::Bool =
    getindex(st.stack, Int(i) + 1)

@quarantine pin"julia/src/subtype.c:154 statestack_set" "a union decision is set as one bit of its side's stack, the stack grown where Julia chains a word" Base.push! function statestack_set(st::JlUnionState, i::Int32, val::Bool)::Nothing
    while length(st.stack) <= i
        push!(st.stack, false)
    end
    st.stack[Int(i) + 1] = val
    return nothing
end

# the next choice of a side's decisions, or false past its last (julia/src/subtype.c:174)
@quarantine pin"julia/src/subtype.c:174 next_union_state" "Julia's loops try a side's next union decisions by setting the deepest decision read as 0" Base.:- function next_union_state(e::JlStEnv, R::Bool)::Bool
    local state = R ? e.Runions : e.Lunions
    state.more == Int32(0) && return false
    # reset `used` and let `pick_union_decision` clean the stack
    state.used = state.more
    statestack_set(state, state.used - Int32(1), true)
    return true
end

# the next decision of a side, a fresh one 0 (julia/src/subtype.c:185)
@quarantine pin"julia/src/subtype.c:185 pick_union_decision" "Julia's walk reads each union decision from its side's stack, a decision past the stack a fresh 0" Base.:+ function pick_union_decision(e::JlStEnv, R::Bool)::Bool
    local state = R ? e.Runions : e.Lunions
    if state.depth >= state.used
        statestack_set(state, state.used, false)
        state.used = state.used + Int32(1)
    end
    local ui = statestack_get(state, state.depth)
    state.depth = state.depth + Int32(1)
    ui || (state.more = state.depth)   # memorize that this was the deepest available choice
    return ui
end

# a Union's member by a side's decisions, decided until a member that is no Union (julia/src/subtype.c:199)
@quarantine pin"julia/src/subtype.c:199 pick_union_element" "Julia's walk takes a Union's member by its side's decisions, a or b, until one that is no Union" Core.Union function pick_union_element(u::Union, e::JlStEnv, R::Bool)::Type
    local x = u
    while true
        local m = pick_union_decision(e, R) ? x.b : x.a
        jl_typetagis(m, Union) || return Runtime.unsafe_cast(Type, m)
        x = Runtime.unsafe_cast(Union, m)
    end
end

# whether `x` is a member of the Union `u` as written, every member of `x` where it is one (julia/src/subtype.c:519);
# obviously_egal of two type values of a closed world is their identity, Julia's type cache holding one object per type
@quarantine pin"julia/src/subtype.c:519 obviously_in_union" "Julia's walk answers a type that is a member of a Union on the right before deciding it" Core.Union function obviously_in_union(@nospecialize(u::Any), @nospecialize(x::Any))::Bool
    if jl_typetagis(x, Union)
        local xu = Runtime.unsafe_cast(Union, x)
        return obviously_in_union(u, xu.a) && obviously_in_union(u, xu.b)
    end
    if jl_typetagis(u, Union)
        local uu = Runtime.unsafe_cast(Union, u)
        return obviously_in_union(uu.a, x) || obviously_in_union(uu.b, x)
    end
    return u === x
end

# some choice of the right side's decisions under the left's answers true (julia/src/subtype.c:1817)
@quarantine pin"julia/src/subtype.c:1817 exists_subtype" "Julia's subtyping holds where some choice of the right side's union decisions answers true" WasmTarget.next_union_state function exists_subtype(x::Type, y::Type, e::JlStEnv)::Bool
    e.Runions.used = Int32(0)
    while true
        e.Runions.depth = Int32(0)
        e.Runions.more = Int32(0)
        e.Lunions.depth = Int32(0)
        e.Lunions.more = Int32(0)
        Runtime._TypeUniverse_is_subtype(x, y, e) && return true
        next_union_state(e, true) || return false
    end
end

# every choice of the left side's decisions has some of the right's (julia/src/subtype.c:1841)
@quarantine pin"julia/src/subtype.c:1841 forall_exists_subtype" "Julia's subtyping holds where every choice of the left side's union decisions has one of the right's that answers true" WasmTarget.exists_subtype function forall_exists_subtype(x::Type, y::Type, e::JlStEnv)::Bool
    e.Lunions.used = Int32(0)
    while true
        exists_subtype(x, y, e) || return false
        next_union_state(e, false) || return true
    end
end

"""
    jl_subtype(x, y) -> Bool

Julia's `x <: y` of two type values (julia/src/subtype.c:2280 jl_subtype_env with no environment): its fast answers,
`y` Any, `x` Union{} or `x === y`, then forall_exists_subtype under fresh decisions. Julia's jl_obvious_subtype, a
faster answer agreeing with the walk's, is not ported: the walk answers alike.
"""
@quarantine pin"julia/src/subtype.c:2280 jl_subtype_env" "Julia's subtyping of two types runs its walk inside its loops over the union decisions, from a fresh environment" WasmTarget.forall_exists_subtype function jl_subtype(x::Type, y::Type)::Bool
    (y === Any || jl_typetagis(x, Core.TypeofBottom) || x === y) && return true
    return forall_exists_subtype(x, y, JlStEnv(JlUnionState(Int32(0), Int32(0), Int32(0), Bool[]),
                                               JlUnionState(Int32(0), Int32(0), Int32(0), Bool[])))
end
