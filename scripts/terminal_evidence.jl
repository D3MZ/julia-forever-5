using JuliaForever5, Components, TOML, SHA
import Tachikoma

const ROOT = dirname(@__DIR__)
const RECORDING_HOLD_SECONDS = 0.15
push!(LOAD_PATH, joinpath(ROOT, "recording"))
import FreeTypeAbstraction, ColorTypes

const EDITS = Dict(
    "Add a CPU monitor" => raw"""
        using JuliaForever5, Components
        import Tachikoma
        register!(terminal, cpucomponent(terminal; interval=0.1))
        "CPU monitor installed"
        """,
    "Replace the monitor" => raw"""
        replacement = Component(:cpu; provides=(Service{:cpu},)) do
            render = (data, area, buffer, theme) -> Tachikoma.render(Tachikoma.Paragraph(data; block=Tachikoma.Block(title="Agent component", border_style=Tachikoma.Style(fg=theme.cyan)), style=Tachikoma.Style(fg=theme.cyan)), area, buffer)
            Service{:cpu}(TerminalPanel(:cpu, 5, render, "Live replacement")), () -> put!(released, :cpu)
        end
        replace!(terminal, replacement)
        "Monitor replaced without restarting"
        """,
    "Change the presentation" => raw"""
        renderer = function (model, frame, presentation, theme, panels)
            terminalrender(model, frame, presentation, theme, panels)
            Tachikoma.set_string!(frame.buffer, 2, 1, "Agent renderer", Tachikoma.Style(fg=theme.pink, bg=theme.background))
        end
        install!(terminal, (; render=renderer, theme=TerminalTheme(pink=Tachikoma.ColorRGB(0x7d, 0xff, 0xc4))))
        "Renderer and theme replaced live"
        """,
    "Change the input handler" => raw"""
        handler = function (model, event)
            put!(inputcalls, :input)
            terminalinput!(model, event)
        end
        install!(terminal, (; input=handler, bindings=keybindings(((:ctrl, 'j') => :submit,))))
        "Input handler replaced; Ctrl+J submits"
        """,
    "Remove the monitor" => raw"""
        unregister!(terminal, :cpu)
        "Monitor removed and resources released"
        """,
    "Replace the provider" => raw"""
        install!(host, (; provider=(request, emit) -> FinalResponse("Replacement provider answered.")))
        "Provider replaced for the next run"
        """,
)

const STREAM = ("The CPU sampler runs independently. ", "Input remains available while a worker waits. ", "Conversation and components share the live harness.")

evidencereply(event::ToolsCompleted, emit, controls) = FinalResponse("Component change applied.")

function evidencereply(event::UserMessage, emit, controls)
    put!(controls.entered, event.content)
    take!(controls.release)
    evidencecontent(Val(event.content == "Stream a reply"), event.content, emit, controls)
end

evidencecontent(::Val{false}, prompt, emit, controls) = evidencetool(get(EDITS, prompt, nothing))
evidencetool(::Nothing) = FinalResponse("Conversation continued after the component change.")
evidencetool(code::String) = ToolRequests((ToolCall(gensym(:component), :julia, (; code)),))

function evidencecontent(::Val{true}, prompt, emit, controls)
    for chunk in STREAM
        emit(StreamDelta(:text, chunk))
        put!(controls.chunks, chunk)
        take!(controls.release)
    end
    FinalResponse(join(STREAM))
end

