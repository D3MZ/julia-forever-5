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

## Compiled performance: all four gates failed

[Raw compiled report](performance/compiled-benchmark.json) · [Summary](performance/compiled-summary.json) · [Complete CI artifact](performance/compiled-ci.zip) · [Build and benchmark log](performance/compiled-ci.log) · [Measurement boundary and remaining costs](performance/review.md).

The compiler-enabled system image built successfully. The strict run completed five alternating fresh-process trials per harness and all 139 scenario actions. It used Julia 1.13.4, Tachikoma 2.8.1, PackageCompiler 2.4.5 and Pi 1.7.0 on the same Linux CI runner with four logical CPUs, with default motion enabled and tracing disabled. Its source is clean synthetic merge `fcf6ed35bcc69e097ab2e752927d94e640939acd`; only the README benchmark table differs from PR head `c09d8bd`.

| Gate | Julia Forever | Pi baseline / limit | Result |
|---|---:|---:|---|
| Median launch to usable prompt | 859.471 ms | 369.025 ms | FAIL |
| Maximum settled RSS | 346.480 MiB | 109.066 MiB | FAIL |
| Maximum startup peak RSS | 346.480 MiB | 109.191 MiB | FAIL |
| Every observed action below 10 ms | 68.380 ms maximum | <10 ms | FAIL |

| Interaction | Observed maximum |
|---|---:|
| Production first-input acknowledgement, five trials | 0.494 ms |
| Menu open/navigation/selection, four actions | 0.457 ms |
| Enter acknowledgement, 41 submissions | 14.992 ms |
| Legacy Escape to restored screen | 68.380 ms |
| Kitty Escape to restored screen | 16.796 ms |

The 139-action median was 0.868 ms and p95 was 7.484 ms. One Enter submission exceeded the budget while the CPU component was sampling. The strict job correctly exited 1; **the PR remains a draft and no performance pass is claimed**.

Startup is process-cold with installed dependencies and uncontrolled OS file caches. The latency clock includes delivery of completed native PTY output, excluding emulator paint, compositing and physical display. The system image SHA-256 is `735a5a42e328b2f1890cf5af22fc4457600f09fedcc1031345dd1013eed2ce7e`; the artifact preserves its source/version stamps and raw traces.

## Source diagnostic on the local runner

[Raw source report](performance/source-benchmark.json) · [Summary](performance/source-summary.json) · [Raw terminal captures](performance/source-captures.zip) · [Production and interaction traces](performance/diagnostic-traces.zip).

This separate, uncompiled run also completed five trials per harness and 139 actions: median startup 15.320 s versus Pi 0.469 s, maximum settled/peak RSS 614.570 MiB versus 100.270 MiB, and maximum latency including startup acknowledgement 881.043 ms. Its interaction median was 0.880 ms and maximum 769.154 ms. All four gates failed. These local and CI runs use different machines; their figures are not a controlled before/after speedup comparison.

The native recording and GIF are visual demonstrations. Their deliberate holds, frame delays and playback duration are not latency measurements.
