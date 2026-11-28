# Native terminal visual review

Source: `e6b0e29f7dd13f91f54640c256c211efcbdea807`. Recording reports `dirty=false`.

Julia 1.13.4; Tachikoma 2.8.1; native PNG export with DejaVu Sans Mono. The provider is a deterministic fixture executing the normal Host → Julia tool → CodeMode → Components route.

## Inspected final frames

- `preview-cpu.png`: 120 × 36 cells. CPU panel occupies the right column; transcript, prompt and footer remain readable. Live percentage, gauge and sample history are visible.
- `preview-narrow.png`: 64 × 26 cells. CPU panel stacks above the command palette; the selected `/cancel` row, composer cursor and footer remain distinct. No control overlap observed.
- `preview-presentation.png`: the same running harness shows the agent-installed mint theme, `Agent renderer` heading and replacement panel. Transcript remains readable.
- `preview-provider.png`: component removal and provider replacement are followed by a new user prompt and `Replacement provider answered.` The empty panel area is reclaimed by the transcript.

No text clipping or control overlap was observed in these four exported frames. This is an inspection of recorded scenarios, not a guarantee for all terminal sizes, fonts or possible component implementations.

## Integrity and timing

All 19 component/presentation assertions passed across 250 native frames. Both `.tach` files round-tripped through Tachikoma's loader. Compact PNGs preserve their source dimensions, mode and every decoded pixel; `previews.json` records source/output SHA-256 values.

The wide native recording has 246 frames over 28.019 s; the narrow recording has 4 frames over 0.454 s. Animated SVG structure and SMIL timing were checked: 46 wide milestone frames (28.185s) and 3 narrow milestone frames (0.453s), valid monotonic visibility intervals, and matching milestone counts. Animated playback itself was not visually inspected in a browser.

The native timestamps include deliberate 150 ms holds after labeled milestones; observed minimum adjacent-frame holds were 151.136 ms wide and 150.874 ms narrow. These are demonstration timings, not latency acceptance results. Performance is measured separately through the PTY benchmark.
