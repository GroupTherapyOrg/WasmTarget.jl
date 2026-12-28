# CSV and DataFrames: a file read, a table made, chosen from, sorted and written
module TablePrograms
using CSV, DataFrames, Dates, Statistics
people(n) = DataFrame(name = ["ann", "bob", "cy"], age = [30, 25, 40 + n], score = [1.5, 2.5, 3.5])
f1(n::Int64) = (d = CSV.read(IOBuffer("a,b\n1,2\n3,$n"), DataFrame); string(nrow(d), " ", d.a, " ", d.b))
f2(n::Int64) = (d = people(n); d.double = d.score .* 2; string(size(d), " ", names(d), " ", sum(d.double), " ", mean(d.age)))
f3(n::Int64) = (d = people(n); e = d[d.age .> 28, [:name, :age]]; string(e.name, " ", e.age, " ", nrow(e)))
f4(n::Int64) = (d = sort(people(n), :age); string(d.name, " ", d[1, :age]))
f5(n::Int64) = string(people(n))
f6(n::Int64) = (io = IOBuffer(); CSV.write(io, people(n)); String(take!(io)))
f7(n::Int64) = string(DataFrame(a = [1, missing, n], b = 'a':'c', c = [1.0, -2.25, 1e10]))
f8(n::Int64) = string(first(people(n), 2), "\n", people(n)[2, :name])
# columns CSV has a form of its own for (a missing number, a date), and those it has not (a Symbol, a Char)
f9(n::Int64) = (io = IOBuffer(); CSV.write(io, DataFrame(a = [1, missing, n], b = [:x, :y, :z], c = 'a':'c', d = Date(2026, 1, n) .+ Day.(0:2))); String(take!(io)))
end
