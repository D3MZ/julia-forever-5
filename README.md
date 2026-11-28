# Terminal evidence

[Source c93913f](https://github.com/D3MZ/julia-forever-5/tree/c93913f61a501a6656745a5d57e51aeba73a8b2f) · [PR #2](https://github.com/D3MZ/julia-forever-5/pull/2)

Recorded from a clean checkout of `c93913f61a501a6656745a5d57e51aeba73a8b2f` with Julia 1.13.4 and Tachikoma 2.8.1. [Provenance and assertions](recording.toml) report `dirty=false`, **19/19 scenario checks** and **250 native frames**. The functional Julia test suite passed **507/507 assertions**.

![Native Tachikoma recording of live component changes](terminal-wide.gif)

## Executed scenario

The running harness installs a CPU monitor, samples operating-system counters, replaces the monitor with an agent-defined panel, changes the renderer and theme, replaces the input handler and submit binding, removes the panel with cleanup, and replaces the provider. A subsequent prompt receives the replacement provider's response. Typing, command selection, immediate submission echo, streaming, session switching, scrolling, resize and reduced motion are also recorded.

The provider is a **deterministic fixture**. Its edits execute through the normal **Host → Julia tool → CodeMode → Components** route. This verifies execution capability and lifecycle behavior; it does not measure a live model's ability to plan these edits.

## Review artifacts

| Preview | Recorded state |
|---|---|
| [CPU panel](preview-cpu.png) | Live monitor beside the transcript, 120 × 36 cells |
| [Narrow menu](preview-narrow.png) | Stacked monitor and selected command, 64 × 26 cells |
| [Presentation replacement](preview-presentation.png) | Installed renderer, theme and replacement panel |
| [Provider continuation](preview-provider.png) | Conversation continues after removal and provider replacement |

All four PNG previews preserve every decoded pixel of their native exports. [Compression metadata](previews.json) contains source/output hashes. [Visual review](visual-review.md) records the inspected states and limits.

Native recordings: [wide, 246 frames](terminal-wide.tach) · [narrow, 4 frames](terminal-narrow.tach). These retain the original cell data and timestamps.

## GIF limits

The [GIF](terminal-wide.gif) was exported by Tachikoma from all 246 wide snapshots with unmodified timestamps, DejaVu Sans Mono size 16 and 10 × 20 pixel cells. It contains 235 encoded frames at 1200 × 720 pixels and lasts 26.39 seconds; native export coalesced 11 identical frames.

GIF delays use 10 ms units with a **20 ms minimum**. The initial native timestamp offset is omitted, and colors undergo native 256-color quantization. No FPS override or timestamp rewrite was applied. The GIF is a viewing derivative; the native recordings and lossless PNGs retain the stronger fidelity evidence. Recorded demonstration states include deliberate 150 ms holds.

[GIF review](gif-review.md) · [Export provenance](gif-export.toml) · [Decoded frame inspection](gif-inspection.json) · [Export procedure](export_native_gif.jl)

## Performance status

**Compiled performance qualification is pending.** Startup and memory comparisons against Pi, and the maximum input-to-frame target below 10 ms, require measurements from this source commit. Earlier-commit timings are not current proof. Recording and GIF playback durations are demonstration timings, not latency measurements. The [measurement method](https://github.com/D3MZ/julia-forever-5/blob/c93913f61a501a6656745a5d57e51aeba73a8b2f/docs/terminal.md) defines the separate acceptance gates.
