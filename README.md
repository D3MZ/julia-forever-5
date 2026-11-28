# Live terminal component evidence

[Source e6b0e29f7dd13f91f54640c256c211efcbdea807](https://github.com/D3MZ/julia-forever-5/commit/e6b0e29f7dd13f91f54640c256c211efcbdea807) · [PR #2](https://github.com/D3MZ/julia-forever-5/pull/2) · [Reproduction](https://github.com/D3MZ/julia-forever-5/blob/e6b0e29f7dd13f91f54640c256c211efcbdea807/docs/terminal.md)

Native Tachikoma capture from a clean source checkout: **250 frames, 19 passing checks**. A deterministic provider exercises the normal Julia tool and Components lifecycle; this demonstrates live execution and replacement, without asserting a model's autonomous planning ability.

![Live CPU component](preview-cpu.png)

The CPU panel samples actual operating-system counters. The same capture replaces the panel with agent-defined code, replaces theme/renderer/input/bindings, removes the component and stops its worker, replaces the provider, then continues the conversation.

| Review | Artifact |
|---|---|
| Narrow command menu | [PNG](preview-narrow.png) |
| Replaced presentation | [PNG](preview-presentation.png) |
| Continued conversation after provider replacement | [PNG](preview-provider.png) |
| Wide native capture, 246 frames | [terminal-wide.tach](terminal-wide.tach) |
| Narrow native capture, four frames | [terminal-narrow.tach](terminal-narrow.tach) |
| Source provenance, scenarios and checks | [recording.toml](recording.toml) |
| Decoded pixel equality and hashes | [previews.json](previews.json) |
| Visual inspection scope | [visual-review.md](visual-review.md) |

Labeled demonstration states hold for at least 150 ms. These are recorded demonstration timing, not input-latency results. Four native PNG exports were visually inspected; no control overlap or clipping was observed. The browser playback of the animated SVG was not visually inspected.

The source suite passed **453 Julia assertions across 47 test sets** and **five Python measurement regression tests**. Performance is qualified separately: the requested startup, memory and worst-action targets are not established by these recordings.

Required references: Tachikoma [performance](https://kahliburke.github.io/Tachikoma.jl/v2.6.1/performance) and [recording](https://kahliburke.github.io/Tachikoma.jl/v2.6.1/recording).
