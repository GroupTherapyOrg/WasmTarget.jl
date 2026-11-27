# ---- tests/language/class_modifiers: fields reached through base, final, interface, sealed and mixin class hierarchies ----
# dart's base, final, interface and sealed modifiers and its mixin class rules are static rules: they decide which
# declarations compile and change nothing a running program sees, so each file's runtime checks are the values its
# instances' fields hold. A dart class is a Julia type: abstract when it is abstract, sealed or has subclasses
# (Julia cannot subtype a concrete type), the instantiated class a mutable struct below it holding every field its
# instances have, made by a constructor of no arguments that stores the declaring class's initializer. `implements`
# is subtyping too, the implementing class declaring its own field. A field's getter is a function whose argument is
# the receiver, one method on each class that declares the field, so a read reaches the declaration dart's lookup
# finds. A mixin is an abstract type, `Object with M` M's own type, and an application over another superclass an
# abstract type below that superclass with M's getter copied onto it, as the CFE's mixin transformation copies M's
# members into the application class; an `on` clause adds nothing a run sees. A typedef is a const naming the type,
# and a part file is the same library. Each receiver passes through a one-element tuple indexed by the argument
# (n = 1) so its field is read at run time. An enum's index (dart's EnumInside.x.index) is not ported: a unit
# defines no enum.
_cm_hide(x, n::Int64) = (x,)[n]

# base/base_class_base_subtype: base subclasses extending, implementing and mixing in a base class or mixin
abstract type _CmBbsBaseClass end
abstract type _CmBbsA <: _CmBbsBaseClass end
abstract type _CmBbsB <: _CmBbsBaseClass end
abstract type _CmBbsBaseMixin end
abstract type _CmBbsAMixin <: _CmBbsBaseMixin end
abstract type _CmBbsBMixin <: _CmBbsBaseMixin end
mutable struct _CmBbsAConcrete <: _CmBbsA
    foo::Int64
end
mutable struct _CmBbsBConcrete <: _CmBbsB
    foo::Int64
end
mutable struct _CmBbsAMixinConcrete <: _CmBbsAMixin
    foo::Int64
end
mutable struct _CmBbsBMixinConcrete <: _CmBbsBMixin
    foo::Int64
end
_CmBbsAConcrete() = _CmBbsAConcrete(0)
_CmBbsBConcrete() = _CmBbsBConcrete(1)
_CmBbsAMixinConcrete() = _CmBbsAMixinConcrete(0)
_CmBbsBMixinConcrete() = _CmBbsBMixinConcrete(0)
_cm_bbs_foo(c::_CmBbsBaseClass) = c.foo
_cm_bbs_foo(b::_CmBbsB) = b.foo
_cm_bbs_foo(m::_CmBbsBaseMixin) = m.foo
_cm_bbs_main(n::Int64) = _dw_facts(_cm_bbs_foo(_cm_hide(_CmBbsAConcrete(), n)), _cm_bbs_foo(_cm_hide(_CmBbsBConcrete(), n)),
                                   _cm_bbs_foo(_cm_hide(_CmBbsAMixinConcrete(), n)), _cm_bbs_foo(_cm_hide(_CmBbsBMixinConcrete(), n)))

# base/base_class_extend_lib, used by base_class_extend and base_class_extend_outside
abstract type _CmBelBaseClass end
abstract type _CmBelA <: _CmBelBaseClass end
mutable struct _CmBelB <: _CmBelBaseClass
    foo::Int64
end
_CmBelB() = _CmBelB(0)
_cm_bel_foo(c::_CmBelBaseClass) = c.foo
# base_class_extend: AImpl extends the library's abstract A
mutable struct _CmBceAImpl <: _CmBelA
    foo::Int64
end
_CmBceAImpl() = _CmBceAImpl(0)
_cm_bce_main(n::Int64) = _dw_facts(_cm_bel_foo(_cm_hide(_CmBceAImpl(), n)), _cm_bel_foo(_cm_hide(_CmBelB(), n)))
# base_class_extend_outside: base subclasses outside the library extending its BaseClass
abstract type _CmBcoAOutside <: _CmBelBaseClass end
mutable struct _CmBcoAOutsideImpl <: _CmBcoAOutside
    foo::Int64
end
mutable struct _CmBcoBOutside <: _CmBelBaseClass
    foo::Int64
end
_CmBcoAOutsideImpl() = _CmBcoAOutsideImpl(0)
_CmBcoBOutside() = _CmBcoBOutside(0)
_cm_bco_main(n::Int64) = _dw_facts(_cm_bel_foo(_cm_hide(_CmBcoAOutsideImpl(), n)), _cm_bel_foo(_cm_hide(_CmBcoBOutside(), n)))

# base/base_class_implement_lib, used by base_class_implement: AImpl implements the abstract A, B implements BaseClass
abstract type _CmBilBaseClass end
abstract type _CmBilA <: _CmBilBaseClass end
mutable struct _CmBilAImpl <: _CmBilA
    foo::Int64
end
mutable struct _CmBilB <: _CmBilBaseClass
    foo::Int64
end
_CmBilAImpl() = _CmBilAImpl(1)
_CmBilB() = _CmBilB(1)
_cm_bil_foo(c::_CmBilBaseClass) = c.foo
_cm_bil_foo(c::_CmBilAImpl) = c.foo
_cm_bil_foo(c::_CmBilB) = c.foo
_cm_bci_main(n::Int64) = _dw_facts(_cm_bil_foo(_cm_hide(_CmBilAImpl(), n)), _cm_bil_foo(_cm_hide(_CmBilB(), n)))

# base/base_class_mixin_on_lib and base_class_mixin_on: base mixins on BaseClass and BaseMixin applied over the
# library's classes, each application an abstract type below its superclass, each concrete class its own field
abstract type _CmBmoBaseClass end
abstract type _CmBmoA <: _CmBmoBaseClass end
abstract type _CmBmoBaseMixin end
abstract type _CmBmoC <: _CmBmoBaseClass end
abstract type _CmBmoD <: _CmBmoBaseMixin end
abstract type _CmBmoAMa <: _CmBmoA end
abstract type _CmBmoAMaMb <: _CmBmoAMa end
mutable struct _CmBmoConcreteA <: _CmBmoAMaMb
    foo::Int64
end
abstract type _CmBmoCMc <: _CmBmoC end
mutable struct _CmBmoConcreteC <: _CmBmoCMc
    foo::Int64
end
abstract type _CmBmoDMcSingular <: _CmBmoD end
mutable struct _CmBmoConcreteD <: _CmBmoDMcSingular
    foo::Int64
end
_CmBmoConcreteA() = _CmBmoConcreteA(0)
_CmBmoConcreteC() = _CmBmoConcreteC(0)
_CmBmoConcreteD() = _CmBmoConcreteD(0)
_cm_bmo_foo(c::_CmBmoConcreteA) = c.foo
_cm_bmo_foo(c::_CmBmoConcreteC) = c.foo
_cm_bmo_foo(c::_CmBmoConcreteD) = c.foo
_cm_bmo_main(n::Int64) = _dw_facts(_cm_bmo_foo(_cm_hide(_CmBmoConcreteA(), n)), _cm_bmo_foo(_cm_hide(_CmBmoConcreteC(), n)),
                                   _cm_bmo_foo(_cm_hide(_CmBmoConcreteD(), n)))

