# Combinatorics, Primes and IntegerMathUtils: the number theory of libgmp, and what is counted without it
module NumberTheoryPrograms
using Combinatorics, Primes
import IntegerMathUtils as Maths
c1(n::Int64) = string(doublefactorial(20 + n), " ", multifactorial(30 + n, 3), " ", primorial(40 + 10n), " ", derangement(10 + n), " ", subfactorial(5 + n))
c2(n::Int64) = string(fibonaccinum(90 + 50n), " ", lucasnum(90 + 50n), " ", jacobisymbol(5 + n, 9907), " ", legendresymbol(n, 13))
c3(n::Int64) = string(collect(combinations([1, 2, 3, 3 + n], 2)), " ", collect(partitions(3 + n)), " ", length(collect(permutations(1:n+1))))
c4(n::Int64) = string(binomial(big(100 + n), 50), " ", catalannum(20 + n), " ", stirlings2(8, n), " ", bellnum(5 + n), " ", multinomial(2, n, 3))
p1(n::Int64) = string(primes(20 + 10n), " ", isprime(100 + n), " ", nextprime(100 * n), " ", prevprime(100 * n), " ", prime(10 + n), " ", totient(36 + n))
p2(n::Int64) = string(factor(360 + 7n), " ", factor(Dict, 1001 * n), " ", divisors(24 * n), " ", radical(72 * n), " ", sum(primesmask(50 * n)))
p3(n::Int64) = (x = big(2)^(60 + n) - 1; string(isprime(x), " ", isprime(big(2)^61 - 1 + 0n), " ", factor(x), " ", nextprime(big(10)^20 * n)))
m1(n::Int64) = string(Maths.iroot(big(10)^30 + n, 3), " ", Maths.iroot(1000n, 3), " ", Maths.ispower(big(3)^40 * (n == 1 ? 1 : 2)), " ", Maths.find_exponent(big(2)^(6n)))
m2(n::Int64) = string(Maths.is_probably_prime(big(10)^30 + 56 + n), " ", Maths.kronecker(big(7n), 15), " ", Maths.kronecker(7n, big(15)), " ", Maths.iroot(big(-27)^n, 3))
m3(n::Int64) = string(Maths.iroot(big(-16) * n, 2))
end
