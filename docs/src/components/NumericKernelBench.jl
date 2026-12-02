# NumericKernelBench.jl - Live pure-Julia numerical kernels compiled to WasmGC.
# Zero host plotting dependencies: integer sieve, iterative Fibonacci, and
# composite Simpson quadrature executed directly inside WasmGC.

function _wt_count_primes(limit::Int64)::Int64
    limit < Int64(2) && return Int64(0)
    total = Int64(0)
    n = Int64(2)
    while n <= limit
        is_p = true
        d = Int64(2)
        while d * d <= n
            if n % d == Int64(0)
                is_p = false
                break
            end
            d = d + Int64(1)
        end
        if is_p
            total = total + Int64(1)
        end
        n = n + Int64(1)
    end
    return total
end

function _wt_fib_iter(n::Int64)::Int64
    n <= Int64(1) && return n
    a = Int64(0)
    b = Int64(1)
    i = Int64(2)
    while i <= n
        c = a + b
        a = b
        b = c
        i = i + Int64(1)
    end
    return b
end

function _wt_simpson_damped(n_intervals::Int64)::Float64
    n = n_intervals < Int64(2) ?
        Int64(2) :
        (n_intervals % Int64(2) == Int64(0) ? n_intervals : n_intervals + Int64(1))
    b = 12.566370614359172
    h = b / Float64(n)
    acc = 0.0
    i = Int64(0)
    while i <= n
        x = h * Float64(i)
        fx = sin(x) * exp(-0.25 * x)
        w = (i == Int64(0) || i == n) ? 1.0 : (i % Int64(2) == Int64(1) ? 4.0 : 2.0)
        acc = acc + w * fx
        i = i + Int64(1)
    end
    val = acc * (h / 3.0)
    return floor(val * 100000.0 + 0.5) / 100000.0
end

@island function NumericKernelBench()
    prime_limit, set_prime_limit = create_signal(Int64(500))
    fib_n, set_fib_n = create_signal(Int64(32))
    quad_n, set_quad_n = create_signal(Int64(40))

    prime_count = create_memo(() -> _wt_count_primes(prime_limit()))
    fib_val = create_memo(() -> _wt_fib_iter(fib_n()))
    quad_val = create_memo(() -> _wt_simpson_damped(quad_n()))

    btn_cls = "wt-btn wt-btn-sm w-8 px-0 font-mono select-none"

    return Div(
        :class =>
            "grid grid-cols-1 md:grid-cols-3 bg-[var(--hairline)] gap-px rounded-lg overflow-hidden border border-[var(--hairline)]",
        # Kernel 01: Prime Counting
        Div(
            :class => "bg-[var(--surface)] p-5 flex flex-col justify-between gap-4",
            Div(
                :class => "space-y-1",
                Span(:class => "wt-step-num", "01 · i64 Loop"),
                P(
                    :class => "font-semibold text-sm text-[var(--text)] m-0",
                    "Prime Count pi(N)",
                ),
                P(
                    :class => "text-xs wt-muted m-0",
                    "Trial division compiled to WasmGC i64",
                ),
            ),
            Div(
                :class => "space-y-1",
                P(:class => "text-xs font-mono wt-muted m-0", "pi(", prime_limit, ") ="),
                P(
                    :class =>
                        "text-2xl font-mono font-semibold tabular-nums text-[var(--accent)] m-0",
                    prime_count,
                ),
            ),
            Div(
                :class =>
                    "flex items-center justify-between gap-2 pt-2 border-t border-[var(--hairline)]",
                Span(:class => "text-xs font-mono wt-muted", "N = ", prime_limit),
                Div(
                    :class => "flex items-center gap-1.5",
                    Button(
                        :on_click =>
                            () -> set_prime_limit(max(
                                Int64(100),
                                prime_limit() - Int64(100),
                            )),
                        :class => btn_cls,
                        "-",
                    ),
                    Button(
                        :on_click =>
                            () -> set_prime_limit(min(
                                Int64(5000),
                                prime_limit() + Int64(100),
                            )),
                        :class => btn_cls,
                        "+",
                    ),
                ),
            ),
        ),
        # Kernel 02: Iterative Fibonacci
        Div(
            :class => "bg-[var(--surface)] p-5 flex flex-col justify-between gap-4",
            Div(
                :class => "space-y-1",
                Span(:class => "wt-step-num", "02 · Exact Int64"),
                P(
                    :class => "font-semibold text-sm text-[var(--text)] m-0",
                    "Fibonacci F(n)",
                ),
                P(:class => "text-xs wt-muted m-0", "Zero-allocation iterative Int64 loop"),
            ),
            Div(
                :class => "space-y-1",
                P(:class => "text-xs font-mono wt-muted m-0", "F(", fib_n, ") ="),
                P(
                    :class =>
                        "text-2xl font-mono font-semibold tabular-nums text-[var(--accent)] m-0",
                    fib_val,
                ),
            ),
            Div(
                :class =>
                    "flex items-center justify-between gap-2 pt-2 border-t border-[var(--hairline)]",
                Span(:class => "text-xs font-mono wt-muted", "n = ", fib_n),
                Div(
                    :class => "flex items-center gap-1.5",
                    Button(
                        :on_click => () -> set_fib_n(max(Int64(1), fib_n() - Int64(1))),
                        :class => btn_cls,
                        "-",
                    ),
                    Button(
                        :on_click => () -> set_fib_n(min(Int64(60), fib_n() + Int64(1))),
                        :class => btn_cls,
                        "+",
                    ),
                ),
            ),
        ),
        # Kernel 03: Simpson Quadrature
        Div(
            :class => "bg-[var(--surface)] p-5 flex flex-col justify-between gap-4",
            Div(
                :class => "space-y-1",
                Span(:class => "wt-step-num", "03 · Float64 Math"),
                P(
                    :class => "font-semibold text-sm text-[var(--text)] m-0",
                    "Simpson Integral",
                ),
                P(:class => "text-xs wt-muted m-0", "sin(x) * exp(-x/4) on [0, 4pi]"),
            ),
            Div(
                :class => "space-y-1",
                P(:class => "text-xs font-mono wt-muted m-0", "intervals = ", quad_n),
                P(
                    :class =>
                        "text-2xl font-mono font-semibold tabular-nums text-[var(--accent)] m-0",
                    quad_val,
                ),
            ),
            Div(
                :class =>
                    "flex items-center justify-between gap-2 pt-2 border-t border-[var(--hairline)]",
                Span(:class => "text-xs font-mono wt-muted", "M = ", quad_n),
                Div(
                    :class => "flex items-center gap-1.5",
                    Button(
                        :on_click => () -> set_quad_n(max(Int64(4), quad_n() - Int64(4))),
                        :class => btn_cls,
                        "-",
                    ),
                    Button(
                        :on_click => () -> set_quad_n(min(Int64(200), quad_n() + Int64(4))),
                        :class => btn_cls,
                        "+",
                    ),
                ),
            ),
        ),
    )
end