# base/base_class_part and its part base_class_part_lib: A extends BaseClass, B implements it
abstract type _CmBcpBaseClass end
mutable struct _CmBcpA <: _CmBcpBaseClass
    foo::Int64
end
mutable struct _CmBcpB <: _CmBcpBaseClass
    foo::Int64
end
_CmBcpA() = _CmBcpA(0)
_CmBcpB() = _CmBcpB(1)
_cm_bcp_foo(c::_CmBcpBaseClass) = c.foo
_cm_bcp_foo(b::_CmBcpB) = b.foo
_cm_bcp_main(n::Int64) = _dw_facts(_cm_bcp_foo(_cm_hide(_CmBcpA(), n)), _cm_bcp_foo(_cm_hide(_CmBcpB(), n)))

# base/base_class_subtype_base_final_or_sealed: base, final and sealed classes extending, implementing and mixing in
# a base class and a base mixin, a sealed class's subclass instantiated, a base mixin on BaseClass implemented
abstract type _CmBsbBaseClass end
abstract type _CmBsbBaseMixin end
mutable struct _CmBsbBaseExtends <: _CmBsbBaseClass
    foo::Int64
end
mutable struct _CmBsbFinalExtends <: _CmBsbBaseClass
    foo::Int64
end
abstract type _CmBsbSealedExtends <: _CmBsbBaseClass end
mutable struct _CmBsbSealedExtendsImpl <: _CmBsbSealedExtends
    foo::Int64
end
mutable struct _CmBsbBaseImplements <: _CmBsbBaseClass
    foo::Int64
end
mutable struct _CmBsbFinalImplements <: _CmBsbBaseClass
    foo::Int64
end
abstract type _CmBsbSealedImplements <: _CmBsbBaseClass end
mutable struct _CmBsbSealedImplementsImpl <: _CmBsbSealedImplements
    foo::Int64
end
abstract type _CmBsbBaseMixinImplements <: _CmBsbBaseMixin end
mutable struct _CmBsbImplementsImpl <: _CmBsbBaseMixinImplements
    foo::Int64
end
mutable struct _CmBsbBaseWith <: _CmBsbBaseMixin
    foo::Int64
end
mutable struct _CmBsbFinalWith <: _CmBsbBaseMixin
    foo::Int64
end
abstract type _CmBsbSealedWith <: _CmBsbBaseMixin end
mutable struct _CmBsbSealedWithImpl <: _CmBsbSealedWith
    foo::Int64
end
abstract type _CmBsbBaseOn <: _CmBsbBaseClass end
mutable struct _CmBsbOnImpl <: _CmBsbBaseOn
    foo::Int64
end
_CmBsbBaseExtends() = _CmBsbBaseExtends(0)
_CmBsbFinalExtends() = _CmBsbFinalExtends(0)
_CmBsbSealedExtendsImpl() = _CmBsbSealedExtendsImpl(0)
_CmBsbBaseImplements() = _CmBsbBaseImplements(0)
_CmBsbFinalImplements() = _CmBsbFinalImplements(0)
_CmBsbSealedImplementsImpl() = _CmBsbSealedImplementsImpl(0)
_CmBsbImplementsImpl() = _CmBsbImplementsImpl(0)
_CmBsbBaseWith() = _CmBsbBaseWith(0)
_CmBsbFinalWith() = _CmBsbFinalWith(0)
_CmBsbSealedWithImpl() = _CmBsbSealedWithImpl(0)
_CmBsbOnImpl() = _CmBsbOnImpl(0)
_cm_bsb_foo(c::_CmBsbBaseClass) = c.foo
_cm_bsb_foo(m::_CmBsbBaseMixin) = m.foo
_cm_bsb_foo(c::_CmBsbBaseImplements) = c.foo
_cm_bsb_foo(c::_CmBsbFinalImplements) = c.foo
_cm_bsb_foo(c::_CmBsbSealedImplements) = c.foo
_cm_bsb_foo(c::_CmBsbImplementsImpl) = c.foo
_cm_bsb_foo(c::_CmBsbOnImpl) = c.foo
_cm_bsb_main(n::Int64) = _dw_facts(_cm_bsb_foo(_cm_hide(_CmBsbBaseExtends(), n)), _cm_bsb_foo(_cm_hide(_CmBsbFinalExtends(), n)),
    _cm_bsb_foo(_cm_hide(_CmBsbSealedExtendsImpl(), n)), _cm_bsb_foo(_cm_hide(_CmBsbBaseImplements(), n)),
    _cm_bsb_foo(_cm_hide(_CmBsbFinalImplements(), n)), _cm_bsb_foo(_cm_hide(_CmBsbSealedImplementsImpl(), n)),
    _cm_bsb_foo(_cm_hide(_CmBsbImplementsImpl(), n)), _cm_bsb_foo(_cm_hide(_CmBsbBaseWith(), n)),
    _cm_bsb_foo(_cm_hide(_CmBsbFinalWith(), n)), _cm_bsb_foo(_cm_hide(_CmBsbSealedWithImpl(), n)),
    _cm_bsb_foo(_cm_hide(_CmBsbOnImpl(), n)))

# base/base_class_syntax_mixin_class: a mixin class named base, instantiated
mutable struct _CmBsmcBase
    x::Int64
end
_CmBsmcBase() = _CmBsmcBase(0)
_cm_bsmc_main(n::Int64) = _dw_facts(_cm_hide(_CmBsmcBase(), n).x)

# base/base_class_syntax_mixin: a mixin named base, mixed into Class
abstract type _CmBsmBase end
mutable struct _CmBsmClass <: _CmBsmBase
    x::Int64
end
_CmBsmClass() = _CmBsmClass(0)
_cm_bsm_x(b::_CmBsmBase) = b.x
_cm_bsm_main(n::Int64) = _dw_facts(_cm_bsm_x(_cm_hide(_CmBsmClass(), n)))

# base/base_class_syntax: base as a class's name, a field's, a method's, a parameter's (positional, optional and
# named), a local's and a type annotation's
mutable struct _CmBsyBase
    x::Int64
end
_CmBsyBase() = _CmBsyBase(0)
mutable struct _CmBsyBaseField
    base::Int64
end
_CmBsyBaseField() = _CmBsyBaseField(0)
struct _CmBsyBaseMethod end
_cm_bsy_base(m::_CmBsyBaseMethod) = 1
_cm_bsy_foo(m::_CmBsyBaseMethod, base::Int64) = base
_cm_bsy_foo1(m::_CmBsyBaseMethod, base::Union{Nothing,Int64} = nothing) = base
_cm_bsy_foo2(m::_CmBsyBaseMethod; base::Union{Nothing,Int64} = nothing) = base
struct _CmBsyBaseVariable end
function _cm_bsy_foo(v::_CmBsyBaseVariable)
    base = 2
    return base
end
mutable struct _CmBsyBaseAsType
    foo1::_CmBsyBase
