# Native GIF review

Source: `c93913f61a501a6656745a5d57e51aeba73a8b2f`. The source recording reports `dirty=false`; no tracked code changed during export.

`terminal-wide.gif` was produced by Tachikoma 2.8.1's native `export_gif_from_snapshots` on Julia 1.13.4. All 246 snapshots and their original timestamps were supplied, with DejaVu Sans Mono size 16 and 10 × 20 pixel cells. No FPS override, frame selection, timestamp rewrite or Pillow GIF encoding was used. `export_native_gif.jl` records the export procedure.

- Dimensions: 1200 × 720 pixels.
- Encoded frames: 235; native export coalesced 11 identical frames.
- Duration: 26.39 seconds, looping.
- File size: 1,074,240 bytes.
- GIF SHA-256: `ac33a3a45019cb3219f2d7963d447e817337bdb3f3ceaaf192c775f7e0b4a84f`.
- Native `.tach` SHA-256, unchanged: `8807ba7be4104e1a2d2939b1de0233e4ffa9651324eb9703fa9b71716a7a9602`.

## Timing and color limits

The native exporter uses 10 ms GIF units and a **20 ms minimum** source-frame delay. Encoded duration exactly matches the sum of those native-export delays. The recording's initial 2.148 second timestamp offset is not represented in the GIF. These viewing timings are not latency measurements.

Native 256-color quantization makes the GIF a viewing derivative; the four PNG previews remain the pixel-identical evidence. Decoded menu, CPU, replaced-presentation and provider-continuation frames (indices 1, 31, 123, 233, zero based) were visually inspected. Expected states, focus, colors, text and panel layout remain readable, without observed corruption. Mean absolute channel differences from matching native PNGs were 3.25–3.29 on a 0–255 scale.

Pillow only inspected/decoded the GIF and saved representative inspection frames. `gif-inspection.json` contains all frame delays and comparisons; `gif-export.toml` contains export provenance. Full animated playback in a browser was not visually inspected.
