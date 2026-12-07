# Spike: the cube engine runs in the page (step 1 of proximity ownership)

The page loads AVBD, its kernels and the Lean runtime as threaded wasm (`net/engine/`, built by
interactor-avbd-guest `guest/build-wasm.sh TARGET=page` at 8079317) behind `?sim=wasm`. It only runs and reports; the
feed still draws every cube. One call is one 64 Hz tick of the guest netphysd runs: same ops in, same frame out.

| check | result |
|---|---|
| `node net/engine-gate.mjs` (node 22), 300 ticks | wasm frame hash = native, 10813634279270395223 |
| planted: 299 ticks | caught (hash differs) |
| Chromium, page served with itch's isolation headers | `crossOriginIsolated` true, 8 cores |
| 16-cube scene, 748 ticks | mean 0.23 ms per tick, worst 39 ms (first ticks, warm-up) |
| module size | 75 KB `.mjs` + 1.6 MB `.wasm` |
| other page suites (selftest, loopback, hold-gate) | unchanged, pass |

Not checked here: the page on itch itself (needs the merge, which publishes `ifiregames/hidama:html`).