end
_CmBsyBaseAsType() = _CmBsyBaseAsType(_CmBsyBase())
_cm_bsy_foo(t::_CmBsyBaseAsType, x::_CmBsyBase) = x.x
function _cm_bsy_main(n::Int64)
    base_class = _cm_hide(_CmBsyBase(), n)
    base_field = _cm_hide(_CmBsyBaseField(), n)
    base_method = _cm_hide(_CmBsyBaseMethod(), n)
    base_variable = _cm_hide(_CmBsyBaseVariable(), n)
    base_as_type = _cm_hide(_CmBsyBaseAsType(), n)
    return _dw_facts(base_class.x, base_field.base, _cm_bsy_base(base_method), _cm_bsy_foo(base_method, n),
                     _cm_bsy_foo1(base_method, n), _cm_bsy_foo2(base_method; base = n), _cm_bsy_foo(base_variable),
                     _cm_bsy_foo(base_as_type, _cm_hide(_CmBsyBase(), n)), base_as_type.foo1.x)
end

# base/base_class_typedef_lib and base_class_typedef: A extends and B implements BaseClass through a typedef
abstract type _CmBctBaseClass end
const _CmBctBaseClassTypeDef = _CmBctBaseClass
mutable struct _CmBctA <: _CmBctBaseClassTypeDef
    foo::Int64
end
mutable struct _CmBctB <: _CmBctBaseClassTypeDef
    foo::Int64
end
_CmBctA() = _CmBctA(0)
_CmBctB() = _CmBctB(1)
_cm_bct_foo(c::_CmBctBaseClass) = c.foo
_cm_bct_foo(b::_CmBctB) = b.foo
_cm_bct_main(n::Int64) = _dw_facts(_cm_bct_foo(_cm_hide(_CmBctA(), n)), _cm_bct_foo(_cm_hide(_CmBctB(), n)))

# base/base_class_typedef_outside_of_library_lib, its lib2's typedef ATypeDef of BaseClass, and the test
abstract type _CmBtoBaseClass end
const _CmBtoATypeDef = _CmBtoBaseClass
mutable struct _CmBtoA <: _CmBtoATypeDef
    foo::Int64
end
mutable struct _CmBtoB <: _CmBtoATypeDef
    foo::Int64
end
_CmBtoA() = _CmBtoA(0)
_CmBtoB() = _CmBtoB(1)
_cm_bto_foo(c::_CmBtoBaseClass) = c.foo
_cm_bto_foo(b::_CmBtoB) = b.foo
_cm_bto_main(n::Int64) = _dw_facts(_cm_bto_foo(_cm_hide(_CmBtoA(), n)), _cm_bto_foo(_cm_hide(_CmBtoB(), n)))

# base/base_mixin_typedef_with_lib: A mixes in BaseMixin through a typedef and declares its own foo
abstract type _CmBmtBaseMixin end
const _CmBmtBaseMixinTypeDef = _CmBmtBaseMixin
mutable struct _CmBmtA <: _CmBmtBaseMixinTypeDef
    foo::Int64
end
_CmBmtA() = _CmBmtA(1)
_cm_bmt_foo(m::_CmBmtBaseMixin) = m.foo
_cm_bmt_foo(a::_CmBmtA) = a.foo
# base_mixin_typedef_with
_cm_bmtw_main(n::Int64) = _dw_facts(_cm_bmt_foo(_cm_hide(_CmBmtA(), n)))
# base_mixin_typedef_with_outside: classes outside the library mixing in the typedef
abstract type _CmBmtoAOutside <: _CmBmtBaseMixinTypeDef end
mutable struct _CmBmtoAOutsideImpl <: _CmBmtoAOutside
    foo::Int64
end
mutable struct _CmBmtoBOutside <: _CmBmtBaseMixinTypeDef
    foo::Int64
end
_CmBmtoAOutsideImpl() = _CmBmtoAOutsideImpl(0)
_CmBmtoBOutside() = _CmBmtoBOutside(0)
_cm_bmto_main(n::Int64) = _dw_facts(_cm_bmt_foo(_cm_hide(_CmBmtoAOutsideImpl(), n)), _cm_bmt_foo(_cm_hide(_CmBmtoBOutside(), n)))

# base/base_mixin_with_lib: A and B mix in BaseMixin
abstract type _CmBmwBaseMixin end
abstract type _CmBmwA <: _CmBmwBaseMixin end
mutable struct _CmBmwB <: _CmBmwBaseMixin
    foo::Int64
end
_CmBmwB() = _CmBmwB(0)
_cm_bmw_foo(m::_CmBmwBaseMixin) = m.foo
# base_mixin_with: AImpl extends A
mutable struct _CmBmwiAImpl <: _CmBmwA
    foo::Int64
end
_CmBmwiAImpl() = _CmBmwiAImpl(0)
_cm_bmwi_main(n::Int64) = _dw_facts(_cm_bmw_foo(_cm_hide(_CmBmwiAImpl(), n)), _cm_bmw_foo(_cm_hide(_CmBmwB(), n)))
# base_mixin_with_outside: classes outside the library mixing in BaseMixin
abstract type _CmBmwoAOutside <: _CmBmwBaseMixin end
mutable struct _CmBmwoAOutsideImpl <: _CmBmwoAOutside
    foo::Int64
end
mutable struct _CmBmwoBOutside <: _CmBmwBaseMixin
    foo::Int64
end
_CmBmwoAOutsideImpl() = _CmBmwoAOutsideImpl(0)
_CmBmwoBOutside() = _CmBmwoBOutside(0)
_cm_bmwo_main(n::Int64) = _dw_facts(_cm_bmw_foo(_cm_hide(_CmBmwoAOutsideImpl(), n)), _cm_bmw_foo(_cm_hide(_CmBmwoBOutside(), n)))

# final/final_class_base_class_lib: a base class and a base mixin, each holding foo
abstract type _CmFblBaseClass end
abstract type _CmFblBaseMixin end
_cm_fbl_foo(c::_CmFblBaseClass) = c.foo
_cm_fbl_foo(m::_CmFblBaseMixin) = m.foo
# final_class_extends_base_outside: a final class extends the base class
mutable struct _CmFeboA <: _CmFblBaseClass
    foo::Int64
end
_CmFeboA() = _CmFeboA(0)
_cm_febo_main(n::Int64) = _dw_facts(_cm_fbl_foo(_cm_hide(_CmFeboA(), n)))
# final_class_with_base_outside: a final class mixes in the base mixin
mutable struct _CmFwboA <: _CmFblBaseMixin
    foo::Int64
end
_CmFwboA() = _CmFwboA(0)
_cm_fwbo_main(n::Int64) = _dw_facts(_cm_fbl_foo(_cm_hide(_CmFwboA(), n)))

# final/final_class_extend_lib and final_class_extend: AImpl extends the abstract final A, B extends FinalClass
abstract type _CmFelFinalClass end
abstract type _CmFelA <: _CmFelFinalClass end
mutable struct _CmFelAImpl <: _CmFelA
    foo::Int64
end
mutable struct _CmFelB <: _CmFelFinalClass
    foo::Int64
end
_CmFelAImpl() = _CmFelAImpl(0)
_CmFelB() = _CmFelB(0)
_cm_fel_foo(c::_CmFelFinalClass) = c.foo
_cm_fel_main(n::Int64) = _dw_facts(_cm_fel_foo(_cm_hide(_CmFelAImpl(), n)), _cm_fel_foo(_cm_hide(_CmFelB(), n)))

# final/final_class_final_subtype: final subclasses extending and implementing a final class, each extended again
abstract type _CmFfsFinalClass end
abstract type _CmFfsA <: _CmFfsFinalClass end
abstract type _CmFfsB <: _CmFfsFinalClass end
mutable struct _CmFfsAConcrete <: _CmFfsA
    foo::Int64
