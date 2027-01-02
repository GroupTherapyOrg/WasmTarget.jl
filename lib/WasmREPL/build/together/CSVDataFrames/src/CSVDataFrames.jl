# What a page compiles for a table read from a file, with both packages loaded: CSV's methods make stale what DataFrames' own file has of it, in
# native Julia too, where the first table takes 20 times as long then.
module CSVDataFrames
using PrecompileTools, CSV, DataFrames
@compile_workload begin
    d = CSV.read(IOBuffer("a,b,c,d\n1,2.5,x,2026-01-02\n2,,y,2026-01-03\n"), DataFrame)
    sprint(show, MIME("text/plain"), d)
    sprint(show, MIME("text/plain"), describe(d))
    sprint(show, MIME("text/plain"), combine(groupby(d, :c), :a => sum => :n))
    sprint(show, MIME("text/plain"), sort(d[d.a .> 1, :], :a))
    sprint(CSV.write, d)
end
end
