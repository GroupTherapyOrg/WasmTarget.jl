module WasmTargetTablesExt

using Base.Experimental: @overlay
using Tables
using WasmTarget: EXT_METHOD_TABLE

# A table's schema names its columns and their types in its own type, or, for a table of very many columns, holds them in two vectors: Tables'
# own form, which every reader of a schema takes. Columns only run time knows would make a type as the program runs, so they are held
@overlay EXT_METHOD_TABLE Tables.Schema(names, types; stored::Bool = false) = Tables.Schema{nothing,nothing}([Tables.sym(x) for x in names], types === nothing ? nothing : Type[T for T in types])
# (Tables' method for a tuple type, which the one above would stand before: what the schema of a named tuple of columns is made by)
@overlay EXT_METHOD_TABLE Tables.Schema(names::Tuple{Vararg{Symbol}}, ::Type{T}) where {T<:Tuple} = Tables.Schema{nothing,nothing}(Symbol[x for x in names], Type[fieldtype(T, i) for i in 1:fieldcount(T)])

end # module WasmTargetTablesExt