end
mutable struct _CmFfsBConcrete <: _CmFfsB
    foo::Int64
end
_CmFfsAConcrete() = _CmFfsAConcrete(0)
_CmFfsBConcrete() = _CmFfsBConcrete(1)
_cm_ffs_foo(c::_CmFfsFinalClass) = c.foo
_cm_ffs_foo(b::_CmFfsB) = b.foo
_cm_ffs_main(n::Int64) = _dw_facts(_cm_ffs_foo(_cm_hide(_CmFfsAConcrete(), n)), _cm_ffs_foo(_cm_hide(_CmFfsBConcrete(), n)))

# final/final_class_implement_lib and final_class_implement: AImpl implements the abstract A, B implements FinalClass
abstract type _CmFilFinalClass end
abstract type _CmFilA <: _CmFilFinalClass end
mutable struct _CmFilAImpl <: _CmFilA
    foo::Int64
end
mutable struct _CmFilB <: _CmFilFinalClass
    foo::Int64
end
_CmFilAImpl() = _CmFilAImpl(1)
_CmFilB() = _CmFilB(1)
_cm_fil_foo(c::_CmFilFinalClass) = c.foo
_cm_fil_foo(c::_CmFilAImpl) = c.foo
_cm_fil_foo(c::_CmFilB) = c.foo
_cm_fil_main(n::Int64) = _dw_facts(_cm_fil_foo(_cm_hide(_CmFilAImpl(), n)), _cm_fil_foo(_cm_hide(_CmFilB(), n)))

# final/final_class_part and its part final_class_part_lib: A extends FinalClass, B implements it
abstract type _CmFcpFinalClass end
mutable struct _CmFcpA <: _CmFcpFinalClass
    foo::Int64
end
mutable struct _CmFcpB <: _CmFcpFinalClass
    foo::Int64
end
_CmFcpA() = _CmFcpA(0)
_CmFcpB() = _CmFcpB(1)
_cm_fcp_foo(c::_CmFcpFinalClass) = c.foo
_cm_fcp_foo(b::_CmFcpB) = b.foo
_cm_fcp_main(n::Int64) = _dw_facts(_cm_fcp_foo(_cm_hide(_CmFcpA(), n)), _cm_fcp_foo(_cm_hide(_CmFcpB(), n)))

# final/final_class_subtype_base_final_or_sealed: base, final and sealed classes extending and implementing a final
# class, a sealed class's subclass instantiated, a base mixin on FinalClass implemented
abstract type _CmFsbFinalClass end
mutable struct _CmFsbBaseExtends <: _CmFsbFinalClass
    foo::Int64
end
mutable struct _CmFsbFinalExtends <: _CmFsbFinalClass
    foo::Int64
end
abstract type _CmFsbSealedExtends <: _CmFsbFinalClass end
mutable struct _CmFsbSealedExtendsImpl <: _CmFsbSealedExtends
    foo::Int64
end
mutable struct _CmFsbBaseImplements <: _CmFsbFinalClass
    foo::Int64
end
mutable struct _CmFsbFinalImplements <: _CmFsbFinalClass
    foo::Int64
end
abstract type _CmFsbSealedImplements <: _CmFsbFinalClass end
mutable struct _CmFsbSealedImplementsImpl <: _CmFsbSealedImplements
    foo::Int64
end
abstract type _CmFsbBaseOn <: _CmFsbFinalClass end
mutable struct _CmFsbOnImpl <: _CmFsbBaseOn
    foo::Int64
end
_CmFsbBaseExtends() = _CmFsbBaseExtends(0)
_CmFsbFinalExtends() = _CmFsbFinalExtends(0)
_CmFsbSealedExtendsImpl() = _CmFsbSealedExtendsImpl(0)
_CmFsbBaseImplements() = _CmFsbBaseImplements(0)
_CmFsbFinalImplements() = _CmFsbFinalImplements(0)
_CmFsbSealedImplementsImpl() = _CmFsbSealedImplementsImpl(0)
_CmFsbOnImpl() = _CmFsbOnImpl(0)
_cm_fsb_foo(c::_CmFsbFinalClass) = c.foo
_cm_fsb_foo(c::_CmFsbBaseImplements) = c.foo
_cm_fsb_foo(c::_CmFsbFinalImplements) = c.foo
_cm_fsb_foo(c::_CmFsbSealedImplements) = c.foo
_cm_fsb_foo(c::_CmFsbOnImpl) = c.foo
_cm_fsb_main(n::Int64) = _dw_facts(_cm_fsb_foo(_cm_hide(_CmFsbBaseExtends(), n)), _cm_fsb_foo(_cm_hide(_CmFsbFinalExtends(), n)),
    _cm_fsb_foo(_cm_hide(_CmFsbSealedExtendsImpl(), n)), _cm_fsb_foo(_cm_hide(_CmFsbBaseImplements(), n)),
    _cm_fsb_foo(_cm_hide(_CmFsbFinalImplements(), n)), _cm_fsb_foo(_cm_hide(_CmFsbSealedImplementsImpl(), n)),
    _cm_fsb_foo(_cm_hide(_CmFsbOnImpl(), n)))

# final/final_class_typedef_lib and final_class_typedef: A extends and B implements FinalClass through a typedef
abstract type _CmFctFinalClass end
const _CmFctFinalClassTypeDef = _CmFctFinalClass
mutable struct _CmFctA <: _CmFctFinalClassTypeDef
    foo::Int64
end
mutable struct _CmFctB <: _CmFctFinalClassTypeDef
    foo::Int64
end
_CmFctA() = _CmFctA(0)
_CmFctB() = _CmFctB(1)
_cm_fct_foo(c::_CmFctFinalClass) = c.foo
_cm_fct_foo(b::_CmFctB) = b.foo
_cm_fct_main(n::Int64) = _dw_facts(_cm_fct_foo(_cm_hide(_CmFctA(), n)), _cm_fct_foo(_cm_hide(_CmFctB(), n)))

# final/final_class_typedef_outside_of_library_lib, its lib2's typedef ATypeDef of FinalClass, and the test
abstract type _CmFtoFinalClass end
const _CmFtoATypeDef = _CmFtoFinalClass
mutable struct _CmFtoA <: _CmFtoATypeDef
    foo::Int64
end
mutable struct _CmFtoB <: _CmFtoATypeDef
    foo::Int64
end
_CmFtoA() = _CmFtoA(0)
_CmFtoB() = _CmFtoB(1)
_cm_fto_foo(c::_CmFtoFinalClass) = c.foo
_cm_fto_foo(b::_CmFtoB) = b.foo
_cm_fto_main(n::Int64) = _dw_facts(_cm_fto_foo(_cm_hide(_CmFtoA(), n)), _cm_fto_foo(_cm_hide(_CmFtoB(), n)))

# interface/interface_class_extend_lib and interface_class_extend: AImpl extends the abstract A, B extends InterfaceClass
abstract type _CmIelInterfaceClass end
abstract type _CmIelA <: _CmIelInterfaceClass end
mutable struct _CmIelB <: _CmIelInterfaceClass
    foo::Int64
end
mutable struct _CmIelAImpl <: _CmIelA
    foo::Int64
