# Tasks and channels: two producers and one consumer.
function main(n::Int64)
    results = Channel{String}(2)
    @sync begin
        for name in ("a", "b")
            @async for i in 1:n
                sleep(0.01)
                put!(results, "$name$i")
            end
        end
        @async begin
            got = sort!([take!(results) for _ in 1:2n])
            println("received ", join(got, " "))
        end
    end
    println("done")
end
