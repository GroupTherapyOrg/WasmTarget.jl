# Pure-Julia StableHLO IR representation extracted directly from Reactant.MLIR.IR.Module
# via the official MLIR and StableHLO C-APIs (zero MLIR pointers retained after extraction).

struct TensorSpec
    eltype::DataType
    mlir_shape::Vector{Int}   # Row-major MLIR dimensions (d_0, d_1, ..., d_{r-1})
    julia_shape::Vector{Int}  # Column-major Julia dimensions = reverse(mlir_shape)
    len::Int                  # Total number of elements (prod(mlir_shape), 1 for 0-D scalar)
end

function TensorSpec(eltype::DataType, mlir_shape::Vector{Int})
    len = isempty(mlir_shape) ? 1 : prod(mlir_shape)
    return TensorSpec(eltype, mlir_shape, reverse(mlir_shape), len)
end

struct HloVal
    id::Int
    spec::TensorSpec
end

mutable struct HloRegion
    args::Vector{HloVal}
    ops::Vector{Any}          # Vector{HloOp}
    returns::Vector{Int}
end

struct HloOp
    name::String
    operands::Vector{Int}
    results::Vector{HloVal}
    attrs::Dict{Symbol,Any}
    regions::Vector{HloRegion}
    loc::String               # the MLIR location, `loc("name"("file":line:col) ...)`
end

struct HloFunc
    name::String
    args::Vector{HloVal}
    ops::Vector{HloOp}
    returns::Vector{Int}
end

struct HloModule
    main::HloFunc
    helpers::Dict{String,HloFunc}
    mlir_text::String
end

# ---- Refusals ------------------------------------------------------------------------------------

"""
    UnsupportedReactantOp

What the bridge cannot compile: the operation's name, the backend, the reason, and the MLIR location
of the operation. Thrown while lowering, so no module is ever made with a wrong answer in it.
"""
struct UnsupportedReactantOp <: Exception
    op::String
    backend::Symbol
    reason::String
    loc::String
    source::String            # the frames of the caller's Julia code, when a retrace found them
end

function Base.showerror(io::IO, e::UnsupportedReactantOp)
    print(io, "WasmTarget cannot compile the operation `", e.op, "` for backend = :", e.backend, ": ", e.reason)
    if !isempty(e.source)
        print(io, "\nIt comes from:\n", e.source)
    elseif !isempty(e.loc) && !occursin("unknown", e.loc)
        print(io, "\nMLIR location: ", e.loc)
    end
end

# ---- MLIR Type -> TensorSpec --------------------------------------------------------------------

struct UnsupportedElementType <: Exception
    reason::String
end
Base.showerror(io::IO, e::UnsupportedElementType) = print(io, e.reason)

# The element types of the StableHLO specification ("Types") that have a Julia type WasmTarget compiles.
const _MLIR_ELTYPES = Dict{String,DataType}(
    "f64" => Float64, "f32" => Float32, "f16" => Float16,
    "complex<f32>" => ComplexF32, "complex<f64>" => ComplexF64,
    "i1" => Bool, "i8" => Int8, "i16" => Int16, "i32" => Int32, "i64" => Int64,
    "si8" => Int8, "si16" => Int16, "si32" => Int32, "si64" => Int64,
    "ui8" => UInt8, "ui16" => UInt16, "ui32" => UInt32, "ui64" => UInt64,
)

function _mlir_eltype_to_julia(t::IR.Type)::DataType
    s = string(t)
    haskey(_MLIR_ELTYPES, s) && return _MLIR_ELTYPES[s]
    s == "bf16" && throw(UnsupportedElementType("the element type BFloat16 is not supported; convert the data to Float32 (or Float16) first"))
    occursin("quant", s) && throw(UnsupportedElementType("quantized element types are not supported (`$s`)"))
    throw(UnsupportedElementType("the element type `$s` is not supported"))
end

