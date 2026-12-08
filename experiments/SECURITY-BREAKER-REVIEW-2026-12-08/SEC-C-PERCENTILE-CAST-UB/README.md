# SEC-C-PERCENTILE-CAST-UB — C (HdrHistogram_c): C1

Status: **ISSUE FILED** — HdrHistogram/HdrHistogram_c issue #187 (created 2026-12-08 from the security breaker review).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — C1, severity MEDIUM (UB).

## Finding

`(int64_t)(((percentile/100)*total_count)+0.5)` in `hdr_value_at_percentile` (hdr_histogram.c:879) and `hdr_value_at_percentiles` (~890) is UB when the double exceeds INT64_MAX — reachable via a crafted decoded histogram (total_count up to INT64_MAX passes hdr_reset_internal_counters_checked) or `hdr_record_values(h,1,INT64_MAX-1)` + p100.

## Evidence

poc/poc_c_ubsan.c — gcc 15 -O0 -fsanitize=float-cast-overflow: `hdr_histogram.c:879:68: runtime error: 9.22337e+18 is outside the range of representable values of type 'long int'`. (gcc -O1 folds the check away; UB is still UB. Java/Rust saturate by spec.)

## Affected versions

All released C versions incl. 0.12.1 (30e9ce6); verified on local 489c541.

## Planned fix

Clamp in double space before the cast, reusing the #184 rank-helper pattern (no float-cast UB): e.g. compute `double d = (requested/100)*total + 0.5; int64_t r = d >= 9.223372036854776e18 ? INT64_MAX : (int64_t)d;` — note NaN maps to 100.0 today via the `< 100.0` comparison, keep that behaviour (parity decision is separate).

## Files

HdrHistogram_c/src/hdr_histogram.c

## Tests

Regression test: record_values(h,1,INT64_MAX-1) then hdr_value_at_percentile(h,100.0) and hdr_value_at_percentiles under UBSan (-fsanitize=float-cast-overflow) must be clean and return the max bucket.

## Gates and rules

C PR rules: check open PRs/issues first; ctest + ASan/UBSan locally allowed; adversarial review (review-hdrhistogram skill, seven lenses) must be MERGE-READY; user merges. Behaviour change => map other ports + affected versions in the PR body (experiments/C-PORT-PARITY-2026-10-16). Terse comments; atomic twins untouched (this is read-path only).

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
