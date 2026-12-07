# Spike: closest player by Morton proximity (step 2 of proximity ownership)

Rule (`net/proximity.mjs`): an island goes to the present player whose hand point shares the longest Morton prefix
with the island centre (the depth of the smallest octree cell holding both, from the leading zeros of the xor of
the offset Int64 µm per axis). The player must be at least level 44 (cells of 2^20 µm, 1.05 m). Ties go to the smaller
key difference, then the lower id. An owner keeps the island until a challenger is 2 levels deeper. A holder pins
the island. With nobody in range, the server owns it. Integers only.

Gate `net/proximity-gate.mjs`: 9 tests pass. Planted HYSTERESIS_LEVELS = 0 fails "the current owner keeps it
against a slightly nearer player" (incumbent at level 45, challenger at level 46).

Shared level against the distance from the centre along x (centre 0.1 m): 0.8 m → 44, 0.4/0.2 m → 45,
0.1/0.05 m → 46, 2 cm → 49, 1 mm → 52, 0.1 mm → 55.

`node spike/morton-proximity/walk.mjs` (node 22, desk):

| players | hysteresis | owner changes in 8 s | ms per pass |
|---|---|---|---|
| 2 | 0 levels | 3 | 0.109 |
| 2 | 2 levels | 3 | 0.085 |
| 1000 | 0 levels | 3 | 0.935 |
| 1000 | 2 levels | 3 | 0.990 |

| standing, either side | hysteresis 0 | hysteresis 2 |
|---|---|---|
| hand jitter 5 mm | 1 | 1 |
| hand jitter 20 mm | 1 | 1 |

Findings:
- No flapping is seen even without hysteresis. Levels are coarse (one per halving), so 5–20 mm of hand jitter
  never changed the winner. Hysteresis stays, because it costs nothing and the gate pins it.
- The linear JS scan costs 0.8 ms per pass for 1000 players. BigInt is the cost, and the page only mirrors the
  rule. netphysd reads candidates as one FDB range on the island's level-44 prefix, so it never scans every player.
- Known, accepted: two points either side of a level-44 cell boundary share a short prefix, so a player 10 cm
  away across a boundary can lose to one 60 cm away inside the cell.

Not in this spike: the C++ port into `NetphysCore.h` and the global `[space][relation][cube]` rekey (the step 2
PR, after this).
