# Native terminal visual review

Source: `c09d8bd986e3345f63b011bad67fe67f36b7b178`; `dirty=false`. Julia 1.13.4; Tachikoma 2.8.1. The deterministic provider executes the normal Host → Julia tool → CodeMode → Components route.

All **19 assertions passed across 250 native frames**. Both `.tach` files round-tripped through Tachikoma's loader. The four compact PNG previews preserve every decoded pixel of their native exports; `previews.json` records their hashes.

## Inspected final PNGs

- `preview-cpu.png`: 120 × 36 cells. Live CPU percentage, gauge and history occupy a right sidebar without obscuring the transcript, composer or footer.
- `preview-narrow.png`: 64 × 26 cells. The CPU panel stacks above the command palette; selected `/cancel`, cursor and footer remain distinct.
- `preview-presentation.png`: the running harness displays the installed mint theme, `Agent renderer` heading and replacement panel.
- `preview-provider.png`: panel removal restores transcript width; a later prompt receives `Replacement provider answered.`

The integrated footer displays `/ commands`, `Enter send`, `Tab session`, `PgUp/PgDn scroll`, `Ctrl+X stop` and `Esc quit` at the wide size. Narrow layout retains `/ commands` and `Enter send`. These hints come from the active binding map. The fixture adds Ctrl+J while retaining Enter, so Enter remains the preferred displayed submit binding; the Ctrl+J submission is independently verified by the scenario.

No text clipping, control overlap or layout corruption was observed in these frames. This review covers the recorded scenarios, not every terminal size, font or possible component.

## Native timing

The wide recording contains 246 frames over 25.990 seconds; the narrow recording contains 4 over 0.479 seconds. SVG structure and timing were checked: 46 wide milestones (26.157s) and 3 narrow milestones (0.48s), with valid monotonic visibility intervals. Browser animation playback was not visually inspected.

Native timestamps include deliberate 150 ms milestone holds. Minimum observed holds were 151.116 ms wide and 151.077 ms narrow. These demonstration timings are excluded from separate PTY latency acceptance.
