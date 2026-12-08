# Java port (`HdrHistogram/HdrHistogram`, master `de84b0a`, 2.2.3-SNAPSHOT) — breaker review + cross-port parity, 2026-12-08

Method: shallow-cloned upstream, compiled all of `src/main/java` with OpenJDK 25
(one file, `HistogramLogProcessor`, needs the generated `Version` class and was
excluded), and ran crafted V2 compressed payloads against
`Histogram.decodeFromCompressedByteBuffer` / `PackedHistogram.decodeFromCompressedByteBuffer`
(`poc/PocJava.java`). Java is memory-safe, so the breaker targets are runtime
exceptions on untrusted input (DoS), silent acceptance of corrupt state, and
unbounded allocation.

## Java findings (all reproduced)

### J1 — decode throws `ArrayIndexOutOfBoundsException` on zero-runs past countsArrayLength — HIGH (DoS)

`AbstractHistogram.fillCountsArrayFromSourceBuffer` (~line 2200) does
`setCountAtIndex(dstIndex++, count)` with **no `dstIndex` bounds check**; only
the zero-run magnitude is capped at `Integer.MAX_VALUE`, not at the array
length. A zero-run larger than the histogram's counts array throws:

```
--- J1 dense: zero-run 1,000,000 then +1
  THREW: ArrayIndexOutOfBoundsException: Index 1000000 out of bounds for length 112
--- J1b packed: zero-run 1,000,000 then +1
  THREW: ArrayIndexOutOfBoundsException: Attempting access at index 1000000, beyond virtualLength 112
```

C returns `HDR_TRAILING_ZEROS_INVALID`, Go returns an error (G1 aside), Rust
errors via checked arithmetic — Java throws an unchecked exception that a
server decoding untrusted logs will not expect. Fix: bound `dstIndex +
zerosCount` against `countsArrayLength` and throw `IllegalArgumentException`
(a checked-style error) instead.

### J2 — MinInt64 zero-run silently stores a negative count — MEDIUM

`long zc = -count;` overflows for `count == Long.MIN_VALUE` (9×`ff` zigzag),
`zc > Integer.MAX_VALUE` is false, `zerosCount = (int) zc` truncates to 0, so
the value falls into the regular-count branch and `Long.MIN_VALUE` is stored:

```
--- J2 dense: 9xFF (MinInt64) then +1
  OK: total=1 max=1
  re-encode threw: java.lang.RuntimeException: Cannot encode histogram containing
    negative counts (-9223372036854775808) at index 1 ...
```

The decode reports success on a corrupt histogram (C rejects with
`HDR_TRAILING_ZEROS_INVALID`; Go dense panics, Go packed mis-decodes — G1/G2).
Fix: reject `count == Long.MIN_VALUE` before negating.

### J3 — decoded total_count wraps silently — MEDIUM (parity: C rejects)

`establishInternalTackingValues` sums counts in a `long` with no overflow
check:

```
--- J3 dense: count=Long.MAX_VALUE x2 (total wraps)
  OK: total=-2 max=2
```

C's `hdr_reset_internal_counters_checked` rejects this with `EOVERFLOW` (#159);
Go also wraps silently. A negative total makes every percentile query return the
first bucket. Fix: saturate or reject on overflow (Rust uses checked adds here).

### J4 — wire `normalizingIndexOffset` is stored unvalidated — MEDIUM

`decodeFromByteBuffer` calls `setNormalizingIndexOffset(attackerInt)` directly
(C reduces it mod counts_len on decode; Rust rejects non-zero; Go ignores it).
With offset 4096 and counts length 112 the decode throws deep inside
`normalizeIndex`:

```
--- J4 dense: normOffset=4096, count +1 at index 0
  THREW: ArrayIndexOutOfBoundsException: Index -3984 out of bounds for length 112
```

(offsets in `(0, countsLen]` would instead silently land counts at the wrong
index.) Fix: reduce mod `countsArrayLength` like C, or reject non-zero like
Rust.

### J5 — LOW: up to 2 GiB allocation from an 8-byte header on direct buffers

`decodeFromCompressedByteBuffer` does `new byte[lengthOfCompressedContents]`
for non-array-backed buffers with the attacker-controlled u32 length before any
validation (array-backed buffers are bounds-checked by `Inflater.setInput`).
The *decompressed* payload is properly bounded
(`min(wordSize*countsArrayLength, payloadLen)` ≈ ≤ ~50 MB), so the classic zip
bomb is capped — unlike Go (G3) — but the compressed-length copy is not.

### Java positives (protected)

