# CSV and DataFrames: a table made, chosen from, sorted, grouped and written (one read from a file: csv.jl)
module TablePrograms
using CSV, DataFrames, Dates, Statistics
people(n) = DataFrame(name = ["ann", "bob", "cy"], age = [30, 25, 40 + n], score = [1.5, 2.5, 3.5])
f2(n::Int64) = (d = people(n); d.double = d.score .* 2; string(size(d), " ", names(d), " ", sum(d.double), " ", mean(d.age)))
f3(n::Int64) = (d = people(n); e = d[d.age .> 28, [:name, :age]]; string(e.name, " ", e.age, " ", nrow(e)))
f4(n::Int64) = (d = sort(people(n), :age); string(d.name, " ", d[1, :age]))
f5(n::Int64) = string(people(n))
f6(n::Int64) = (io = IOBuffer(); CSV.write(io, people(n)); String(take!(io)))
f7(n::Int64) = string(DataFrame(a = [1, missing, n], b = 'a':'c', c = [1.0, -2.25, 1e10]))
f8(n::Int64) = string(first(people(n), 2), "\n", people(n)[2, :name])
# columns CSV has a form of its own for (a missing number, a date), and those it has not (a Symbol, a Char)
f9(n::Int64) = (io = IOBuffer(); CSV.write(io, DataFrame(a = [1, missing, n], b = [:x, :y, :z], c = 'a':'c', d = Date(2026, 1, n) .+ Day.(0:2))); String(take!(io)))
# groups, by values that are few (numbers from least to most, text as it comes), by those that are many, by two columns, and sorted
sales(n) = DataFrame(city = ["b", "a", "b", "c", "a"], year = [2, 1, n, 1, 2], x = [1.5, 2.0, 3.0, 4.0, 5.0])
totals(g) = join((string(first(k.city), first(k.year), "=", sum(k.x)) for k in g), " ")
f10(n::Int64) = string(totals(groupby(sales(n), :city)), "; ", totals(groupby(sales(n), :year)))
f11(n::Int64) = string(totals(groupby(sales(n), [:city, :year])), "; ", totals(groupby(sales(n), :city; sort = true)))
f13(n::Int64) = (s = CSV.Tables.schema((a = [n], b = ["x"])); t = CSV.Tables.Schema((:a, :b), Tuple{Int64,Float64}); string(join(s.names, ","), s.types[1], s.types[2], join(t.names, ","), t.types[1], t.types[2], n))
f12(n::Int64) = (s = CSV.Tables.Schema([:a, :b], nothing); string(join(s.names, ","), s.types, join(CSV.Tables.Schema((:a, :b), (Int, String)).types, ","), n))
end