function _mlir_type_to_spec(t::IR.Type)::TensorSpec
    if API.mlirTypeIsATensor(t)
        Bool(API.mlirShapedTypeHasRank(t)) && Bool(API.mlirShapedTypeHasStaticShape(t)) ||
            throw(UnsupportedElementType("its shape is known only at run time (`$(string(t))`); every array must have a fixed size"))
        r = Int(API.mlirShapedTypeGetRank(t))
        dims = Int[Int(API.mlirShapedTypeGetDimSize(t, i - 1)) for i in 1:r]
        et = _mlir_eltype_to_julia(IR.Type(API.mlirShapedTypeGetElementType(t)))
        return TensorSpec(et, dims)
    else
        et = _mlir_eltype_to_julia(t)
        return TensorSpec(et, Int[])
    end
end

# ---- MLIR Attribute Extractors (Direct C-API, Zero Regex) ---------------------------------------

function _read_dense_i64_array(attr::IR.Attribute)::Vector{Int}
    n = Int(API.mlirDenseArrayGetNumElements(attr))
    return Int[Int(API.mlirDenseI64ArrayGetElement(attr, i - 1)) for i in 1:n]
end

function _read_dense_bool_array(attr::IR.Attribute)::Vector{Bool}
    n = Int(API.mlirDenseArrayGetNumElements(attr))
    return Bool[Bool(API.mlirDenseBoolArrayGetElement(attr, i - 1)) for i in 1:n]
end

# MLIR holds a dense constant as its elements' little-endian bytes, one element for a splat. An i1 is
# read through its accessor, its storage being bit-packed in some versions of MLIR.
function _read_dense_elements(attr::IR.Attribute)
    t = IR.Type(API.mlirAttributeGetType(attr))
    spec = _mlir_type_to_spec(t)
    T = spec.eltype
    n = spec.len
    is_splat = Bool(API.mlirDenseElementsAttrIsSplat(attr))
    n == 0 && return (is_splat = false, splat = nothing, data = T[], spec = spec)
    stored = is_splat ? 1 : n
    vals = if T === Bool
        is_splat ? Bool[Bool(API.mlirDenseElementsAttrGetBoolSplatValue(attr))] :
            Bool[Bool(API.mlirDenseElementsAttrGetBoolValue(attr, i - 1)) for i in 1:n]
    else
        local out = Vector{T}(undef, stored)
        GC.@preserve out unsafe_copyto!(Ptr{UInt8}(pointer(out)), Ptr{UInt8}(API.mlirDenseElementsAttrGetRawData(attr)), stored * sizeof(T))
        out
    end
    is_splat && return (is_splat = true, splat = vals[1], data = fill(vals[1], n), spec = spec)
    return (is_splat = false, splat = nothing, data = vals, spec = spec)
end

function _read_string_ref(sr)::String
    sr.length == 0 && return ""
    return unsafe_string(Ptr{UInt8}(sr.data), sr.length)
end

function _read_dot_dims(attr::IR.Attribute)
    lb = Int[Int(API.stablehloDotDimensionNumbersGetLhsBatchingDimensionsElem(attr, i - 1))
             for i in 1:Int(API.stablehloDotDimensionNumbersGetLhsBatchingDimensionsSize(attr))]
    rb = Int[Int(API.stablehloDotDimensionNumbersGetRhsBatchingDimensionsElem(attr, i - 1))
             for i in 1:Int(API.stablehloDotDimensionNumbersGetRhsBatchingDimensionsSize(attr))]
    lc = Int[Int(API.stablehloDotDimensionNumbersGetLhsContractingDimensionsElem(attr, i - 1))
             for i in 1:Int(API.stablehloDotDimensionNumbersGetLhsContractingDimensionsSize(attr))]
    rc = Int[Int(API.stablehloDotDimensionNumbersGetRhsContractingDimensionsElem(attr, i - 1))
             for i in 1:Int(API.stablehloDotDimensionNumbersGetRhsContractingDimensionsSize(attr))]
    return (lhs_batch = lb, rhs_batch = rb, lhs_contract = lc, rhs_contract = rc)
