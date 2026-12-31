# The C library's calendar (`localtime_r`, `mktime`, `wcsftime`), over a `struct tm` of `Int32`s: second, minute, hour, day, month from 0, year from
# 1900, weekday from Sunday, day of the year from 0, whether it is summer time. The days are Howard Hinnant's `civil_from_days` and `days_from_civil`.

@noinline host_zone(t::Float64)::Int32 = ccall((:zone, "julia_fast"), Int32, (Float64,), t)
"How many minutes the browser's clock is ahead of UTC at a time."
zone_at(t::Int64)::Int64 = FAST[] ? Int64(host_zone(Float64(t))) : 0
function civil(days::Int64)::Tuple{Int64,Int64,Int64}
    local z = days + 719468
    local era = fld(z, 146097); local doe = z - era * 146097
    local yoe = (doe - doe ÷ 1460 + doe ÷ 36524 - doe ÷ 146096) ÷ 365
    local doy = doe - (365yoe + yoe ÷ 4 - yoe ÷ 100)
    local mp = (5doy + 2) ÷ 153
    local m = mp < 10 ? mp + 3 : mp - 9
    return yoe + era * 400 + (m <= 2), m, doy - (153mp + 2) ÷ 5 + 1
end
function days_from_civil(y_::Int64, m::Int64, d::Int64)::Int64
    local y = y_ - (m <= 2); local era = fld(y, 400); local yoe = y - era * 400
    local doy = (153(m > 2 ? m - 3 : m + 9) + 2) ÷ 5 + d - 1
    return era * 146097 + yoe * 365 + yoe ÷ 4 - yoe ÷ 100 + doy - 719468
end
"The fields of a local time, from seconds since 1970."
function tm_of(t::Int64)::Vector{Int64}
    local here = t + 60zone_at(t)
    local days, s = fld(here, 86400), mod(here, 86400)
    local y, m, d = civil(days)
    local winter = min(zone_at(days_from_civil(y, 1, 1) * 86400), zone_at(days_from_civil(y, 7, 1) * 86400))
    return Int64[s % 60, s ÷ 60 % 60, s ÷ 3600, d, m - 1, y - 1900, mod(days + 4, 7), days - days_from_civil(y, 1, 1), zone_at(t) > winter ? 1 : 0]
end
"Seconds since 1970 of a local time whose fields may be out of their ranges."
function seconds_of(tm::Vector{Int64})::Int64
    local y = 1900 + tm[6] + fld(tm[5], 12)
    local here = (days_from_civil(y, mod(tm[5], 12) + 1, 1) + tm[4] - 1) * 86400 + 3600tm[3] + 60tm[2] + tm[1]
    local t = here - 60zone_at(here)
    return here - 60zone_at(t)
end
read_tm(p::PPtr)::Vector{Int64} = Int64[Int64(load(p, T_.prims[6]::PData, i)::Int32) for i in 0:8]
write_tm!(p::PPtr, tm::Vector{Int64})::Nothing = (for i in 1:9; store!(p, T_.prims[6]::PData, tm[i] % Int32, i - 1); end; nothing)
const DAY_NAMES = String["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTH_NAMES = String["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
two_digits(n::Int64)::String = lpad(string(n), 2, '0')
function time_text(form::String, tm::Vector{Int64})::String
    local out = IOBuffer(); local special = false
    for c in form
        special || (c == '%' ? (special = true) : print(out, c); continue)
        special = false
        local day, month = DAY_NAMES[mod(tm[7], 7)+1], MONTH_NAMES[mod(tm[5], 12)+1]
        local hour = mod(tm[3] + 11, 12) + 1
        print(out, c == 'Y' ? string(tm[6] + 1900) : c == 'y' ? two_digits(mod(tm[6], 100)) : c == 'm' ? two_digits(tm[5] + 1) : c == 'd' ? two_digits(tm[4]) :
            c == 'e' ? lpad(string(tm[4]), 2) : c == 'H' ? two_digits(tm[3]) : c == 'I' ? two_digits(hour) : c == 'M' ? two_digits(tm[2]) : c == 'S' ? two_digits(tm[1]) :
            c == 'p' ? (tm[3] < 12 ? "AM" : "PM") : c == 'a' ? first(day, 3) : c == 'A' ? day : c == 'b' || c == 'h' ? first(month, 3) : c == 'B' ? month :
            c == 'j' ? lpad(string(tm[8] + 1), 3, '0') : c == 'w' ? string(tm[7]) : c == 'n' ? "\n" : c == 't' ? "\t" : c == '%' ? "%" : c == 's' ? string(seconds_of(tm)) :
            c == 'T' || c == 'X' ? time_text("%H:%M:%S", tm) : c == 'F' ? time_text("%Y-%m-%d", tm) : c == 'D' || c == 'x' ? time_text("%m/%d/%y", tm) : c == 'R' ? time_text("%H:%M", tm) :
            c == 'r' ? time_text("%I:%M:%S %p", tm) : c == 'c' ? time_text("%a %b %e %H:%M:%S %Y", tm) : c == 'z' ? zone_text(zone_at(seconds_of(tm))) : c == 'Z' ? "" : string('%', c))
    end
    return String(take!(out))
end
zone_text(m::Int64)::String = string(m < 0 ? '-' : '+', two_digits(abs(m) ÷ 60), two_digits(abs(m) % 60))
function calendar_call(n::Symbol, a::Vector{Any})
    if n === :localtime_r
        write_tm!(as_ptr(a[3]), tm_of(load(as_ptr(a[2]), T_.prims[8]::PData, 0)::Int64))
        return as_ptr(a[3])
    elseif n === :mktime
        local t = seconds_of(read_tm(as_ptr(a[2])))
        write_tm!(as_ptr(a[2]), tm_of(t))
        return t
    end
    local form = IOBuffer(); local p = as_ptr(a[4]); local i = 0
    while true
        local u = load(p, T_.prims[6]::PData, i)::Int32
        u == 0 && break
        print(form, Char(u)); i += 1
    end
    local text = time_text(String(take!(form)), read_tm(as_ptr(a[5])))
    length(text) < count_of(a[3]) || return UInt64(0)
    local k = 0
    for c in text; store!(as_ptr(a[2]), T_.prims[6]::PData, Int32(c), k); k += 1; end
    store!(as_ptr(a[2]), T_.prims[6]::PData, Int32(0), k)
    return UInt64(k)
end
