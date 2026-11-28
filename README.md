# Terminal evidence

[Source c09d8bd](https://github.com/D3MZ/julia-forever-5/tree/c09d8bd986e3345f63b011bad67fe67f36b7b178) · [PR #2](https://github.com/D3MZ/julia-forever-5/pull/2) · [CI run](https://github.com/D3MZ/julia-forever-5/actions/runs/46176425218)

Recorded from clean `c09d8bd986e3345f63b011bad67fe67f36b7b178` with Julia 1.13.4 and Tachikoma 2.8.1. [Recording provenance](recording.toml) reports `dirty=false`, **19/19 scenario checks** and **250 native frames**.

The [functional test log](functional-tests.txt) records **793/793 Julia assertions across 75 testsets** at `c659c0f`. Its `src`, `test` and `Project.toml` are identical to this source, verified by [test provenance](functional-tests.json). [Final-commit functional CI](functional-ci.log) also passed all 793 assertions, native recording and browser evidence. It ran synthetic merge `fcf6ed35bcc69e097ab2e752927d94e640939acd`; its only difference from the PR head is the README benchmark table.

![Native recording of live component changes](terminal-wide.gif)

## Executed scenario

The running harness installs a CPU monitor, samples operating-system counters, replaces the monitor with an agent-defined panel, replaces its renderer/theme and input handler/bindings, removes the panel with cleanup, and replaces the provider. A subsequent prompt receives the replacement provider's response. Typing, command selection, immediate echo, streaming, sessions, scrolling, resize, reduced motion and current binding hints are also recorded.

The provider is a **deterministic fixture** using the normal **Host → Julia tool → CodeMode → Components** route. This proves execution and lifecycle behavior, not a live model's planning quality.

## Review artifacts

| Preview | State |
|---|---|
| [CPU panel](preview-cpu.png) | Live monitor beside the transcript, 120 × 36 cells |
| [Narrow menu](preview-narrow.png) | Stacked monitor and selected command, 64 × 26 cells |
| [Presentation replacement](preview-presentation.png) | Installed renderer, theme and replacement panel |
| [Provider continuation](preview-provider.png) | Conversation after panel removal and provider replacement |

All four previews preserve every decoded pixel of their native exports. [Hashes and comparison](previews.json) · [Visual review](visual-review.md) · [Wide native recording](terminal-wide.tach) · [Narrow native recording](terminal-narrow.tach).

The native GIF uses all 246 wide snapshots and unmodified timestamps; native export coalesces them to 235 encoded frames, 1200 × 720 pixels, 26.66 seconds. GIF timing uses 10 ms units with a **20 ms minimum**; the initial timestamp offset is omitted and colors undergo 256-color quantization. No FPS override or timestamp rewrite was applied. Demonstration states include deliberate 150 ms holds. PNGs and `.tach` files retain the stronger fidelity evidence. [GIF review](gif-review.md) · [Export provenance](gif-export.toml) · [Frame inspection](gif-inspection.json) · [Export procedure](export_native_gif.jl).

## Performance: source run failed all four gates

[Raw current-source report](performance/source-benchmark.json) · [measurement scope and remaining costs](performance/review.md) · [raw terminal captures](performance/source-captures.zip) · [production and interaction traces](performance/diagnostic-traces.zip). Five fresh production-launcher processes per harness, no system image, default motion enabled, installed/precompiled dependencies and uncontrolled OS file caches. Pi baseline: 1.7.0. PTY timing includes delivery of the completed frame and excludes emulator paint, compositing and physical display.

| Gate | Julia Forever | Pi baseline / limit | Result |
|---|---:|---:|---|
| Median first usable prompt | 15.320 s | 0.469 s | FAIL |
| Maximum settled RSS | 614.57 MiB | 100.27 MiB | FAIL |
| Maximum startup peak RSS | 614.57 MiB | 100.27 MiB | FAIL |
| Every observed action below 10 ms | 881.043 ms maximum | <10 ms | FAIL |

The production first-input maximum was 881.043 ms. The separate 139-action scenario had median 0.880 ms and maximum 769.154 ms; its low median does not satisfy the maximum gate. **Compiled qualification is pending in CI.** No earlier-commit timings are reused as current proof. Recording/GIF durations are demonstration timings, not latency measurements.
