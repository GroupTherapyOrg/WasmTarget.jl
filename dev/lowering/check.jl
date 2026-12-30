using WasmTarget
include(joinpath(pwd(), "test/run_child.jl"))
w = read(ARGS[1]); nat = [814716801, 587529772, 929130509, 76564960]
for n in 1:4; r = only(WTChild.run_cases([WTChild.RunCase("low", w, (n,), nat[n])])); println(n, " native ", nat[n], " ", r.ok ? "same" : first(string(r), 900)); end