end
_CmIelB() = _CmIelB(0)
_CmIelAImpl() = _CmIelAImpl(0)
_cm_iel_foo(c::_CmIelInterfaceClass) = c.foo
_cm_iel_main(n::Int64) = _dw_facts(_cm_iel_foo(_cm_hide(_CmIelAImpl(), n)), _cm_iel_foo(_cm_hide(_CmIelB(), n)))

# interface/interface_class_implement_lib: the abstract A and B implement InterfaceClass
abstract type _CmIilInterfaceClass end
abstract type _CmIilA <: _CmIilInterfaceClass end
mutable struct _CmIilB <: _CmIilInterfaceClass
    foo::Int64
end
_CmIilB() = _CmIilB(1)
_cm_iil_foo(c::_CmIilInterfaceClass) = c.foo
_cm_iil_foo(b::_CmIilB) = b.foo
# interface_class_implement: AImpl implements A
mutable struct _CmIiiAImpl <: _CmIilA
    foo::Int64
end
_CmIiiAImpl() = _CmIiiAImpl(1)
_cm_iil_foo(c::_CmIiiAImpl) = c.foo
_cm_iii_main(n::Int64) = _dw_facts(_cm_iil_foo(_cm_hide(_CmIiiAImpl(), n)), _cm_iil_foo(_cm_hide(_CmIilB(), n)))
# interface_class_implement_outside: AOutsideImpl implements AOutside and is extended by DoesNotPreventExtension, so
# it is an abstract type with its instances a struct below it; BOutside implements InterfaceClass
abstract type _CmIioAOutside <: _CmIilInterfaceClass end
abstract type _CmIioAOutsideImpl <: _CmIioAOutside end
mutable struct _CmIioAOutsideImplInstance <: _CmIioAOutsideImpl
    foo::Int64
end
mutable struct _CmIioDoesNotPreventExtension <: _CmIioAOutsideImpl
    foo::Int64
end
mutable struct _CmIioBOutside <: _CmIilInterfaceClass
    foo::Int64
end
_CmIioAOutsideImplInstance() = _CmIioAOutsideImplInstance(1)
_CmIioDoesNotPreventExtension() = _CmIioDoesNotPreventExtension(1)
_CmIioBOutside() = _CmIioBOutside(1)
_cm_iil_foo(c::_CmIioAOutsideImpl) = c.foo
_cm_iil_foo(c::_CmIioBOutside) = c.foo
_cm_iio_main(n::Int64) = _dw_facts(_cm_iil_foo(_cm_hide(_CmIioAOutsideImplInstance(), n)),
    _cm_iil_foo(_cm_hide(_CmIioDoesNotPreventExtension(), n)), _cm_iil_foo(_cm_hide(_CmIioBOutside(), n)))

# interface/interface_class_interface_subtype: interface subclasses extending and implementing an interface class,
# each extended again
abstract type _CmIisInterfaceClass end
abstract type _CmIisA <: _CmIisInterfaceClass end
abstract type _CmIisB <: _CmIisInterfaceClass end
mutable struct _CmIisAConcrete <: _CmIisA
    foo::Int64
end
mutable struct _CmIisBConcrete <: _CmIisB
    foo::Int64
end
_CmIisAConcrete() = _CmIisAConcrete(0)
_CmIisBConcrete() = _CmIisBConcrete(1)
_cm_iis_foo(c::_CmIisInterfaceClass) = c.foo
_cm_iis_foo(b::_CmIisB) = b.foo
_cm_iis_main(n::Int64) = _dw_facts(_cm_iis_foo(_cm_hide(_CmIisAConcrete(), n)), _cm_iis_foo(_cm_hide(_CmIisBConcrete(), n)))

# interface/interface_class_mixin_on_lib and interface_class_mixin_on: mixins on InterfaceClass applied over A
abstract type _CmImoInterfaceClass end
abstract type _CmImoA <: _CmImoInterfaceClass end
abstract type _CmImoAMa <: _CmImoA end
abstract type _CmImoAMaMb <: _CmImoAMa end
mutable struct _CmImoConcreteA <: _CmImoAMaMb
    foo::Int64
end
_CmImoConcreteA() = _CmImoConcreteA(0)
_cm_imo_foo(c::_CmImoConcreteA) = c.foo
_cm_imo_main(n::Int64) = _dw_facts(_cm_imo_foo(_cm_hide(_CmImoConcreteA(), n)))

# interface/interface_class_part and its part interface_class_part_lib: A extends InterfaceClass, B implements it
abstract type _CmIcpInterfaceClass end
mutable struct _CmIcpA <: _CmIcpInterfaceClass
    foo::Int64
end
mutable struct _CmIcpB <: _CmIcpInterfaceClass
    foo::Int64
end
_CmIcpA() = _CmIcpA(0)
_CmIcpB() = _CmIcpB(1)
_cm_icp_foo(c::_CmIcpInterfaceClass) = c.foo
_cm_icp_foo(b::_CmIcpB) = b.foo
_cm_icp_main(n::Int64) = _dw_facts(_cm_icp_foo(_cm_hide(_CmIcpA(), n)), _cm_icp_foo(_cm_hide(_CmIcpB(), n)))

# interface/interface_class_typedef_lib and interface_class_typedef: A extends and B implements InterfaceClass
# through a typedef
abstract type _CmIctInterfaceClass end
const _CmIctInterfaceClassTypeDef = _CmIctInterfaceClass
mutable struct _CmIctA <: _CmIctInterfaceClassTypeDef
    foo::Int64
end
mutable struct _CmIctB <: _CmIctInterfaceClassTypeDef
    foo::Int64
end
_CmIctA() = _CmIctA(0)
_CmIctB() = _CmIctB(1)
_cm_ict_foo(c::_CmIctInterfaceClass) = c.foo
_cm_ict_foo(b::_CmIctB) = b.foo
_cm_ict_main(n::Int64) = _dw_facts(_cm_ict_foo(_cm_hide(_CmIctA(), n)), _cm_ict_foo(_cm_hide(_CmIctB(), n)))

# interface/interface_class_typedef_outside_of_library_lib, its lib2's typedef ATypeDef of InterfaceClass, and the test
abstract type _CmItoInterfaceClass end
const _CmItoATypeDef = _CmItoInterfaceClass
mutable struct _CmItoA <: _CmItoATypeDef
    foo::Int64
end
mutable struct _CmItoB <: _CmItoATypeDef
    foo::Int64
end
_CmItoA() = _CmItoA(0)
_CmItoB() = _CmItoB(1)
_cm_ito_foo(c::_CmItoInterfaceClass) = c.foo
_cm_ito_foo(b::_CmItoB) = b.foo
_cm_ito_main(n::Int64) = _dw_facts(_cm_ito_foo(_cm_hide(_CmItoA(), n)), _cm_ito_foo(_cm_hide(_CmItoB(), n)))

# mixin/mixin_class_base: a base mixin class instantiated
mutable struct _CmMcbBaseMixinClass
    foo::Int64
end
_CmMcbBaseMixinClass() = _CmMcbBaseMixinClass(0)
_cm_mcb_main(n::Int64) = _dw_facts(_cm_hide(_CmMcbBaseMixinClass(), n).foo)

# mixin/mixin_class_generative_constructor_trivial: a mixin class's trivial generative constructors, unnamed and
# named, const ones, and factories redirecting to them or returning a new instance; a named constructor is a
# function returning the instance
mutable struct _CmMgcMixinClassCtor
    foo::Int64
