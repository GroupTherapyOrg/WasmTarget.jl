# The Dates standard library.
using Dates

function main(n::Int64)
    start = Date(2026, 1, 31)
    for k in 0:n
        day = start + Month(k)
        println(Dates.format(day, "yyyy-mm-dd e"), "  day ", dayofyear(day), " of ", daysinyear(day))
    end
    println(DateTime("2026-03-01T12:30:00") - DateTime("2026-02-28T00:00:00"))
end
