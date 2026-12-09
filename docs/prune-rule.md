# Prune rule (H123) and D3 (AGENTS ablation)

Source: final plan v9, sections 1 and 6. This file is the contract for later pruning;
it is not a place to add new rules.

## H123 - per-line survival

Every retained prose line in the agent surface must cite the stall or gate it prevents.
No citation, no line. Required data contracts (spec, quality, schemas, versions) are
exempt; prose is not.

Doc-set comparison, candidate vs the minimal full-pass set. Minimal means the
required data contracts plus AGENTS.md if it is retained; if D3 wins, the minimal
set is D (data-only).

- non-inferior: the candidate passes every gate the minimal set passes;
- TTF at least 20% better, or equal within the A/A band;
- stalls not higher;
- probe no worse;
- tie -> ship the leaner set;
- hash the doc-set before replicate 1; never compare unhashed variants.

## D3 - data-only must earn or delete AGENTS

D3 runs before AGENTS.md (450 B) may be retained. Arms: A candidate, A' identical
copy of A, B minimal, C current docs, D data-only (spec + quality + schemas +
versions + any earned contract; no AGENTS). Identity: hash(A) = hash(A'),
hash(A) != hash(B), and arm_identity hashes docs + prompt + harness + model. If any
non-data prose is retained (including AGENTS), `trials/contested.flag` is required;
without the flag only D may ship.

Runs: no contract = 15 normal (A3 + A'3 + B3 + C3 + D3), 18 with a fresh A', 12 if
C is unavailable and there is no 3x3. With a contract, add 3 D-without-contract
runs: 18 normal, 21 fresh, 15 without C. No per-project 9-run.

D passes only if all hold: 3/3; TTF within the A/A band; stalls not higher; probe
no worse; blind critic mean >= 3.0/4 with no dimension < 2; equal or lower bytes.
If D wins: move safety/entry lines into `make doctor` / `make help` output, ship
`policy.json` <= 100 B validated by `check_spec`, prove the negative-control rejects
out-of-scope/cloud without AGENTS, then delete AGENTS. If D fails, AGENTS earns its
450 B. If D wins, rerun release acceptance 3/3 + 1/1 on D.

## Honest metric (conditional on D3)

- AGENTS survives: 450 B always-loaded (93% cut / 13.5x); 3,450 B per task
  (43% / 1.76x); 4,050 B with contract (33% / 1.5x); 4,550 B with overflow
  (25% / 1.33x).
- D3 deletes AGENTS: 100 B policy always-loaded (98% cut / 60.7x); 3,100 B per
  task (51% / 1.96x); 3,700 B with contract; 4,200 B with overflow.

No 10x full-lifecycle claim.