end
_CmMgcMixinClassCtor() = _CmMgcMixinClassCtor(0)
_cm_mgc_mixin_class_ctor_named() = _CmMgcMixinClassCtor(0)
struct _CmMgcConstMixinClassCtor
    foo::Int64
end
_CmMgcConstMixinClassCtor() = _CmMgcConstMixinClassCtor(0)
_cm_mgc_const_mixin_class_ctor_named() = _CmMgcConstMixinClassCtor(0)
mutable struct _CmMgcMixinClassFactory
    foo::Int64
end
_CmMgcMixinClassFactory() = _CmMgcMixinClassFactory(0)
_cm_mgc_mixin_class_factory_named() = _CmMgcMixinClassFactory(0)
_cm_mgc_mixin_class_factory_x() = _cm_mgc_mixin_class_factory_named()
_cm_mgc_mixin_class_factory_y() = _CmMgcMixinClassFactory()
_cm_mgc_mixin_class_factory_z() = _CmMgcMixinClassFactory()
_cm_mgc_main(n::Int64) = _dw_facts(_cm_hide(_CmMgcMixinClassCtor(), n).foo, _cm_hide(_cm_mgc_mixin_class_ctor_named(), n).foo,
    _cm_hide(_CmMgcConstMixinClassCtor(), n).foo, _cm_hide(_cm_mgc_const_mixin_class_ctor_named(), n).foo,
    _cm_hide(_cm_mgc_mixin_class_factory_x(), n).foo, _cm_hide(_cm_mgc_mixin_class_factory_y(), n).foo,
    _cm_hide(_cm_mgc_mixin_class_factory_z(), n).foo)

# mixin/mixin_class_inside_library: a mixin class and a mixin mixed in inside their library, alone, together, through
# a class alias and through a named mixin class application
abstract type _CmMilClass end
abstract type _CmMilMixin end
abstract type _CmMilA <: _CmMilClass end
mutable struct _CmMilAImpl <: _CmMilA
    foo::Int64
end
mutable struct _CmMilB <: _CmMilClass
    foo::Int64
end
mutable struct _CmMilC <: _CmMilClass
    foo::Int64
end
abstract type _CmMilDMixin <: _CmMilClass end
abstract type _CmMilD <: _CmMilDMixin end
mutable struct _CmMilDImpl <: _CmMilD
    foo::Int64
end
abstract type _CmMilEMixin <: _CmMilClass end
mutable struct _CmMilE <: _CmMilEMixin
    foo::Int64
end
abstract type _CmMilNamedMixinClassApplication <: _CmMilMixin end
mutable struct _CmMilF <: _CmMilNamedMixinClassApplication
    foo::Int64
end
_CmMilAImpl() = _CmMilAImpl(0)
_CmMilB() = _CmMilB(0)
_CmMilC() = _CmMilC(0)
_CmMilDImpl() = _CmMilDImpl(0)
_CmMilE() = _CmMilE(0)
_CmMilF() = _CmMilF(0)
_cm_mil_foo(c::_CmMilClass) = c.foo
_cm_mil_foo(m::_CmMilMixin) = m.foo
_cm_mil_foo(m::_CmMilDMixin) = m.foo
_cm_mil_foo(m::_CmMilEMixin) = m.foo
_cm_mil_foo(f::_CmMilF) = f.foo
_cm_mil_main(n::Int64) = _dw_facts(_cm_mil_foo(_cm_hide(_CmMilAImpl(), n)), _cm_mil_foo(_cm_hide(_CmMilB(), n)),
    _cm_mil_foo(_cm_hide(_CmMilC(), n)), _cm_mil_foo(_cm_hide(_CmMilDImpl(), n)), _cm_mil_foo(_cm_hide(_CmMilE(), n)),
    _cm_mil_foo(_cm_hide(_CmMilF(), n)))

# mixin/mixin_class_lib: a mixin class, an abstract mixin class, a mixin and a named mixin class application, used
# by mixin_class_outside_library and mixin_class_on_outside_library
abstract type _CmMclClass end
abstract type _CmMclAbstractMixinClass end
abstract type _CmMclMixin end
abstract type _CmMclNamedMixinClassApplication <: _CmMclMixin end
_cm_mcl_foo(c::_CmMclClass) = c.foo
_cm_mcl_foo(c::_CmMclAbstractMixinClass) = c.foo
_cm_mcl_foo(m::_CmMclMixin) = m.foo
# mixin_class_outside_library: the library's mixin classes mixed in outside it
abstract type _CmMolOutsideA <: _CmMclClass end
mutable struct _CmMolOutsideAImpl <: _CmMolOutsideA
    foo::Int64
end
mutable struct _CmMolOutsideB <: _CmMclClass
    foo::Int64
end
mutable struct _CmMolOutsideC <: _CmMclClass
    foo::Int64
end
abstract type _CmMolOutsideDMixin <: _CmMclClass end
abstract type _CmMolOutsideD <: _CmMolOutsideDMixin end
mutable struct _CmMolOutsideDImpl <: _CmMolOutsideD
    foo::Int64
end
abstract type _CmMolOutsideEMixin <: _CmMclClass end
mutable struct _CmMolOutsideE <: _CmMolOutsideEMixin
    foo::Int64
end
mutable struct _CmMolOutsideF <: _CmMclNamedMixinClassApplication
    foo::Int64
end
mutable struct _CmMolOutsideG <: _CmMclAbstractMixinClass
    foo::Int64
end
_CmMolOutsideAImpl() = _CmMolOutsideAImpl(0)
_CmMolOutsideB() = _CmMolOutsideB(0)
_CmMolOutsideC() = _CmMolOutsideC(0)
_CmMolOutsideDImpl() = _CmMolOutsideDImpl(0)
_CmMolOutsideE() = _CmMolOutsideE(0)
_CmMolOutsideF() = _CmMolOutsideF(0)
_CmMolOutsideG() = _CmMolOutsideG(0)
_cm_mcl_foo(m::_CmMolOutsideDMixin) = m.foo
_cm_mcl_foo(m::_CmMolOutsideEMixin) = m.foo
_cm_mcl_foo(f::_CmMolOutsideF) = f.foo
_cm_mol_main(n::Int64) = _dw_facts(_cm_mcl_foo(_cm_hide(_CmMolOutsideAImpl(), n)), _cm_mcl_foo(_cm_hide(_CmMolOutsideB(), n)),
    _cm_mcl_foo(_cm_hide(_CmMolOutsideC(), n)), _cm_mcl_foo(_cm_hide(_CmMolOutsideDImpl(), n)),
    _cm_mcl_foo(_cm_hide(_CmMolOutsideE(), n)), _cm_mcl_foo(_cm_hide(_CmMolOutsideF(), n)),
    _cm_mcl_foo(_cm_hide(_CmMolOutsideG(), n)))
# mixin_class_on_outside_library: mixins on the library's Class and Mixin applied over its subclasses
abstract type _CmMooA <: _CmMclClass end
abstract type _CmMooAMa <: _CmMooA end
abstract type _CmMooAMaMb <: _CmMooAMa end
mutable struct _CmMooConcreteA <: _CmMooAMaMb
    foo::Int64
end
abstract type _CmMooClassMixin <: _CmMclClass end
abstract type _CmMooB <: _CmMooClassMixin end
abstract type _CmMooBMc <: _CmMooB end
mutable struct _CmMooConcreteB <: _CmMooBMc
    foo::Int64