function evidencefixture(directory)
    controls = (; entered=Channel{String}(Inf), release=Channel{Bool}(Inf), chunks=Channel{String}(Inf), released=Channel{Symbol}(Inf), inputcalls=Channel{Symbol}(Inf))
    provider = (request, emit) -> evidencereply(last(request.history), emit, controls)
    agent = AgentSpec(; plugins=merge(baseplugins(), (; provider, journal=MemoryJournal(), logging=Returns(nothing))), settings=merge(defaultsettings(), (; authentication=Authentication(protocol=:none))))
    control = TerminalControl()
    host = Host(agent; terminal=control)
    bindworkspace!(hoststate(host).agent.plugins.code, (; controls.released, controls.inputcalls))
    model = TerminalModel(host, activesession(host); terminal=control, events=host.events)
    wakes = Channel{Symbol}(Inf)
    Tachikoma.set_wake!(model, () -> put!(wakes, :output))
    sink = IOBuffer()
    terminal = Tachikoma.Terminal(io=sink, size=(rows=36, cols=120), external_size=true)
    (; directory, controls, host, model, wakes, sink, terminal, steps=NamedTuple[], checks=NamedTuple[], exports=NamedTuple[], recordings=Tachikoma.CastRecorder[])
end

function evidencehold!()
    ready = Channel{Nothing}(1)
    timer = Timer(_ -> put!(ready, nothing), RECORDING_HOLD_SECONDS)
    take!(ready)
    close(timer)
end

function evidenceframe!(state, label="")
    JuliaForever5.terminalframe!(state.terminal, state.model)
    recorder = state.terminal.recorder
    bytes = length(take!(state.sink))
    push!(state.steps, (; label, recording=basename(recorder.filename), frame=length(recorder.timestamps), seconds=last(recorder.timestamps), width=recorder.width, height=recorder.height, selected=string(state.model.selected), status=state.model.views[state.model.selected].status, panels=string.(collect(keys(state.model.ui.panels))), bytes))
    isempty(label) || evidencehold!()
end

function evidencekey!(state, event; label="")
    Tachikoma.update!(state.model, event)
    evidenceframe!(state, label)
end

function evidencetype!(state, text)
    foreach(character -> evidencekey!(state, Tachikoma.KeyEvent(character)), text)
    evidenceframe!(state, "typed-$(state.model.selected)-" * strip(replace(lowercase(text), r"[^a-z0-9]+" => "-"), '-'))
end

function evidencewait!(condition, state)
    timeout = Timer(_ -> put!(state.wakes, :timeout), 60)
    for _ in Iterators.takewhile(_ -> !condition(), Iterators.repeated(nothing))
        @assert take!(state.wakes) !== :timeout "Timed out waiting for the recorded scenario"
        Tachikoma.pre_render!(state.model)
    end
    close(timeout)
end

function evidencecheck!(state, name, passed)
    push!(state.checks, (; name, passed))
    @assert passed name
end

function evidenceprompt!(state, prompt; key=Tachikoma.KeyEvent(:enter))
    evidencetype!(state, prompt)
    evidencekey!(state, key; label="submitted-$(state.model.selected)-" * replace(lowercase(prompt), ' ' => '-'))
    evidencecheck!(state, "Immediate local echo: $prompt", occursin(prompt, join(JuliaForever5.presentedview(state.model.views[state.model.selected]).lines)))
    @assert take!(state.controls.entered) == prompt
    put!(state.controls.release, true)
end

function evidencecomplete!(state, label)
    evidencewait!(() -> state.model.views[state.model.selected].status == "Complete", state)
    evidenceframe!(state, label)
end

function evidencerecord!(state, name)
    Tachikoma.start_recording!(state.terminal.recorder, state.terminal.size.width, state.terminal.size.height; filename=joinpath(state.directory, name * ".tach"))
    state.terminal.recorder.countdown = 0
    push!(state.recordings, state.terminal.recorder)
end

