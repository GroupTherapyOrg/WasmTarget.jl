# StableHLO programs of one or a few operations, as text.

# `main` with the given arguments, body and result types
function mlir(args::Vector{String}, body::String, rets::Vector{String}, vals::Vector{String})
    sig = join(["%arg$(i - 1): $a" for (i, a) in enumerate(args)], ", ")
    return """
    module {
      func.func @main($sig) -> ($(join(rets, ", "))) {
        $body
        func.return $(join(vals, ", ")) : $(join(rets, ", "))
      }
    }
    """
end
# elementwise: result %0
unary(op, T, n, O = T) = hlo(mlir(["tensor<$(n)x$T>"], "%0 = stablehlo.$op %arg0 : $(O == T ? "tensor<$(n)x$T>" : "(tensor<$(n)x$T>) -> tensor<$(n)x$O>")", ["tensor<$(n)x$O>"], ["%0"]))
# several elementwise binary operations at once, one result each
function binaries(ops, T, n)
    t = "tensor<$(n)x$T>"
    body = join(["%$(i - 1) = stablehlo.$op %arg0, %arg1 : $t" for (i, op) in enumerate(ops)], "\n    ")
    return hlo(mlir([t, t], body, fill(t, length(ops)), ["%$(i - 1)" for i in 1:length(ops)]))
end
function unaries(ops, T, n)
    t = "tensor<$(n)x$T>"
    body = join(["%$(i - 1) = stablehlo.$op %arg0 : $t" for (i, op) in enumerate(ops)], "\n    ")
    return hlo(mlir([t], body, fill(t, length(ops)), ["%$(i - 1)" for i in 1:length(ops)]))
end
function compares(T, n, kind; suffix = "")
    t, b = "tensor<$(n)x$T>", "tensor<$(n)xi1>"
    dirs = ["EQ", "NE", "LT", "LE", "GT", "GE"]
    body = join(["%$(i - 1) = stablehlo.compare $d, %arg0, %arg1, $kind : ($t, $t) -> $b" for (i, d) in enumerate(dirs)], "\n    ")
    return hlo(mlir([t, t], body, fill(b, 6), ["%$i" for i in 0:5]))
end
function converts(T, n, Os)
    t = "tensor<$(n)x$T>"
    body = join(["%$(i - 1) = stablehlo.convert %arg0 : ($t) -> tensor<$(n)x$O>" for (i, O) in enumerate(Os)], "\n    ")
    return hlo(mlir([t], body, ["tensor<$(n)x$O>" for O in Os], ["%$(i - 1)" for i in 1:length(Os)]))
end

const MLIR_NAME = Dict(
    Float16 => "f16", Float32 => "f32", Float64 => "f64", ComplexF32 => "complex<f32>", ComplexF64 => "complex<f64>",
    Int8 => "i8", Int16 => "i16", Int32 => "i32", Int64 => "i64",
    UInt8 => "ui8", UInt16 => "ui16", UInt32 => "ui32", UInt64 => "ui64", Bool => "i1",
)
# every pair of the values
pairs_of(xs) = ([x for x in xs for _ in xs], [y for _ in xs for y in xs])

const INTS = (Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64)
