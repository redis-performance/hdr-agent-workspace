# POP-001 vote

## Ballot 1

Rank 1: proposal-2  
The GCC baseline emits two conditional branches for the value range check, so the unsigned comparison has a concrete opportunity to remove one. Boundary tests should verify equivalent behavior in both recording APIs.

Rank 2: proposal-3  
The GCC baseline already inlines the normalized counter increment in `hdr_record_values`, so the proposed call and return savings are absent.

Blocking objection: none

## Ballot 2

Rank 1: proposal-1  
The GCC benchmark binary emits two value-validation branches. The unsigned comparison can reduce them to one while preserving the accepted range for valid histograms.

Rank 2: proposal-3  
The GCC benchmark binary already inlines the normalized counter increment in `hdr_record_values.part.0`, so the proposed hint has no call to remove on the measured path.

Blocking objection: none

## Ballot 3

Rank 1: proposal-2

It explicitly calls for verifying the nonnegative maximum across supported construction and decode paths. That invariant is what makes the unsigned guard equivalent in both recording variants.

Rank 2: proposal-1

It proposes the same change and gives explicit benchmark thresholds and a PARK condition. Its boundary tests cover input values, but its correctness argument assumes the configured maximum is nonnegative.

Blocking objection: none

## Tally

| Proposal | Ranks by member | Rank sum |
|---|---|---:|
| 1 | Member 2: 1, member 3: 2 | 3 |
| 2 | Member 1: 1, member 3: 1 | 2 |
| 3 | Member 1: 2, member 2: 2 | 4 |

No member raised a blocking objection. Proposal 2 has the unique lowest rank sum and is agreed under AGENTS.md step 5. No revision was needed.
