# Work items from the 2026-12-08 security breaker review

One experiment directory per identified work item, all **NOT STARTED**. Finding
details, PoC evidence and the four-port parity table live in
[README.md](README.md) / [JAVA.md](JAVA.md) / `poc/`.

| Experiment | Port | Findings | Severity | Summary |
|---|---|---|---|---|
| [SEC-GO-MININT64-ZERORUN](SEC-GO-MININT64-ZERORUN/README.md) | Go | G1+G2 ([issue #120](https://github.com/HdrHistogram/hdrhistogram-go/issues/120)) | HIGH/MEDIUM | Reject `count == MinInt64` before `-count` in both fill loops; dense panic + packed silent mis-decode on 9×`ff` payload; regression tests + fuzz seeds |
| [SEC-GO-ZIPBOMB-BOUND](SEC-GO-ZIPBOMB-BOUND/README.md) | Go | G3 ([issue #121](https://github.com/HdrHistogram/hdrhistogram-go/issues/121)) | HIGH | Bound `io.ReadAll` on inflate with a `LimitReader` cap derived from header geometry (C parity); fix `int32(len)` wrap |
| [SEC-C-PERCENTILE-CAST-UB](SEC-C-PERCENTILE-CAST-UB/README.md) | C | C1 ([issue #187](https://github.com/HdrHistogram/HdrHistogram_c/issues/187)) | MEDIUM | Clamp percentile rank in double space before the `(int64_t)` cast in `hdr_value_at_percentile(s)`; UBSan regression test |
| [SEC-C-BASE64-EINVAL](SEC-C-BASE64-EINVAL/README.md) | C | C2 ([issue #188](https://github.com/HdrHistogram/HdrHistogram_c/issues/188)) | LOW | Check `from_base_64` EINVAL in `hdr_base64_decode_block`; invalid chars must return `-EINVAL`, not garbage rc=0 |
| [SEC-C-SHORT-INFLATE](SEC-C-SHORT-INFLATE/README.md) | C | C3 ([issue #189](https://github.com/HdrHistogram/HdrHistogram_c/issues/189)) | LOW | `strm.avail_out != 0` check after the first inflate in dense v0/v1/v2 decoders (packed already has it) |
| [SEC-C-ALLOC-CEILING](SEC-C-ALLOC-CEILING/README.md) | C | C4 ([issue #190](https://github.com/HdrHistogram/HdrHistogram_c/issues/190)) | INFO | Optional configurable decode allocation ceiling (~140 MB transient from a ~30-byte header today); park unless a consumer reports it |
| [SEC-RUST-PAYLOAD-CAP](SEC-RUST-PAYLOAD-CAP/README.md) | Rust | R1 — covered by [PR #164](https://github.com/HdrHistogram/HdrHistogram_rust/pull/164), no new issue | LOW | Cap `payload_buf.resize(payload_len)` at `MAX_BYTES_LEB128 * counts_len` from the header geometry |
| [SEC-JAVA-DECODE-BOUNDS](SEC-JAVA-DECODE-BOUNDS/README.md) | Java | J1+J2 ([issue #232](https://github.com/HdrHistogram/HdrHistogram/issues/232)) | HIGH/MEDIUM | Bound `dstIndex + zerosCount <= countsArrayLength` and reject `Long.MIN_VALUE` zero-run in `fillCountsArrayFromSourceBuffer`; `IllegalArgumentException`, never AIOOBE, never a stored negative count |
| [SEC-JAVA-TOTAL-OVERFLOW](SEC-JAVA-TOTAL-OVERFLOW/README.md) | Java | J3 ([issue #233](https://github.com/HdrHistogram/HdrHistogram/issues/233)) | MEDIUM | Overflow-check the total_count sum in `establishInternalTackingValues` (C rejects with EOVERFLOW; decide saturate vs reject in SEC-PARITY-DECISIONS) |
| [SEC-JAVA-NORMOFFSET](SEC-JAVA-NORMOFFSET/README.md) | Java | J4 ([issue #234](https://github.com/HdrHistogram/HdrHistogram/issues/234)) | MEDIUM | Validate/reduce the wire `normalizingIndexOffset` mod `countsArrayLength` on decode (C parity) or reject non-zero (Rust parity) |
| [SEC-JAVA-COMPRESSED-LEN-CAP](SEC-JAVA-COMPRESSED-LEN-CAP/README.md) | Java | J5 — covered by [PR #227](https://github.com/HdrHistogram/HdrHistogram/pull/227) (CVE-2026-14683), no new issue | LOW | Check `lengthOfCompressedContents <= buffer.remaining()` before `new byte[...]` on direct buffers |
| [SEC-PARITY-DECISIONS](SEC-PARITY-DECISIONS/README.md) | all | parity table | decisions | Decision record for the cross-port divergences (NaN percentile, empty max, sig=0, negative counts, wire offset, Java error style); each alignment is its own PR after a decision |

Suggested order: SEC-GO-MININT64-ZERORUN and SEC-GO-ZIPBOMB-BOUND first (highest
severity, same repo, likely one PR), then SEC-JAVA-DECODE-BOUNDS, then the C
trio (small, independent), then Rust/Java LOWs, with SEC-PARITY-DECISIONS
settled before any behaviour-changing PR lands.
