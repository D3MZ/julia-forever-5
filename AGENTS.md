# Julia Forever

Keep the history algebra pure and the code close to its mathematics. Prefer small functions, multiple dispatch, native operators and immutable snapshots. Validate at configuration boundaries. Use `Threads.@spawn`, tasks and blocking channels; do not introduce `@async`, polling or synchronous work in a UI callback.

## CLI and TUI changes

Use these Tachikoma references for every change affecting terminal presentation, input, layout, widgets or the event loop:

- [Performance](https://kahliburke.github.io/Tachikoma.jl/v2.6.1/performance): measure the complete update, view, diff and flush path. Check the implementation against the version in `Project.toml`.
- [Recording](https://kahliburke.github.io/Tachikoma.jl/v2.6.1/recording): execute the interaction, save the native `.tach` recording, export its frames and inspect the rendered result.

The visual direction is Gum's focused choices and spacing with restrained neon pink, cyan and violet on a dark background. [Gum](https://github.com/charmbracelet/gum), [Crush](https://github.com/charmbracelet/crush) and [Pi](https://github.com/earendil-works/pi) are references. Selection, submission and completion should have distinct, immediate feedback. Motion should finish quickly; idle screens should stay still. Preserve readable text, narrow layouts, reduced motion and keyboard navigation.

### Required evidence

1. Run the ordinary harness and component lifecycle tests.
2. Record real Tachikoma output for typing, menu selection, Enter, streaming, session switching, scrolling, resize and component install/replace/remove. Inspect exported wide and narrow frames for clipping, contrast, focus and unexpected movement. A recording is evidence to review, not an automatic proof of beauty.
3. Measure fresh-process startup through the first usable prompt, resident memory after that prompt and peak RSS against the pinned Pi baseline on the same machine, terminal size and environment. Report versions, commands, sample counts and all samples. Report process-cold startup separately from package installation, precompilation and operating-system cache state.
4. Measure first-use and repeated input-to-flush latency with a real PTY, including menu navigation and every Enter submission in the scenario. Gate on the maximum, not only an average or percentile. Include background runs and an active component. Rendering alone does not measure input scheduling or output delivery.
5. The acceptance targets are **startup faster than Pi**, **lower resident and peak memory than Pi**, and **every measured user action below 10 ms**. Missing measurements or an unavailable baseline are unverified, never a pass. Preserve failing results. Terminal output timing excludes the terminal emulator's paint, compositor and physical display; do not describe it as measured photon latency.

All evidence must identify the exact source commit. Keep the native recordings, exported frames, raw timings and machine metadata as CI artifacts. Run `scripts/terminal_evidence.jl` and `scripts/terminal_benchmark.py` after terminal changes; the CI workflow is the executable checklist.

## Live components

Agents modify the running harness through `Components`, not by editing core source and restarting. The Julia workspace exposes `host`, `runtime` and `terminal`. Install profile changes through `install!`; use component registration, replacement and removal for widgets. Component startup, sampling, compilation and teardown happen outside rendering. Publish immutable data to the UI thread and release timers/tasks on removal.

The CPU monitor is an example of the general widget contract. Keep the renderer, theme and input handler replaceable. The proof must execute provider tool requests through the normal Julia tool, show the widget appear in the existing model, replace it, remove it, and verify continued conversation and resource cleanup. Label deterministic provider fixtures as such; they verify execution capability rather than live-model planning quality.
