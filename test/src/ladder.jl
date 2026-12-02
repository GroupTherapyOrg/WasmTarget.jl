# The ladder's memory (test/ladder.jl, dev/MARCH.md 1.Q): its planted faults each caught (ladder_negatives_missed, D38),
# a planted wrong answer and a planted re-stub in a sampled passing case among them (the landing's sample, A84E2, its
# edited cases read by test/corpus_loader.jl's reader of registrations), and the record in the tree reads
# (test/ladder.tsv: its head, its run, each case once, sorted, an outcome of the ladder's).
using Test
isdefined(Main, :CorpusLoader) || Base.include(Main, joinpath(@__DIR__, "..", "corpus_loader.jl"))
isdefined(Main, :WTLadder) || Base.include(Main, joinpath(@__DIR__, "..", "ladder.jl"))

@testset "ladder" begin
    @test Main.WTLadder.ladder_negatives_missed() == String[]
    local path = joinpath(@__DIR__, "..", "ladder.tsv")
    @test isfile(path)
    if isfile(path)
        local rec = Main.WTLadder.parse_record(read(path, String))
        @test !isempty(rec.rows)
        @test occursin(r"^[0-9a-f]{40}$", rec.head)
        # the record is the run's own text: rendering it again from its rows gives it byte for byte (never edited by hand)
        @test Main.WTLadder.render(rec.rows, rec.head, rec.run) == read(path, String)
    end
end
