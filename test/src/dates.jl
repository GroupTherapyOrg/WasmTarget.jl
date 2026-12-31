# Dates (ext/WasmTargetDatesExt.jl): a format whose text is a constant, read as the program is compiled, and one only run time knows,
# written and read; the time of day and its place in the calendar where the host is (src/julia/trim/base.jl). Against native Julia.
module DatesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Constants
using Dates
using Dates: format, value
a1(n::Int64) = format(DateTime(2026, 1, n, 4, 5, 6), "yyyy-mm-dd HH:MM")
a2(n::Int64) = format(DateTime(2026, n, 9, 14, 5, 6, 70), "e E, u U d Y yy I p S.s \\at \\yy")
a3(n::Int64) = string(Date("2026-0$n-09", "yyyy-mm-dd"), DateTime("9 Mar 2026 4PM", "d u y Ip"), Time("12:3$n", "H:M"))
a4(n::Int64) = string(tryparse(Date, "2026-13-0$n"), tryparse(DateTime, "2026-12-0$(n)T01:02:03.4"), DateTime("2026-12-0$n"), dayname(Date(2026, 12, n)))
a5(n::Int64) = string(dateformat"y-m-d", DateFormat("d U y"), format(Date(2026, 12, n), dateformat"u d, y"), round(DateTime(2026, 5, 5, n), Day))
end

# the format is chosen as the program runs
module Chosen
using Dates
using Dates: format, value, parse_components
const FORMATS = ["yyyy/mm/dd e", "d U Y HHMMss.s p", "\\dd-m\\\\y ~ E u I:M", "", "ymd"]
b1(n::Int64) = join([format(DateTime(2026, 11, n, 4n, 5, 6, 120), f) for f in FORMATS], "|")
b2(n::Int64) = string(Date("2026/11/0$n Mon", FORMATS[1]), DateTime("$n November 2026 040506.5 PM", FORMATS[2]))
b3(n::Int64) = try string(Date("2026-11-0$n", FORMATS[n])) catch e; sprint(showerror, e) end
# (the ISO format has a reader of its own, which takes no more digits than the format has)
const ISO_FORMATS = ["yyyy-mm-dd\\THH:MM:SS.s", "yyyy-mm-dd\\THH:MM:SS"]
b20(n::Int64) = join([try string(DateTime(t, ISO_FORMATS[n % 2 + 1])) catch e; sprint(showerror, e) end for t in ("2020-005-015", "2020-05-15T12:30:0$n.5000", "2020-05-15T12:30:0$n.5", "2020-05-1$n", "")], "|")
b5(n::Int64) = (f = DateFormat(FORMATS[n]); string(f, f == DateFormat(FORMATS[n]), f == DateFormat(FORMATS[n + 1]), f == dateformat"yyyy/mm/dd e", dateformat"d U Y HHMMss.s p" == f, f != f))
b6(n::Int64) = (f = DateFormat(FORMATS[n]); g = DateFormat(FORMATS[n]); string(f in Set([g]), f in Set([dateformat"yyyy/mm/dd e"]), length(unique([f, g])), get(Dict(f => n), g, 0)))
# a Dict and a Set made as the program was compiled, asked for a constant format and for one made at run time
const TEXTS = ["yyyy-mm-dd", "dd/mm/yyyy", "HH:MM:SS", "", "x", "xy", "e, dd u yyyy", "y", "yyyymmdd", "d U Y HHMMss.s p", "II:MM p", "\\yy", "α yyyy"]
const TABLE = Dict{DateFormat,Int}(DateFormat(t) => i for (i, t) in enumerate(TEXTS) if i != 5)
const HELD = Set{DateFormat}([dateformat"yyyy-mm-dd", dateformat"HH:MM"])
const TWINS = (dateformat"yyyy-mm-dd", dateformat"dd/mm/yyyy", dateformat"HH:MM:SS")
b8(n::Int64) = string(get(TABLE, TWINS[n], 0), " ", TWINS[n] in HELD, " ", [get(TABLE, DateFormat(t), 0) for t in TEXTS], " ", DateFormat(TEXTS[n]) in HELD, " ", hash(DateFormat(TEXTS[n])) == hash(TWINS[n]))
const PARTS = ["yyyy-mm-dd HH", "yyyy-U-dd I:Mp"]
b7(n::Int64) = string(parse_components("2026-0$n-04 11", DateFormat(PARTS[1 + n ÷ 9])), parse_components("2026-May-0$n 7:3$(n)PM", DateFormat(PARTS[2 - n ÷ 9])))
b4(n::Int64) = try string(Time("12:3$n x", n > 1 ? "H:M" : "H:M \\y")) catch e; sprint(showerror, e) end
end

# the calendar's fields of a moment, across leap days, centuries and both halves of a year
module Calendar
using Dates
using Dates: format, value
c1(n::Int64) = (s = ""; for t in -(n * 10^10):777777777:(n * 10^10); m = Libc.TmStruct(t); s *= string(m.year, " ", m.month, " ", m.mday, " ", m.hour, " ", m.min, " ", m.sec, " ", m.wday, " ", m.yday, " ", m.isdst, "\n"); end; s)
c2(n::Int64) = (s = ""; for y in 1995:5:2040, m in (2, 3, 12); t = datetime2unix(DateTime(y, m, 28, 22)) + 86400n; x = Libc.TmStruct(t); s *= string(x.year, x.month, x.mday, x.hour, x.yday, "\n"); end; s)
c3(n::Int64) = string(DateTime(2020) < now() < DateTime(2100), abs(value(now(UTC) - unix2datetime(time()))) < 2000, today() >= Date(2020))
end

@testset "a date format of a constant text" begin
    texts_match(Constants; inputs = 1:3)
end

@testset "a date format chosen at run time" begin
    texts_match(Chosen; inputs = 1:3)
end

@testset "local time" begin
    # Windows' own C library, which native Julia asks there, has no local time before 1970
    texts_match(Calendar; inputs = 1:3, except = Sys.iswindows() ? (:c1,) : ())
end

module Sizes
using Dates
using Dates: format, value
written(n::Int64)::Int64 = ncodeunits(format(Date(2026, 1, n), "yyyy-mm-dd"))
end
@testset "a module holds the code of its own format alone" begin
    @test length(W.compile(Sizes.written, (Int64,); optimize = false)) < 90_000
end

end # module
