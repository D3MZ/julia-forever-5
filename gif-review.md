# Native GIF review

Source: `c09d8bd986e3345f63b011bad67fe67f36b7b178`. The recording reports `dirty=false`; no tracked code changed during export.

Tachikoma 2.8.1's native `export_gif_from_snapshots` on Julia 1.13.4 received all 246 snapshots and original timestamps. Font: DejaVu Sans Mono size 16; cells: 10 × 20 pixels. No FPS override, frame selection, timestamp rewrite or Pillow GIF encoding was used. `export_native_gif.jl` records the procedure.

- Dimensions: 1200 × 720 pixels.
- Encoded frames: 235; native export coalesced 11 identical frames.
- Duration: 26.66 seconds, looping.
- File size: 1,071,772 bytes.
- GIF SHA-256: `da656bfe9c1e514e6ca3be57c4d351e7c7e30f1eb1cddfaa61556e79de54bd86`.
- Native `.tach` SHA-256, unchanged: `270317022fdbe7c551fac7941d1e294f9a7a3bbc98f9c30c0b68a51cf7129c9a`.

The exporter uses 10 ms GIF units and a **20 ms minimum** source-frame delay. Encoded duration matches the sum of those native-export delays. The initial 3.180 second timestamp offset is omitted. These viewing timings are not latency measurements.

Native 256-color quantization makes the GIF a viewing derivative; PNG previews remain pixel-identical evidence. Decoded menu, CPU, replaced-presentation and provider-continuation frames (indices 1, 31, 123, 233, zero based) were visually inspected. Expected states, current binding hints, focus, colors, text and panels remain readable without observed corruption. Mean absolute channel differences from matching native PNGs were 3.25–3.29 on a 0–255 scale.

Pillow only inspected/decoded the GIF and saved representative frames. `gif-inspection.json` contains every delay and comparison; `gif-export.toml` contains provenance. Full animated playback in a browser was not visually inspected.
