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

# ---- MLIR Type -> TensorSpec --------------------------------------------------------------------

function _mlir_eltype_to_julia(t::IR.Type)::DataType
    s = string(t)
    s == "f32" && return Float32
    s == "f64" && return Float64
    s == "f16" && return Float32
    s == "bf16" && return Float32
    s == "i1" && return Bool
    s == "i8" && return Int8
    s == "ui8" && return UInt8
    s == "si8" && return Int8
    s == "i16" && return Int16
    s == "ui16" && return UInt16
    s == "si16" && return Int16
    s == "i32" && return Int32
    s == "ui32" && return UInt32
    s == "si32" && return Int32
    s == "i64" && return Int64
    s == "ui64" && return UInt64
    s == "si64" && return Int64
    error("WasmTargetReactantExt: unsupported MLIR element type `$s`")
end

function _mlir_type_to_spec(t::IR.Type)::TensorSpec
    if API.mlirTypeIsATensor(t)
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

function _read_dense_elements(attr::IR.Attribute)
    t = IR.Type(API.mlirAttributeGetType(attr))
    spec = _mlir_type_to_spec(t)
    et = spec.eltype
    n = spec.len
    is_splat = Bool(API.mlirDenseElementsAttrIsSplat(attr))

    if et === Bool
        if is_splat
            v = Bool(API.mlirDenseElementsAttrGetBoolSplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            data = Bool[Bool(API.mlirDenseElementsAttrGetBoolValue(attr, i - 1)) for i in 1:n]
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === Float32
        raw_et = string(IR.Type(API.mlirShapedTypeGetElementType(t)))
        if raw_et == "f32"
            if is_splat
                v = Float32(API.mlirDenseElementsAttrGetFloatSplatValue(attr))
                return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
            else
                ptr = Ptr{Float32}(API.mlirDenseElementsAttrGetRawData(attr))
                data = Vector{Float32}(undef, n)
                unsafe_copyto!(pointer(data), ptr, n)
                return (is_splat = false, splat = nothing, data = data, spec = spec)
            end
        else
            # f16 / bf16 promoted to Float32
            if is_splat
                v = Float32(API.mlirDenseElementsAttrGetFloatSplatValue(attr))
                return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
            else
                data = Float32[Float32(API.mlirDenseElementsAttrGetFloatValue(attr, i - 1)) for i in 1:n]
                return (is_splat = false, splat = nothing, data = data, spec = spec)
            end
        end
    elseif et === Float64
        if is_splat
            v = Float64(API.mlirDenseElementsAttrGetDoubleSplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            ptr = Ptr{Float64}(API.mlirDenseElementsAttrGetRawData(attr))
            data = Vector{Float64}(undef, n)
            unsafe_copyto!(pointer(data), ptr, n)
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === Int64
        if is_splat
            v = Int64(API.mlirDenseElementsAttrGetInt64SplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            ptr = Ptr{Int64}(API.mlirDenseElementsAttrGetRawData(attr))
            data = Vector{Int64}(undef, n)
            unsafe_copyto!(pointer(data), ptr, n)
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === UInt64
        if is_splat
            v = UInt64(API.mlirDenseElementsAttrGetUInt64SplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            ptr = Ptr{UInt64}(API.mlirDenseElementsAttrGetRawData(attr))
            data = Vector{UInt64}(undef, n)
            unsafe_copyto!(pointer(data), ptr, n)
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === Int32
        if is_splat
            v = Int32(API.mlirDenseElementsAttrGetInt32SplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            ptr = Ptr{Int32}(API.mlirDenseElementsAttrGetRawData(attr))
            data = Vector{Int32}(undef, n)
            unsafe_copyto!(pointer(data), ptr, n)
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === UInt32
        if is_splat
            v = UInt32(API.mlirDenseElementsAttrGetUInt32SplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            ptr = Ptr{UInt32}(API.mlirDenseElementsAttrGetRawData(attr))
            data = Vector{UInt32}(undef, n)
            unsafe_copyto!(pointer(data), ptr, n)
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === Int16
        if is_splat
            v = Int16(API.mlirDenseElementsAttrGetInt16Value(attr, 0))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            data = Int16[Int16(API.mlirDenseElementsAttrGetInt16Value(attr, i - 1)) for i in 1:n]
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === UInt16
        if is_splat
            v = UInt16(API.mlirDenseElementsAttrGetUInt16Value(attr, 0))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            data = UInt16[UInt16(API.mlirDenseElementsAttrGetUInt16Value(attr, i - 1)) for i in 1:n]
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === Int8
        if is_splat
            v = Int8(API.mlirDenseElementsAttrGetInt8SplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            data = Int8[Int8(API.mlirDenseElementsAttrGetInt8Value(attr, i - 1)) for i in 1:n]
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    elseif et === UInt8
        if is_splat
            v = UInt8(API.mlirDenseElementsAttrGetUInt8SplatValue(attr))
            return (is_splat = true, splat = v, data = fill(v, n), spec = spec)
        else
            data = UInt8[UInt8(API.mlirDenseElementsAttrGetUInt8Value(attr, i - 1)) for i in 1:n]
            return (is_splat = false, splat = nothing, data = data, spec = spec)
        end
    end
    error("WasmTargetReactantExt: unsupported DenseElementsAttr element type $et")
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
    next_id::Int
    val_map::Dict{Ptr{Cvoid},Int}
end

function _val_ptr(v::IR.Value)::Ptr{Cvoid}
    return v.ref.ptr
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

function _extract_region(st::_ExtractState, reg::IR.Region)::HloRegion
    blk = IR.first_block(reg)
    args = HloVal[_bind_val!(st, IR.argument(blk, i)) for i in 1:IR.nargs(blk)]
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
        operands = Int[_lookup_val(st, IR.operand(op, k)) for k in 1:IR.noperands(op)]
        results = HloVal[_bind_val!(st, IR.result(op, k)) for k in 1:IR.nresults(op)]
        attrs = _extract_op_attrs(op)
        subregions = HloRegion[_extract_region(st, IR.region(op, r)) for r in 1:IR.nregions(op)]
        push!(ops, HloOp(nm, operands, results, attrs, subregions))
    end
    return HloRegion(args, ops, returns)
end

function extract_hlo_module(mod::IR.Module)::HloModule
    mlir_text = string(mod)
    main_fn = nothing
    helpers = Dict{String,HloFunc}()
    for op in IR.body(mod)
        IR.name(op) == "func.func" || continue
        sym = _read_string_ref(API.mlirStringAttrGetValue(IR.getattr(op, "sym_name")))
        st = _ExtractState(1, Dict{Ptr{Cvoid},Int}())
        reg = _extract_region(st, IR.region(op, 1))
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
