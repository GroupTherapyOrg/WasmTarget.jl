# A CSV file read into a data frame.
using CSV, DataFrames

const FILE = """
city,year,rain
Oslo,2024,763.5
Oslo,2025,801.2
Lima,2024,16.4
Lima,2025,
"""

function main(year::Int64)
    table = CSV.read(IOBuffer(FILE), DataFrame)
    println(nrow(table), " rows, columns ", join(names(table), ", "))
    for row in 1:nrow(table)
        table.year[row] == year || continue
        println(table.city[row], ": ", coalesce(table.rain[row], "no data"))
    end
end
