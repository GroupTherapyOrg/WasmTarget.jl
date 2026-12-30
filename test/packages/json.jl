# JSON: text read into Julia values and written from them
module JSONPrograms
using JSON
struct Point
    x::Float64
    label::String
end
d1(n::Int64) = (o = JSON.parse("{\"a\": $n, \"b\": [1, 2.5, \"x\", null, true]}"); string(o["a"], " ", length(o["b"]), " ", o["b"][2], " ", o["b"][3], " ", o["b"][4] === nothing))
d2(n::Int64) = JSON.json(Dict("k" => [1, 2, n]))
d3(n::Int64) = JSON.json([1.5, "a\"b", nothing, true, n])
d4(n::Int64) = JSON.json(Point(n, "p"))
d5(n::Int64) = (p = JSON.parse("{\"x\": $n, \"label\": \"q\"}", Point); string(p.x, p.label))
d6(n::Int64) = try JSON.parse("{\"a\": ") ; "read" catch e; string(typeof(e)) end
d7(n::Int64) = JSON.json((a = n, b = "é", c = [(d = 1,)]))
end