end
abstract type _CmMooC <: _CmMclMixin end
abstract type _CmMooCMcSingular <: _CmMooC end
mutable struct _CmMooConcreteC <: _CmMooCMcSingular
    foo::Int64
end
_CmMooConcreteA() = _CmMooConcreteA(0)
_CmMooConcreteB() = _CmMooConcreteB(0)
_CmMooConcreteC() = _CmMooConcreteC(0)
_cm_mcl_foo(c::_CmMooClassMixin) = c.foo
_cm_mcl_foo(c::_CmMooConcreteA) = c.foo
_cm_mcl_foo(c::_CmMooConcreteB) = c.foo
_cm_mcl_foo(c::_CmMooConcreteC) = c.foo
_cm_moo_main(n::Int64) = _dw_facts(_cm_mcl_foo(_cm_hide(_CmMooConcreteA(), n)), _cm_mcl_foo(_cm_hide(_CmMooConcreteB(), n)),
    _cm_mcl_foo(_cm_hide(_CmMooConcreteC(), n)))

# mixin/mixin_class_on_inside_library: mixins on a mixin class and a mixin of the same library applied over their
# subclasses
abstract type _CmMoiClass end
abstract type _CmMoiMixin end
abstract type _CmMoiA <: _CmMoiClass end
abstract type _CmMoiAMa <: _CmMoiA end
abstract type _CmMoiAMaMb <: _CmMoiAMa end
mutable struct _CmMoiConcreteA <: _CmMoiAMaMb
    foo::Int64
end
abstract type _CmMoiClassMixin <: _CmMoiClass end
abstract type _CmMoiB <: _CmMoiClassMixin end
abstract type _CmMoiBMc <: _CmMoiB end
mutable struct _CmMoiConcreteB <: _CmMoiBMc
    foo::Int64
end
abstract type _CmMoiC <: _CmMoiMixin end
abstract type _CmMoiCMcSingular <: _CmMoiC end
mutable struct _CmMoiConcreteC <: _CmMoiCMcSingular
    foo::Int64
end
_CmMoiConcreteA() = _CmMoiConcreteA(0)
_CmMoiConcreteB() = _CmMoiConcreteB(0)
_CmMoiConcreteC() = _CmMoiConcreteC(0)
_cm_moi_foo(c::_CmMoiClass) = c.foo
_cm_moi_foo(m::_CmMoiMixin) = m.foo
_cm_moi_foo(c::_CmMoiClassMixin) = c.foo
_cm_moi_foo(c::_CmMoiConcreteA) = c.foo
_cm_moi_foo(c::_CmMoiConcreteB) = c.foo
_cm_moi_foo(c::_CmMoiConcreteC) = c.foo
_cm_moi_main(n::Int64) = _dw_facts(_cm_moi_foo(_cm_hide(_CmMoiConcreteA(), n)), _cm_moi_foo(_cm_hide(_CmMoiConcreteB(), n)),
    _cm_moi_foo(_cm_hide(_CmMoiConcreteC(), n)))

# mixin/mixin_class_no_modifier_old_version_lib (a 2.19 library, whose classes may be mixed in) and
# mixin_class_no_modifier_old_version: its plain classes mixed in outside it
abstract type _CmMnlClass end
abstract type _CmMnlMixin end
abstract type _CmMnlAbstractClass end
abstract type _CmMnlNamedMixinClassApplication <: _CmMnlMixin end
_cm_mnl_foo(c::_CmMnlClass) = c.foo
_cm_mnl_foo(m::_CmMnlMixin) = m.foo
_cm_mnl_foo(c::_CmMnlAbstractClass) = c.foo
abstract type _CmMnoOutsideA <: _CmMnlClass end
mutable struct _CmMnoOutsideAImpl <: _CmMnoOutsideA
    foo::Int64
end
mutable struct _CmMnoOutsideB <: _CmMnlClass
    foo::Int64
end
mutable struct _CmMnoOutsideC <: _CmMnlClass
    foo::Int64
end
abstract type _CmMnoOutsideDMixin <: _CmMnlClass end
abstract type _CmMnoOutsideD <: _CmMnoOutsideDMixin end
mutable struct _CmMnoOutsideDImpl <: _CmMnoOutsideD
    foo::Int64
end
abstract type _CmMnoOutsideEMixin <: _CmMnlClass end
mutable struct _CmMnoOutsideE <: _CmMnoOutsideEMixin
    foo::Int64
end
mutable struct _CmMnoOutsideF <: _CmMnlNamedMixinClassApplication
    foo::Int64
end
mutable struct _CmMnoOutsideG <: _CmMnlAbstractClass
    foo::Int64
end
_CmMnoOutsideAImpl() = _CmMnoOutsideAImpl(0)
_CmMnoOutsideB() = _CmMnoOutsideB(0)
_CmMnoOutsideC() = _CmMnoOutsideC(0)
_CmMnoOutsideDImpl() = _CmMnoOutsideDImpl(0)
_CmMnoOutsideE() = _CmMnoOutsideE(0)
_CmMnoOutsideF() = _CmMnoOutsideF(0)
_CmMnoOutsideG() = _CmMnoOutsideG(0)
_cm_mnl_foo(m::_CmMnoOutsideDMixin) = m.foo
_cm_mnl_foo(m::_CmMnoOutsideEMixin) = m.foo
_cm_mnl_foo(f::_CmMnoOutsideF) = f.foo
_cm_mno_main(n::Int64) = _dw_facts(_cm_mnl_foo(_cm_hide(_CmMnoOutsideAImpl(), n)), _cm_mnl_foo(_cm_hide(_CmMnoOutsideB(), n)),
    _cm_mnl_foo(_cm_hide(_CmMnoOutsideC(), n)), _cm_mnl_foo(_cm_hide(_CmMnoOutsideDImpl(), n)),
    _cm_mnl_foo(_cm_hide(_CmMnoOutsideE(), n)), _cm_mnl_foo(_cm_hide(_CmMnoOutsideF(), n)),
    _cm_mnl_foo(_cm_hide(_CmMnoOutsideG(), n)))

# mixin/mixin_class_part and its part mixin_class_part_lib: A and the abstract B mix in MixinClass
abstract type _CmMcpMixinClass end
mutable struct _CmMcpA <: _CmMcpMixinClass
    foo::Int64
end
abstract type _CmMcpB <: _CmMcpMixinClass end
mutable struct _CmMcpBImpl <: _CmMcpB
    foo::Int64
end
_CmMcpA() = _CmMcpA(0)
_CmMcpBImpl() = _CmMcpBImpl(0)
_cm_mcp_foo(c::_CmMcpMixinClass) = c.foo
_cm_mcp_main(n::Int64) = _dw_facts(_cm_mcp_foo(_cm_hide(_CmMcpA(), n)), _cm_mcp_foo(_cm_hide(_CmMcpBImpl(), n)))

# mixin/mixin_class_typedef_lib and mixin_class_typedef: MixinClass mixed in through a typedef inside and outside
# its library
abstract type _CmMctMixinClass end
const _CmMctMixinClassTypeDef = _CmMctMixinClass
mutable struct _CmMctA <: _CmMctMixinClassTypeDef
    foo::Int64
