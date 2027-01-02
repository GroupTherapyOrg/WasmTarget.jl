double weighted_sum(const double *xs, const double *ws, long long n) {
  double total = 0;
  for (long long i = 0; i < n; i++) total += xs[i] * ws[i];
  return total;
}
