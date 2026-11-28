# Native terminal visual review

Source: `c93913f61a501a6656745a5d57e51aeba73a8b2f`; `dirty=false`. Julia 1.13.4; Tachikoma 2.8.1. The deterministic provider executes the normal Host → Julia tool → CodeMode → Components route.

All **19 assertions passed across 250 native frames**. Both `.tach` files round-tripped through Tachikoma's loader. The four compact PNG previews preserve every decoded pixel of their native exports; `previews.json` records their hashes.

## Inspected final PNGs

- `preview-cpu.png`: 120 × 36 cells. The live CPU percentage, gauge and history occupy a right sidebar without obscuring the transcript, composer or footer.
- `preview-narrow.png`: 64 × 26 cells. The CPU panel stacks above the command palette; selected `/cancel`, cursor and footer remain distinct.
- `preview-presentation.png`: the running harness displays the installed mint theme, `Agent renderer` heading and replacement panel.
- `preview-provider.png`: panel removal restores transcript width; a subsequent user prompt receives `Replacement provider answered.`

No text clipping, control overlap or layout corruption was observed in these four frames. This review covers these recorded scenarios; it is not a guarantee for every terminal size, font or possible component.

## Native timing

The wide recording contains 246 frames over 24.694 seconds; the narrow recording contains 4 over 0.456 seconds. Native SVG structure and timing were checked: 46 wide milestones (24.859s) and 3 narrow milestones (0.456s), with valid monotonic visibility intervals. Browser animation playback was not visually inspected.

The native timestamps include deliberate 150 ms milestone holds. Minimum observed holds were 151.114 ms wide and 151.584 ms narrow. These demonstration timings are excluded from separate PTY latency acceptance.