function evidenceexport!(state, recorder)
    Tachikoma.stop_recording!(recorder)
    width, height, snapshots, timestamps, pixels = Tachikoma.load_tach(recorder.filename)
    @assert width == recorder.width && height == recorder.height
    @assert length(snapshots) == length(recorder.cell_snapshots)
    steps = filter(step -> step.recording == basename(recorder.filename) && !isempty(step.label), state.steps)
    selected = unique(step.frame for step in steps)
    prefix = splitext(recorder.filename)[1]
    Tachikoma.export_svg(prefix * ".svg", recorder.width, recorder.height, recorder.cell_snapshots[selected], recorder.timestamps[selected]; cell_w=10, cell_h=20)
    font = get(ENV, "JULIAFOREVER_RECORDING_FONT", first(filter(font -> !isempty(font.path), Tachikoma.discover_mono_fonts())).path)
    for step in steps
        filename = joinpath(state.directory, splitext(basename(recorder.filename))[1] * "-" * step.label * ".png")
        Tachikoma.export_apng_from_snapshots(filename, recorder.width, recorder.height, [recorder.cell_snapshots[step.frame]], [0.0]; font_path=font, cell_w=10, cell_h=20)
    end
    push!(state.exports, (; file=basename(recorder.filename), sha256=bytes2hex(open(sha256, recorder.filename)), frames=length(recorder.timestamps), seconds=last(recorder.timestamps), width=recorder.width, height=recorder.height))
end

function evidenceresize!(state)
    recorder = state.terminal.recorder
    state.terminal.recorder = Tachikoma.CastRecorder()
    JuliaForever5.terminalresize!(state.terminal, state.model, (rows=26, cols=64))
    evidencerecord!(state, "terminal-narrow")
    evidenceframe!(state, "cpu-live")
    evidencekey!(state, Tachikoma.KeyEvent('/'); label="commands")
    evidencekey!(state, Tachikoma.KeyEvent(:down); label="selection")
    evidencekey!(state, Tachikoma.KeyEvent(:backspace))
    state.terminal.recorder.active = false
    state.terminal.recorder = recorder
    JuliaForever5.terminalresize!(state.terminal, state.model, (rows=36, cols=120))
    evidenceframe!(state, "resized-wide")
end

