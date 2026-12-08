# SEC-RUST-PAYLOAD-CAP — Rust (HdrHistogram_rust): R1

Status: **already in flight: HdrHistogram/HdrHistogram_rust PR #164 (rejects over-long payloads before allocating + fixes the i64::MIN zero-run overflow) — no new issue filed** (https://github.com/HdrHistogram/HdrHistogram_rust/pull/164).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — R1, severity LOW.

## Finding

`deser_v2` resizes `payload_buf` to the attacker-controlled u32 payload_len (up to 4 GiB) before validation; compressed path bounds compressed input by payload_len but decompressed size is bounded only by the inner header. Memory-safe (no unsafe, checked_add in the decode loop) but a small input can force a 4 GiB allocation.

## Evidence

deserializer.rs ~line 167 (`payload_buf.resize(payload_len, 0)`) at fork master.

## Affected versions

Rust crate current release + fork master.

## Planned fix

Cap the allocation at MAX_BYTES_LEB128 * counts_len derived from the header geometry (mirror C), error `DeserializeError` when exceeded.

## Files

HdrHistogram_rust/src/serialization/deserializer.rs

## Tests

Test: header declaring huge payload_len with small geometry -> Err, bounded alloc; round-trip tests unchanged; add fuzz seed.

## Gates and rules

Rust PR: use the hdr-reviewer-rust skill adversarial review before opening; user opens/merges.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