end
mutable struct _CmMctATypeDef <: _CmMctMixinClassTypeDef
    foo::Int64
end
abstract type _CmMctBTypeDef <: _CmMctMixinClassTypeDef end
mutable struct _CmMctBTypeDefImpl <: _CmMctBTypeDef
    foo::Int64
end
_CmMctA() = _CmMctA(0)
_CmMctATypeDef() = _CmMctATypeDef(0)
_CmMctBTypeDefImpl() = _CmMctBTypeDefImpl(0)
_cm_mct_foo(c::_CmMctMixinClass) = c.foo
_cm_mct_main(n::Int64) = _dw_facts(_cm_mct_foo(_cm_hide(_CmMctA(), n)), _cm_mct_foo(_cm_hide(_CmMctATypeDef(), n)),
    _cm_mct_foo(_cm_hide(_CmMctBTypeDefImpl(), n)))

# mixin/mixin_class_typedef_outside_of_library_lib, its lib2's typedef ATypeDef of MixinClass, and the test
abstract type _CmMtoMixinClass end
const _CmMtoATypeDef = _CmMtoMixinClass
mutable struct _CmMtoA <: _CmMtoATypeDef
    foo::Int64
end
abstract type _CmMtoB <: _CmMtoATypeDef end
mutable struct _CmMtoBImpl <: _CmMtoB
    foo::Int64
end
_CmMtoA() = _CmMtoA(0)
_CmMtoBImpl() = _CmMtoBImpl(0)
_cm_mto_foo(c::_CmMtoMixinClass) = c.foo
_cm_mto_main(n::Int64) = _dw_facts(_cm_mto_foo(_cm_hide(_CmMtoA(), n)), _cm_mto_foo(_cm_hide(_CmMtoBImpl(), n)))

# mixin/mixin_class_typedef_used_outside_lib and mixin_class_typedef_used_outside: a typedef outside MixinClass's
# library, mixed in
abstract type _CmMtuMixinClass end
const _CmMtuATypeDef = _CmMtuMixinClass
mutable struct _CmMtuA <: _CmMtuATypeDef
    foo::Int64
end
abstract type _CmMtuB <: _CmMtuATypeDef end
mutable struct _CmMtuBImpl <: _CmMtuB
    foo::Int64
end
_CmMtuA() = _CmMtuA(0)
_CmMtuBImpl() = _CmMtuBImpl(0)
_cm_mtu_foo(c::_CmMtuMixinClass) = c.foo
_cm_mtu_main(n::Int64) = _dw_facts(_cm_mtu_foo(_cm_hide(_CmMtuA(), n)), _cm_mtu_foo(_cm_hide(_CmMtuBImpl(), n)))

_g("dart_class_modifiers", Any[
    ("base_class_base_subtype", (n::Int64) -> _cm_bbs_main(n), Int64(1)),
    ("base_class_extend_outside", (n::Int64) -> _cm_bco_main(n), Int64(1)),
    ("base_class_extend", (n::Int64) -> _cm_bce_main(n), Int64(1)),
    ("base_class_implement", (n::Int64) -> _cm_bci_main(n), Int64(1)),
    ("base_class_mixin_on", (n::Int64) -> _cm_bmo_main(n), Int64(1)),
    ("base_class_part", (n::Int64) -> _cm_bcp_main(n), Int64(1)),
    ("base_class_subtype_base_final_or_sealed", (n::Int64) -> _cm_bsb_main(n), Int64(1)),
    ("base_class_syntax_mixin_class", (n::Int64) -> _cm_bsmc_main(n), Int64(1)),
    ("base_class_syntax_mixin", (n::Int64) -> _cm_bsm_main(n), Int64(1)),
    ("base_class_syntax", (n::Int64) -> _cm_bsy_main(n), Int64(1)),
    ("base_class_typedef_outside_of_library", (n::Int64) -> _cm_bto_main(n), Int64(1)),
    ("base_class_typedef", (n::Int64) -> _cm_bct_main(n), Int64(1)),
    ("base_mixin_typedef_with_outside", (n::Int64) -> _cm_bmto_main(n), Int64(1)),
    ("base_mixin_typedef_with", (n::Int64) -> _cm_bmtw_main(n), Int64(1)),
    ("base_mixin_with_outside", (n::Int64) -> _cm_bmwo_main(n), Int64(1)),
    ("base_mixin_with", (n::Int64) -> _cm_bmwi_main(n), Int64(1)),
    ("final_class_extend", (n::Int64) -> _cm_fel_main(n), Int64(1)),
    ("final_class_extends_base_outside", (n::Int64) -> _cm_febo_main(n), Int64(1)),
    ("final_class_final_subtype", (n::Int64) -> _cm_ffs_main(n), Int64(1)),
    ("final_class_implement", (n::Int64) -> _cm_fil_main(n), Int64(1)),
    ("final_class_part", (n::Int64) -> _cm_fcp_main(n), Int64(1)),
    ("final_class_subtype_base_final_or_sealed", (n::Int64) -> _cm_fsb_main(n), Int64(1)),
    ("final_class_typedef_outside_of_library", (n::Int64) -> _cm_fto_main(n), Int64(1)),
    ("final_class_typedef", (n::Int64) -> _cm_fct_main(n), Int64(1)),
    ("final_class_with_base_outside", (n::Int64) -> _cm_fwbo_main(n), Int64(1)),
    ("interface_class_extend", (n::Int64) -> _cm_iel_main(n), Int64(1)),
    ("interface_class_implement_outside", (n::Int64) -> _cm_iio_main(n), Int64(1)),
    ("interface_class_implement", (n::Int64) -> _cm_iii_main(n), Int64(1)),
    ("interface_class_interface_subtype", (n::Int64) -> _cm_iis_main(n), Int64(1)),
    ("interface_class_mixin_on", (n::Int64) -> _cm_imo_main(n), Int64(1)),
    ("interface_class_part", (n::Int64) -> _cm_icp_main(n), Int64(1)),
    ("interface_class_typedef_outside_of_library", (n::Int64) -> _cm_ito_main(n), Int64(1)),
    ("interface_class_typedef", (n::Int64) -> _cm_ict_main(n), Int64(1)),
    ("mixin_class_base", (n::Int64) -> _cm_mcb_main(n), Int64(1)),
    ("mixin_class_generative_constructor_trivial", (n::Int64) -> _cm_mgc_main(n), Int64(1)),
    ("mixin_class_inside_library", (n::Int64) -> _cm_mil_main(n), Int64(1)),
    ("mixin_class_no_modifier_old_version", (n::Int64) -> _cm_mno_main(n), Int64(1)),
    ("mixin_class_on_inside_library", (n::Int64) -> _cm_moi_main(n), Int64(1)),
    ("mixin_class_on_outside_library", (n::Int64) -> _cm_moo_main(n), Int64(1)),
    ("mixin_class_outside_library", (n::Int64) -> _cm_mol_main(n), Int64(1)),
    ("mixin_class_part", (n::Int64) -> _cm_mcp_main(n), Int64(1)),
    ("mixin_class_typedef_outside_of_library", (n::Int64) -> _cm_mto_main(n), Int64(1)),
    ("mixin_class_typedef", (n::Int64) -> _cm_mct_main(n), Int64(1)),
    ("mixin_class_typedef_used_outside", (n::Int64) -> _cm_mtu_main(n), Int64(1)),
])