end

function _read_conv_dims(attr::IR.Attribute)
    in_b = Int(API.stablehloConvDimensionNumbersGetInputBatchDimension(attr))
    in_f = Int(API.stablehloConvDimensionNumbersGetInputFeatureDimension(attr))
    in_s = Int[Int(API.stablehloConvDimensionNumbersGetInputSpatialDimensionsElem(attr, i - 1))
               for i in 1:Int(API.stablehloConvDimensionNumbersGetInputSpatialDimensionsSize(attr))]
    k_if = Int(API.stablehloConvDimensionNumbersGetKernelInputFeatureDimension(attr))
    k_of = Int(API.stablehloConvDimensionNumbersGetKernelOutputFeatureDimension(attr))
    k_s = Int[Int(API.stablehloConvDimensionNumbersGetKernelSpatialDimensionsElem(attr, i - 1))
              for i in 1:Int(API.stablehloConvDimensionNumbersGetKernelSpatialDimensionsSize(attr))]
    out_b = Int(API.stablehloConvDimensionNumbersGetOutputBatchDimension(attr))
    out_f = Int(API.stablehloConvDimensionNumbersGetOutputFeatureDimension(attr))
    out_s = Int[Int(API.stablehloConvDimensionNumbersGetOutputSpatialDimensionsElem(attr, i - 1))
                for i in 1:Int(API.stablehloConvDimensionNumbersGetOutputSpatialDimensionsSize(attr))]
    return (
        in_batch = in_b, in_feat = in_f, in_spatial = in_s,
        k_in_feat = k_if, k_out_feat = k_of, k_spatial = k_s,
        out_batch = out_b, out_feat = out_f, out_spatial = out_s,
    )
end

function _read_gather_dims(attr::IR.Attribute)
    offset_dims = Int[Int(API.stablehloGatherDimensionNumbersGetOffsetDimsElem(attr, i - 1))
                      for i in 1:Int(API.stablehloGatherDimensionNumbersGetOffsetDimsSize(attr))]
    collapsed = Int[Int(API.stablehloGatherDimensionNumbersGetCollapsedSliceDimsElem(attr, i - 1))
                    for i in 1:Int(API.stablehloGatherDimensionNumbersGetCollapsedSliceDimsSize(attr))]
    op_batch = Int[Int(API.stablehloGatherDimensionNumbersGetOperandBatchingDimsElem(attr, i - 1))
                   for i in 1:Int(API.stablehloGatherDimensionNumbersGetOperandBatchingDimsSize(attr))]
    si_batch = Int[Int(API.stablehloGatherDimensionNumbersGetStartIndicesBatchingDimsElem(attr, i - 1))
                   for i in 1:Int(API.stablehloGatherDimensionNumbersGetStartIndicesBatchingDimsSize(attr))]
    start_map = Int[Int(API.stablehloGatherDimensionNumbersGetStartIndexMapElem(attr, i - 1))
                    for i in 1:Int(API.stablehloGatherDimensionNumbersGetStartIndexMapSize(attr))]
    idx_vec_dim = Int(API.stablehloGatherDimensionNumbersGetIndexVectorDim(attr))
    return (
        offset_dims = offset_dims,
        collapsed_slice_dims = collapsed,
        operand_batching_dims = op_batch,
        start_indices_batching_dims = si_batch,
        start_index_map = start_map,
        index_vector_dim = idx_vec_dim,
    )
end