function evidencescenario!(state)
    evidencerecord!(state, "terminal-wide")
    evidenceframe!(state, "ready")
    evidencekey!(state, Tachikoma.KeyEvent('/'); label="commands")
    evidencekey!(state, Tachikoma.KeyEvent(:down); label="menu-selection")
    evidencekey!(state, Tachikoma.KeyEvent(:enter); label="menu-accepted")
    foreach(_ -> evidencekey!(state, Tachikoma.KeyEvent(:backspace)), 1:length(state.model.input.buffer))

    evidenceprompt!(state, "Add a CPU monitor")
    evidencecomplete!(state, "cpu-installed")
    evidencewait!(() -> haskey(state.model.ui.panels, :cpu) && state.model.ui.panels.cpu.data.fraction isa Real && length(state.model.ui.panels.cpu.data.history) >= 3, state)
    evidenceframe!(state, "cpu-live")
    evidencecheck!(state, "CPU measurements came from the installed component", 0 <= state.model.ui.panels.cpu.data.fraction <= 1)
    evidenceresize!(state)

    evidenceprompt!(state, "Stream a reply")
    for (index, chunk) in enumerate(STREAM)
        @assert take!(state.controls.chunks) == chunk
        evidencewait!(() -> endswith(state.model.views[state.model.selected].streaming, chunk), state)
        evidenceframe!(state, "stream-$index")
        put!(state.controls.release, true)
    end
    evidencecomplete!(state, "stream-complete")

    evidencetype!(state, "/new review")
    evidencekey!(state, Tachikoma.KeyEvent(:enter); label="new-session")
    evidencewait!(() -> state.model.selected == :review, state)
    evidenceframe!(state, "session-review")
    evidenceprompt!(state, "Continue")
    evidencecomplete!(state, "review-response")
    evidencekey!(state, Tachikoma.KeyEvent(:tab); label="session-main")
    evidencewait!(() -> activesession(state.host).id == :main, state)
    evidencekey!(state, Tachikoma.KeyEvent(:pageup); label="scroll-history")
    evidencekey!(state, Tachikoma.KeyEvent(:end_key); label="scroll-latest")

    evidenceprompt!(state, "Replace the monitor")
    evidencecomplete!(state, "component-replaced")
    evidencecheck!(state, "Agent-defined panel replaced the sampler", state.model.ui.panels.cpu.data == "Live replacement")
    evidenceprompt!(state, "Change the presentation")
    evidencecomplete!(state, "presentation-replaced")
    evidencecheck!(state, "Agent replaced the theme", state.model.ui.theme.pink == Tachikoma.ColorRGB(0x7d, 0xff, 0xc4))
    evidenceprompt!(state, "Change the input handler")
    evidencecomplete!(state, "input-replaced")
    evidenceprompt!(state, "Continue"; key=Tachikoma.KeyEvent(:ctrl, 'j'))
    evidencecomplete!(state, "custom-key-submitted")
    evidencecheck!(state, "Replaced input handler executed", take!(state.controls.inputcalls) === :input)
    evidencecheck!(state, "Old sampler did not overwrite its replacement", state.model.ui.panels.cpu.data == "Live replacement")
    evidenceprompt!(state, "Remove the monitor")
    evidencecomplete!(state, "component-removed")
    evidencecheck!(state, "Component removal released its resource", take!(state.controls.released) === :cpu)
    evidencecheck!(state, "Component no longer appears or remains registered", isempty(state.model.ui.panels) && ((), :cpu) ∉ Components.snapshot(state.model.terminal.runtime).registered)
    evidenceprompt!(state, "Replace the provider")
    evidencecomplete!(state, "provider-replaced")
    evidencetype!(state, "Continue with the new provider")
    evidencekey!(state, Tachikoma.KeyEvent(:enter); label="new-provider-submitted")
    evidencecomplete!(state, "new-provider-response")
    evidencecheck!(state, "Conversation continued through the replacement provider", last(activesession(state.host).history).content == "Replacement provider answered.")
    state.model.presentation.isreduced = true
    evidencekey!(state, Tachikoma.KeyEvent('/'); label="reduced-motion")
    evidencecheck!(state, "Reduced motion has no feedback animation", JuliaForever5.feedbackstrength(state.model.presentation) == 0)
    history = activesession(state.host).history
    evidencecheck!(state, "All six edits executed as Julia tool calls", count(event -> event isa ToolRequests, history) == 6)
end

tomlvalue(value::NamedTuple) = Dict(string(key) => tomlvalue(item) for (key, item) in pairs(value))
tomlvalue(value::AbstractVector) = tomlvalue.(value)
tomlvalue(value) = value

directory = abspath(get(ARGS, 1, joinpath(ROOT, "evidence", "terminal")))
mkpath(directory)
state = evidencefixture(directory)
try
    evidencescenario!(state)
finally
    foreach(recorder -> evidenceexport!(state, recorder), state.recordings)
    report = (; schema=1, source=get(ENV, "GITHUB_SHA", readchomp(`git -C $ROOT rev-parse HEAD`)), dirty=!isempty(readchomp(`git -C $ROOT status --porcelain`)), julia=string(VERSION), tachikoma=string(Base.pkgversion(Tachikoma)), provider="Deterministic fixture; normal Host, tool, CodeMode and Components execution", timing="Native recorder wall-clock timestamps include scripted milestone holds; latency acceptance is measured separately through a PTY and excludes these holds", scripted_hold_seconds=RECORDING_HOLD_SECONDS, visual_review_required=true, checks=state.checks, steps=state.steps, recordings=state.exports)
    open(joinpath(directory, "recording.toml"), "w") do stream
        TOML.print(stream, tomlvalue(report))
    end
    Tachikoma.set_wake!(state.model, Returns(nothing))
    Tachikoma.cleanup!(state.model)
    close(state.host.events)
    close(state.host.runtime)
end
println("Recorded $(length(state.steps)) native frames and $(length(state.checks)) component/presentation checks in $directory")
