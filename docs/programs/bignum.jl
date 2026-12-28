# Numbers of any size, by GMP and MPFR compiled to WebAssembly.
function main(n::Int64)
    println(n, "! = ", factorial(big(n)))
    println("2^", 10n, " has ", ndigits(big(2)^(10n)), " digits")
    setprecision(BigFloat, 32n) do
        println("pi = ", BigFloat(pi))
    end
end