function _read_scatter_dims(attr::IR.Attribute)
    upd_win = Int[Int(API.stablehloScatterDimensionNumbersGetUpdateWindowDimsElem(attr, i - 1))
                  for i in 1:Int(API.stablehloScatterDimensionNumbersGetUpdateWindowDimsSize(attr))]
    ins_win = Int[Int(API.stablehloScatterDimensionNumbersGetInsertedWindowDimsElem(attr, i - 1))
                  for i in 1:Int(API.stablehloScatterDimensionNumbersGetInsertedWindowDimsSize(attr))]
    in_batch = Int[Int(API.stablehloScatterDimensionNumbersGetInputBatchingDimsElem(attr, i - 1))
                   for i in 1:Int(API.stablehloScatterDimensionNumbersGetInputBatchingDimsSize(attr))]
    si_batch = Int[Int(API.stablehloScatterDimensionNumbersGetScatterIndicesBatchingDimsElem(attr, i - 1))
                   for i in 1:Int(API.stablehloScatterDimensionNumbersGetScatterIndicesBatchingDimsSize(attr))]
    sc_map = Int[Int(API.stablehloScatterDimensionNumbersGetScatteredDimsToOperandDimsElem(attr, i - 1))
                 for i in 1:Int(API.stablehloScatterDimensionNumbersGetScatteredDimsToOperandDimsSize(attr))]
    idx_vec_dim = Int(API.stablehloDimensionNumbersGetIndexVectorDim(attr))
    return (
        update_window_dims = upd_win,
        inserted_window_dims = ins_win,
        input_batching_dims = in_batch,
        scatter_indices_batching_dims = si_batch,
        scatter_dims_to_operand_dims = sc_map,
        index_vector_dim = idx_vec_dim,
    )
end

function _extract_op_attrs(op::IR.Operation)::Dict{Symbol,Any}
    attrs = Dict{Symbol,Any}()
    n = Int(API.mlirOperationGetNumAttributes(op))
    for i in 1:n
        na = API.mlirOperationGetAttribute(op, i - 1)
        key = Symbol(_read_string_ref(API.mlirIdentifierStr(na.name)))
        attr = IR.Attribute(na.attribute)
        if Bool(API.mlirAttributeIsADenseElements(attr))
            attrs[key] = _read_dense_elements(attr)
        elseif Bool(API.mlirAttributeIsADenseI64Array(attr))
            attrs[key] = _read_dense_i64_array(attr)
        elseif Bool(API.mlirAttributeIsADenseBoolArray(attr))
            attrs[key] = _read_dense_bool_array(attr)
        elseif Bool(API.stablehloAttributeIsADotDimensionNumbers(attr))
            attrs[key] = _read_dot_dims(attr)
        elseif Bool(API.stablehloAttributeIsAConvDimensionNumbers(attr))
            attrs[key] = _read_conv_dims(attr)
        elseif Bool(API.stablehloAttributeIsAGatherDimensionNumbers(attr))
            attrs[key] = _read_gather_dims(attr)
        elseif Bool(API.stablehloAttributeIsAScatterDimensionNumbers(attr))
            attrs[key] = _read_scatter_dims(attr)
        elseif Bool(API.stablehloAttributeIsAComparisonDirectionAttr(attr))
            attrs[key] = Symbol(_read_string_ref(API.stablehloComparisonDirectionAttrGetValue(attr)))
        elseif Bool(API.stablehloAttributeIsAComparisonTypeAttr(attr))
            attrs[key] = Symbol(_read_string_ref(API.stablehloComparisonTypeAttrGetValue(attr)))
        elseif Bool(API.mlirAttributeIsABool(attr))
            attrs[key] = Bool(API.mlirBoolAttrGetValue(attr))
        elseif Bool(API.mlirAttributeIsAInteger(attr))
            attrs[key] = Int64(API.mlirIntegerAttrGetValueInt(attr))
        elseif Bool(API.mlirAttributeIsAFloat(attr))
            attrs[key] = Float64(API.mlirFloatAttrGetValueDouble(attr))
        elseif Bool(API.mlirAttributeIsAFlatSymbolRef(attr))
            attrs[key] = _read_string_ref(API.mlirFlatSymbolRefAttrGetValue(attr))
        elseif Bool(API.mlirAttributeIsAString(attr))
            attrs[key] = _read_string_ref(API.mlirStringAttrGetValue(attr))
        else
            attrs[key] = string(attr)
        end
    end
    return attrs