- Decompression output bounded by `expectedCapacity =
  min(getNeededV0PayloadByteBufferCapacity(countsArrayLength), payloadLen)` —
  no unbounded `readAll`.
- Constructor validates geometry (lowest ≥ 1 and ≤ MAX/2, highest ≥ 2*lowest,
  sig 0..5) and throws `IllegalArgumentException`; `payloadLengthInBytes` is
  checked against `buffer.remaining()` on the uncompressed path.
- V2 cookie word-size pinned to 9; unknown cookies rejected; V0 totalCount field
  discarded; `int_double_ratio` can be set from the wire but only scales query
  results (worth a reject for parity with Rust).
- `ZigZagEncoding.getLong` reads via `ByteBuffer.get()` → `BufferUnderflowException`
  (an exception, not an over-read) on truncated varints.
- Log reader uses `java.util.Base64` (strict decoder) and regex-parsed fields.

## Cross-port API/error parity (C 0.12.1 · Go v1.4.0 · Rust fork · Java 2.2.x)

| Behaviour | C | Go | Rust | Java |
|---|---|---|---|---|
| Decode entry point | `hdr_decode_compressed` / `hdr_packed_decode_compressed` | `Decode` / `DecodePacked` | `V2Deserializer::deserialize` | `Histogram`/`PackedHistogram.decodeFromCompressedByteBuffer` |
| Error signalling | int errno-style codes | `error` values | `Result<_, DeserializeError>` | unchecked exceptions (`IllegalArgumentException`, `RuntimeException(DataFormatException)`, `AIOOBE`, `BufferUnderflowException`) |
| Malformed blob | error code | error (except G1 panic) | `Err` | exception (J1, J4 throw on crafted input) |
| Zero-run > counts_len | `HDR_TRAILING_ZEROS_INVALID` | error | `Err` | `AIOOBE` (J1) |
| MinInt64 zero-run | rejected | panic / silent mis-decode (G1/G2) | `Err` (checked) | negative count stored silently (J2) |
| total_count overflow on decode | `EOVERFLOW` reject (#159) | wraps silently | saturates/checks | wraps silently → negative total (J3) |
| wire normalizing offset | reduced mod counts_len | ignored | rejected if non-zero | stored raw → AIOOBE/mis-index (J4) |
| decompression bomb | bounded (9×counts_len) | **unbounded `io.ReadAll` (G3)** | ≤ u32 payload_len (4 GiB, R1) | bounded (~50 MB); 2 GiB compressed-copy alloc (J5) |
| NaN percentile | p100 (`NaN<100` is false) | first bucket | first bucket (`NaN as u64`=0) | first bucket (`ceil(NaN)`→0→1) |
| float→int cast of huge total | **UB (C1)** | implementation-defined | saturating (defined) | saturating (defined) |
| empty `min` | 0 (0.12.1, #178) | — | 0 | 0 |
| empty `max` | 0 | positive value (documented #91/#105) | `u64::MAX` | 0 |
| record negative value | returns false | returns error | `Err` | throws `AIOOBE` |
| record negative count | supported via `*_values` (open #158 decision) + `*_capped` (#166) | returns error (recent change) | — | accepted silently (total can go negative) |
| significant digits range | 1..5, else `EINVAL` | clamps to 1..5 | — | **0..5 allowed (0 differs)** |

Parity deltas worth a deliberate decision (not necessarily bugs): NaN
percentile (C=p100 vs others=first bucket — already on the open-decisions
list), empty max (C/Java=0, Rust=u64::MAX, Go=positive), sig=0 (Java-only),
negative-count recording (C supports, Go errors, Java silently accepts),
wire normalizing offset (four different behaviours), error signalling style
(Java throws unchecked exceptions where C/Go/Rust return errors — the main
API-parity gap for callers).

## Suggested Java fixes (user's call — nothing filed)

1. Bound `dstIndex + zerosCount ≤ countsArrayLength` in
   `fillCountsArrayFromSourceBuffer` (J1) and reject `count == Long.MIN_VALUE`
   (J2) — throw `IllegalArgumentException` to match the existing error style.
2. Saturate or reject total_count overflow in `establishInternalTackingValues`
   (J3).
3. Validate/reduce the wire `normalizingIndexOffset` mod `countsArrayLength`
   (J4).
4. Cap `lengthOfCompressedContents` against `buffer.remaining()` before the
   copy (J5).
5. Regression tests: the four crafted payloads in `poc/PocJava.java`; the repo
   already has a fuzzing setup worth seeding with 9×`ff`.
