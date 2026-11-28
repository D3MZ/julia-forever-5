# Terminal components and evidence

The terminal uses Tachikoma's widgets, native cell buffers, differential output and recording format. Pink marks focus, cyan marks activity, violet separates structure, and green marks completion. Selection changes immediately; submission clears the composer and shows the queued prompt without waiting for the submission worker or provider. A 120 ms color decay gives actions feedback without continuous animation.

The layout puts component panels beside the transcript on wide terminals and below it on narrow terminals. Transcript wrapping is cached; CPU samples and transcript length use stable UI types. `JULIAFOREVER_REDUCED_MOTION=1` disables feedback animation.

Transcript projection indexes the stable `Session` value into a string vector. Context projection uses a chronological append/reset reduction with inference specialization disabled for the history tuple. Both preserve the immutable session history and avoid compiling a new growing tuple expression or composed function for each conversation length.

References: [Gum](https://github.com/charmbracelet/gum), [Crush](https://github.com/charmbracelet/crush), [Pi](https://github.com/earendil-works/pi), Tachikoma [performance](https://kahliburke.github.io/Tachikoma.jl/v2.6.1/performance) and [recording](https://kahliburke.github.io/Tachikoma.jl/v2.6.1/recording). The implementation is checked against the repository's Tachikoma 2.8.1 dependency.

## Modify the running harness

The normal Julia tool exposes `host`, `runtime` and `terminal` in its persistent workspace. A configured agent can answer a CPU-monitor request by executing:

```julia
using JuliaForever5, Components
register!(terminal, cpucomponent(terminal))
```

That registers a real Components lifecycle. A worker samples operating-system CPU counters; immutable published snapshots wake the same running terminal. The initial panel says `Sampling` until two counter observations exist. The default interval is 0.5 seconds.

```math
u_i=\frac{\Delta(\mathrm{user}_i+\mathrm{nice}_i+\mathrm{sys}_i+\mathrm{irq}_i)}{\Delta(\mathrm{user}_i+\mathrm{nice}_i+\mathrm{sys}_i+\mathrm{irq}_i+\mathrm{idle}_i)},
\qquad \bar u=\frac{1}{N}\sum_{i=1}^{N}u_i.
```

The monitor is one implementation of the arbitrary panel contract:

```julia
using JuliaForever5, Components
import Tachikoma

panel = Component(:notes; provides=(Service{:notes},)) do
    render = (data, area, buffer, theme) -> Tachikoma.render(
        Tachikoma.Paragraph(data; style=Tachikoma.Style(fg=theme.cyan)), area, buffer)
    Service{:notes}(TerminalPanel(:notes, 4, render, "Agent-defined panel")), Returns(nothing)
end
register!(terminal, panel)
```

`replace!(terminal, component)` shuts down the previous implementation and mounts its replacement. `unregister!(terminal, :cpu)` stops the sampler and removes the panel. A component's shutdown callback owns its timers, channels and tasks. Rendering performs no sampling, registry lookup or file access.

The full renderer, theme, input handler and bindings are independent component values:

```julia
install!(terminal, (; theme=TerminalTheme(), render=terminalrender))
install!(terminal, (; input=terminalinput!, bindings=keybindings(((:ctrl, 'j') => :submit,))))
install!(host, (; provider=(request, emit) -> FinalResponse("Replacement provider")))
```

UI changes are prepared on the worker, including compilation of known callback signatures, then published to the UI queue. The UI consumes one snapshot at a time. New agent runs capture the installed host profile; existing runs retain their own profile. The shared session/event kernel remains fixed.

The tests execute all these edits through **provider tool requests → Julia tool → CodeMode → Components**, in one running model, then continue the conversation. The provider is a deterministic fixture: this proves the execution capability and lifecycle, without claiming a live model's planning quality. Tests also cover two hosts sharing an AgentSpec without sharing workspace variables or mutation capabilities.

## Input and rendering

The POSIX runner uses a blocking wake channel. Keyboard input, component output and `SIGWINCH` wake it immediately. Only the short action-feedback interval schedules animation ticks. Windows' native console delegates to Tachikoma's upstream loop and is not qualified by the POSIX latency tests.

`terminalframe!` executes pre-render, view, diff, native output flush and post-render. Ctrl+R starts or stops native `.tach` recording; saving runs on a worker.

Submitting a prompt enqueues a `TerminalSubmission`. A separate worker parses commands and starts the run. Replies return to the UI queue tagged with their originating session and selection generation, so an old response cannot switch away from a more recent user selection. Queued text is retired only when its committed user event arrives.

## Run the checks

```sh
julia --project --threads=4,1 -e 'using Pkg; Pkg.instantiate(); Pkg.test()'
julia --project=recording -e 'using Pkg; Pkg.instantiate()'
python -m pip install -r scripts/requirements-terminal.txt
python -m unittest discover -s test -p 'test_terminal_benchmark.py'
julia --project --startup-file=no --threads=4,1 scripts/terminal_evidence.jl evidence/terminal
python scripts/compact_terminal_previews.py evidence/terminal
```

The evidence script records actual Tachikoma frames for typing, command selection, submission, streaming, session switching, scrollback, resize, CPU install/replace/remove, renderer/theme/input replacement and provider replacement. It saves native `.tach`, animated SVG, PNG milestones, source hashes and assertions. Labeled demonstration states hold for 150 ms; those deliberate holds are recorded in metadata and excluded from latency measurements. Compact previews are decoded-pixel-identical to their native exports.

Inspect the wide CPU panel, narrow command menu, replaced renderer and continued conversation. Check contrast, clipping, focus, scroll behavior and motion. Automated assertions supplement this review; a recording alone does not establish visual quality.

## Build and measure startup

The optional system image retains Julia's compiler so agents can define new methods after startup. It compiles common input, rendering, output and component paths ahead of launch. Installation and compilation are separate from process-cold startup. The builder defaults `JULIA_IMAGE_THREADS` to one and `JULIA_HEAP_SIZE_HINT` to `2G` for its compilation children. These control build resource use independently of the running application; the heap hint is not a hard resident-memory limit. The [Julia documentation](https://docs.julialang.org/en/v1/manual/environment-variables/#JULIA_IMAGE_THREADS) defines those settings.

```sh
npm install --prefix /tmp/juliaforever-pi @earendil-works/pi-coding-agent@1.7.0
python scripts/terminal_benchmark.py --pi /tmp/juliaforever-pi/node_modules/.bin/pi \
  --runs 1 --samples 3 --trace-compile build/terminal-trace.jl \
  --output evidence/uncompiled-benchmark.json --report-only
julia --project=build -e 'using Pkg; Pkg.instantiate()'
julia --project=build --startup-file=no --threads=4,1 scripts/build_sysimage.jl
bin/juliaforever
```

The launcher checks source hashes and Julia version before using the image. After source or dependency changes, rebuild it. The default filename is `build/juliaforever.so` on Linux and `build/juliaforever.dylib` on macOS. `JULIAFOREVER_SYSIMAGE` selects another image; `none` forces source mode. The launcher defaults to four worker threads and one interactive thread; `JULIAFOREVER_THREADS` overrides this, and `JULIA` selects the executable. `JULIAFOREVER_TRACE_COMPILE=/absolute/path/trace.jl` optionally records compilation through the actual launcher.

The diagnostic `--trace-compile` run records each production startup separately from the interaction fixture. It preserves `startup-juliaforever-*.trace.jl` and `interactions.trace.jl` beside the JSON report and combines their distinct statements into the requested trace file for the image builder. Available traces are combined even if a later scenario fails. This covers the default host and launcher keyword path as well as the deterministic provider. Tracing adds overhead; strict measurements omit `--trace-compile` and explicitly disable inherited launcher tracing.

Run the strict measurement with an explicit image:

```sh
python scripts/terminal_benchmark.py --pi /tmp/juliaforever-pi/node_modules/.bin/pi \
  --sysimage build/juliaforever.so --output evidence/terminal-benchmark.json
```

The script verifies the image fingerprint, runs five alternating fresh-process trials for each harness, and captures native PTY output at 120 × 36 cells. It measures installed/precompiled applications with uncontrolled operating-system file caches; it does not claim disk-cold startup. Both receive the same terminal responses and isolated configuration. Pi runs offline with no project-local customization. Startup invokes the actual launcher, including image verification, then types a unique string to verify that the visible prompt accepts input. Interactive scenarios use a delayed deterministic provider to keep background work active without credentials. Default action animation remains enabled throughout the strict benchmark.

| Gate | Measurement |
|---|---|
| Startup faster than Pi | Median process launch to the first complete prompt and visible input acknowledgement |
| Resident memory lower than Pi | Maximum settled RSS across fresh-process trials |
| Startup peak memory lower than Pi | Maximum process high-water RSS through startup and 0.5 seconds of settling |
| Every observed action below 10 ms | Maximum input-to-visible-output time, including first-use actions, resize and Escape |

The interaction scenario retains first-use costs and covers typing, delete, menu open/navigation/selection, Home/End/PageUp/PageDown, session switching, narrow/wide resize, repeated Enter submissions and typing/submission with a sampling CPU component. Each state change must appear inside a completed native synchronized frame; a following partial frame cannot satisfy the assertion. The CPU stress fixture samples every 20 ms and spaces action groups by 25 ms, outside the measured action interval. The two Escape encodings run in separate fresh sessions and stop at receipt of the native alternate-screen exit sequence. Startup input acknowledgements are also included in the maximum latency gate. Raw samples, terminal captures, commands, versions and machine metadata remain in the report. Missing baselines or interrupted scenarios remain unverified; `--report-only` records failures without enforcing the exit code.

PTY receipt includes input parsing, scheduling, drawing and output delivery. It excludes emulator paint, compositing and physical display scanout. Tachikoma's legacy bare-Escape parser has a 50 ms ambiguity timeout; Kitty's explicit Escape sequence avoids that ambiguity. The strict gate includes this slow legacy path and therefore remains failing until it is addressed. Startup peak RSS excludes later interactions; the interaction process's memory is reported separately without claiming a Pi workload comparison.

CI keeps functional/visual evidence and strict performance results as separate artifacts. The strict budget job fails when any measured target is missed. A fast warmed median cannot erase a slow first action, an unavailable baseline or a failing maximum.