end

# ---- MLIR Value ID Assignment & Recursive Region Extraction -------------------------------------

mutable struct _ExtractState
    backend::Symbol
    next_id::Int
    val_map::Dict{Ptr{Cvoid},Int}
end

function _val_ptr(v::IR.Value)::Ptr{Cvoid}
    return v.ref.ptr
end

# `f()`, a type it cannot represent refused as the operation `op`.
function _refusing_types(f, st::_ExtractState, op::String, loc::String)
    try
        return f()
    catch e
        e isa UnsupportedElementType || rethrow()
        throw(UnsupportedReactantOp(op, st.backend, e.reason, loc, ""))
    end
end

function _bind_val!(st::_ExtractState, v::IR.Value)::HloVal
    id = st.next_id
    st.next_id += 1
    st.val_map[_val_ptr(v)] = id
    return HloVal(id, _mlir_type_to_spec(IR.type(v)))
end

function _lookup_val(st::_ExtractState, v::IR.Value)::Int
    p = _val_ptr(v)
    haskey(st.val_map, p) || error("WasmTargetReactantExt: unresolved MLIR SSA value $v")
    return st.val_map[p]
end

function _extract_region(st::_ExtractState, reg::IR.Region, owner::String)::HloRegion
    blk = IR.first_block(reg)
    args = _refusing_types(st, owner, "") do
        HloVal[_bind_val!(st, IR.argument(blk, i)) for i in 1:IR.nargs(blk)]
    end
    ops = Any[]
    returns = Int[]
    for op in blk
        nm = IR.name(op)
        if nm == "func.return" || nm == "stablehlo.return"
            for k in 1:IR.noperands(op)
                push!(returns, _lookup_val(st, IR.operand(op, k)))
            end
            continue
        end
        loc = string(IR.location(op))
        operands = Int[_lookup_val(st, IR.operand(op, k)) for k in 1:IR.noperands(op)]
        results, attrs = _refusing_types(st, nm, loc) do
            HloVal[_bind_val!(st, IR.result(op, k)) for k in 1:IR.nresults(op)], _extract_op_attrs(op)
        end
        # a region is extracted only for the operations of the bridge: another one's (a kernel's, a
        # solver's) can hold types and terminators that are not StableHLO's
        subregions = startswith(nm, "stablehlo.") ?
            HloRegion[_extract_region(st, IR.region(op, r), nm) for r in 1:IR.nregions(op)] : HloRegion[]
        push!(ops, HloOp(nm, operands, results, attrs, subregions, loc))
    end
    return HloRegion(args, ops, returns)
end

function extract_hlo_module(mod::IR.Module, backend::Symbol)::HloModule
    mlir_text = string(mod)
    main_fn = nothing
    helpers = Dict{String,HloFunc}()
    # one numbering for the whole module: the code generator keys shapes and constants by value id
    st = _ExtractState(backend, 1, Dict{Ptr{Cvoid},Int}())
    for op in IR.body(mod)
        IR.name(op) == "func.func" || continue
        sym = _read_string_ref(API.mlirStringAttrGetValue(IR.getattr(op, "sym_name")))
        reg = _extract_region(st, IR.region(op, 1), "func.func @$sym")
        fn = HloFunc(sym, reg.args, HloOp[x for x in reg.ops], reg.returns)
        if sym == "main"
            main_fn = fn
        else
            helpers[sym] = fn
        end
    end
    main_fn === nothing && error("WasmTargetReactantExt: MLIR module contains no `func.func @main`")
    return HloModule(main_fn, helpers, mlir_text)
end
