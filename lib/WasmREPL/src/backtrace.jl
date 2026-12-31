# Where the program is, and was when it threw (julia/src/stackwalk.c), in the form Julia keeps for the frames of its own interpreter
# (`InterpreterIP`): a statement's number and the method instance, code or top-level code it is of. Julia's `StackTraces` does the rest.

"The instance a frame runs, of the types its arguments have."
function instance_of_frame(m::PMethod, fr::Frame)::PObj
    fr.counted isa PSpec && return method_instance(m, (fr.counted::PSpec).types, PSvec(copy((fr.counted::PSpec).sparams)))
    local ts = Any[]
    for i in 1:min(m.nargs, length(fr.slots))
        local x = fr.slots[i]
        x isa Undef && return method_instance(m, m.sig, PSvec(Any[]))
        if i == m.nargs && m.isva && x isa PTuple
            for y in x.v; push!(ts, call_type(y)); end
        else
            push!(ts, call_type(x))
        end
    end
    local tt = tuple_type(ts)
    subtype(tt, m.sig) || return method_instance(m, m.sig, PSvec(Any[]))     # (an argument's place holds something else by now)
    local types = compilable_sig(tt, fr.sparams, m, false)
    return method_instance(m, types === nothing ? tt : types, PSvec(copy(fr.sparams)))
end
"The places as Julia keeps them: addresses, of which -1 begins an entry with a value in the second list."
function entries(places::Vector{Place}, skip::Int)::Vector{Any}
    local ips, values = Any[], Any[]
    for k in length(places)-skip:-1:1
        local p = places[k]; local fr = p.frame; local m, code = fr.method, fr.code
        local at = code.lines === nothing ? 0 : p.at - 1                     # (where no line is kept, the method's own is asked for)
        local n = 1
        if !(m isa PMethod)
            push!(values, info_of_lines(code.lines), fr.home); n = 2
        else                                                                # (optimized code has lines of its own, and of what is inlined in it)
            local ci = blank(cached_type())
            ci.f[CI_DEF] = instance_of_frame(m, fr); ci.f[CI_INFERRED] = info_of_lines(code.lines === nothing ? no_lines(m) : code.lines)
            push!(values, ci)
        end
        push!(ips, PPtr(T_.PtrNothing, nothing, -1), PPtr(T_.PtrNothing, nothing, n | 1 << 6 | at << 10))
        for _ in 1:n; push!(ips, PPtr(T_.PtrNothing, nothing, 0)); end       # (in C, the values' own places)
    end
    return Any[new_vector(T_.ArrayPtr, ips), new_vector(T_.ArrayAny, values)]
end
info_of_lines(@nospecialize(lines))::PObj = (local x = blank(T_.CodeInfo); x.f[2] = lines; x)

# ---- the line of a statement (ircode.c jl_cdi_*) ----------------------------------------------------------------------------------

"Follow a table of lines to the one that tells of source text, and the statement's number with it (`cdi_deref`)."
function line_table(info::PObj, pc::Int)::Tuple{PObj,Int}
    while (local t = info.f[2]; t isa PObj)
        pc = (code_place(info, pc).v[1]::Int32) % Int
        info = t
    end
    return info, pc
end
little(s::String, at::Int, w::Int)::Int = (local u = 0; for k in 0:w-1; u |= Int(codeunit(s, at + k)) << 8k; end; u)
"The bytes of its source a statement stands for, the first and the last; -1 where there are none."
function byte_span(info::PObj, pc::Int)::PTuple
    local di, at = line_table(info, pc)
    at = (code_place(di, at).v[1]::Int32) % Int
    local s = di.f[2]
    s isa String && 1 <= at <= little(s, 9, 4) || return PTuple(Any[Int32(-1), Int32(-1)])
    local w, span = Int(codeunit(s, 13)), Int(codeunit(s, 14))
    local k = 15 + (at - 1) * (w + span)
    local first = little(s, k, w) + little(s, 1, 4)
    return PTuple(Any[Int32(first), Int32(first + little(s, k + w, span) - 1)])
end
"The line and column of a byte, by the starts of the lines."
function byte_place(info::PObj, b::Int)::PTuple
    local s = line_table(info, 0)[1].f[2]
    s isa String || return PTuple(Any[Int32(-1), Int32(-1)])
    local base, line, w = little(s, 1, 4), little(s, 5, 4), Int(codeunit(s, 13))
    local lines = 15 + little(s, 9, 4) * (w + Int(codeunit(s, 14)))
    local count = (ncodeunits(s) + 1 - lines) ÷ w
    count == 0 && return PTuple(Any[Int32(line - 1), Int32(-1)])
    local low, high = 0, count
    while low < high
        local mid = (low + high) >> 1
        little(s, lines + mid * w, w) + base <= b ? (low = mid + 1) : (high = mid)
    end
    low == 0 && return PTuple(Any[Int32(-1), Int32(-1)])
    return PTuple(Any[Int32(line - 1 + low), Int32(b - (little(s, lines + (low - 1) * w, w) + base) + 1)])
end
function first_place(info::PObj, pc::Int)::PTuple
    local di, at = line_table(info, pc)
    di.f[2] isa String && return byte_place(di, (byte_span(info, pc).v[1]::Int32) % Int)
    di.f[1] isa PMethod && isempty(di.f[4]::String) && return PTuple(Any[Int32((di.f[1]::PMethod).line), Int32(-1)])         # (a method of the image)
    return PTuple(Any[code_place(di, at).v[1], Int32(-1)])
end
"The first line of a body, which only a table of lines may tell beside its statements'."
function first_line(info::PObj)::Int32
    local di, at = line_table(info, 0)
    if !(di.f[2] isa String)
        local l = code_place(di, at).v[1]::Int32
        l > 0 && return l
    end
    return first_place(di, 1).v[1]::Int32
end
