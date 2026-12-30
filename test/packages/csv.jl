# CSV and DataFrames: a table read from a file, whose columns are of any type CSV finds, and written again
module CSVPrograms
using CSV, DataFrames
file(n) = IOBuffer("city,year,x\nb,2,1.5\na,1,2.0\nb,$n,3.0\nc,1,4.0\na,2,5.0")
f1(n::Int64) = (d = CSV.read(IOBuffer("a,b\n1,2\n3,$n"), DataFrame); string(nrow(d), " ", d.a, " ", d.b))
f2(n::Int64) = (io = IOBuffer(); CSV.write(io, CSV.read(file(n), DataFrame)); String(take!(io)))
end
