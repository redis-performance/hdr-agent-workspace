# SEC-C-BASE64-EINVAL — C (HdrHistogram_c): C2

Status: **ISSUE FILED** — HdrHistogram/HdrHistogram_c issue #188 (created 2026-12-08 from the security breaker review).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — C2, severity LOW.

## Finding

`hdr_base64_decode_block` ignores `from_base_64`'s EINVAL: invalid chars decode silently to garbage with rc=0, and `EINVAL << shift` is standards-level UB (gcc/clang fold it to an unsigned shift in practice — no trap observed). A corrupt log line reaches the decompressor instead of being rejected at base64.

## Evidence

poc/poc_c_ubsan.c — `hdr_base64_decode("!!!!",4,out,3)` returns rc=0, out=596596.

## Affected versions

All C versions incl. 0.12.1.

## Planned fix

Check each from_base_64 result in hdr_base64_decode_block (or in hdr_base64_decode per char) and return -EINVAL on the first invalid char. Note '=' currently maps to 0 and is accepted mid-stream — decide whether padding is only valid at the end (Go/Java stdlib reject misplaced '=').

## Files

HdrHistogram_c/src/hdr_encoding.c

## Tests

Regression test: invalid char -> -EINVAL, no garbage output; valid round-trip unchanged; '=' mid-block behaviour pinned by test.

## Gates and rules

Same C gates as SEC-C-PERCENTILE-CAST-UB. Behaviour change (stricter decode) => parity map + affected versions in PR body.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
