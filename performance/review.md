# Performance review

Source: `c09d8bd986e3345f63b011bad67fe67f36b7b178`. The [source report](source-benchmark.json) failed all four gates. The corrected [compiled run](compiled-benchmark.json) also completed and failed all four gates in [CI](https://github.com/D3MZ/julia-forever-5/actions/runs/46176425218/job/141076151478): 859.471 ms median usable startup, 346.480 MiB maximum settled RSS, 14.992 ms maximum Enter acknowledgement and 68.380 ms overall maximum. Pi measured 369.025 ms startup and 109.066 MiB RSS. The compiled and local source measurements used different runners.

## Measurement boundary

The measured interval starts immediately before writing input to the controlling PTY and ends when it receives the completed native output containing the expected visible state. It includes parsing, scheduling, update, rendering, diffing and output delivery. It excludes emulator paint, compositing and physical display scanout. Five fresh-process trials alternate between the two programs; installed dependencies and operating-system file caches are shared assumptions, so this is process-cold rather than disk-cold startup.

Every-action acceptance uses the maximum of the 139 scenario actions and all five production-startup input acknowledgements. Prompt submission is acknowledged by a cleared composer plus visible queued text, before provider completion. A repeated-frame refresh or a trailing partial frame cannot satisfy the expected state.

## Remaining costs

| Cost | Evidence | Consequence |
|---|---|---|
| Unanswered graphics negotiation | Tachikoma 2.8.1 calls `_detect_sixel_geometry!` before the first local-terminal frame, even with `TACHIKOMA_GFX=none`; the unanswered query has a 0.5-second deadline. | The benchmark retains this startup cost. Precompilation cannot remove the wait. |
| Legacy Escape ambiguity | The upstream parser waits up to 50 ms for bytes following a bare Escape. | This path cannot satisfy the current 10 ms maximum. Kitty encoding is measured separately. |
| Terminal teardown | `leave_tui!` includes a 15 ms drain delay before restoring the alternate screen. | Quit-to-restored-screen time is retained in the gate. |
| Dynamic compilation | Agents retain the Julia compiler and may define methods at runtime. | A system image must cover production paths while preserving that capability. It does not guarantee all future component code meets the budget. |

Primary implementation: [Tachikoma terminal lifecycle](https://github.com/kahliburke/Tachikoma.jl/blob/f7856af387ad47e7df9311e88094a7628fd7567b/src/terminal.jl) and [input implementation](https://github.com/kahliburke/Tachikoma.jl/blob/f7856af387ad47e7df9311e88094a7628fd7567b/src/events.jl). The Escape scenario waits 1.05 seconds before injecting its measured key because upstream suppresses startup Escape noise. It therefore does not qualify Escape presses inside that initial suppression window.

The image trace now includes actual production startup, default host construction and first input, separately from the deterministic interaction fixture. Raw traces survive a failed diagnostic and their distinct statements are combined for the image builder. The strict run disables tracing. [Trace archive](diagnostic-traces.zip).

## Scope

The native recording validates specific layouts and component lifecycles. Its deliberate 150 ms holds and GIF frame quantization are demonstration timing, not performance evidence. The provider is deterministic; network/model latency is excluded from local acknowledgement measurements. Current timing qualification covers the POSIX runner; the Windows fallback uses the upstream loop and is not qualified by these measurements.

The existing behavioral audit also retains a known command-discovery gap: a replacement parser can accept `/assist` while the built-in completion vocabulary does not discover it. Passing assertions verify that this limitation remains reported; they do not claim every audited contract passes.
