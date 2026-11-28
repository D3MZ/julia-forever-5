using Test, JuliaForever5, Components
import Tachikoma

@testset "Registry snapshots never mix component generations" begin
    runtime = Components.Runtime()
    names = (:first, :second, :third, :fourth)
    profile(generation) = NamedTuple{names}(ntuple(_ -> generation, length(names)))
    Components.register!(runtime, components(profile(0))...)
    ready = Base.Event()
    writer = Threads.@spawn begin
        wait(ready)
        for generation in 1:100
            Components.reconfigure!(runtime, components(profile(generation)); remove=Tuple(((), name) for name in names))
            yield()
        end
    end
    readers = [Threads.@spawn begin
        wait(ready)
        all(length(unique(values(pluginvalues(runtime, names)))) == 1 for _ in 1:200)
    end for _ in 1:4]
    notify(ready)
    @test all(fetch.(readers))
    wait(writer)
    @test pluginvalues(runtime, names) == profile(100)
    close(runtime)
end

componentreply(event::UserMessage, sources) = ToolRequests((ToolCall(gensym(:edit), :julia, (; code=sources[event.content])),))
componentreply(event::ToolsCompleted, sources) = FinalResponse(only(event.results).value)

@testset "Agent tool calls modify the live component surface" begin
    sources = Dict(
        "Add a CPU monitor" => raw"""
            using JuliaForever5, Components
            import Tachikoma
            register!(terminal, cpucomponent(terminal; interval=0.02))
            "CPU component installed"
            """,
        "Replace the CPU monitor" => raw"""
            replacement = Component(:cpu; provides=(Service{:cpu},)) do
                render = (data, area, buffer, theme) -> Tachikoma.render(Tachikoma.Paragraph(data; style=Tachikoma.Style(fg=theme.cyan)), area, buffer)
                panel = TerminalPanel(:cpu, 5, render, "Agent-defined replacement")
                Service{:cpu}(panel), () -> put!(released, :cpu)
            end
            replace!(terminal, replacement)
            "CPU component replaced"
            """,
        "Change the renderer and theme" => raw"""
            renderer = function (model, frame, presentation, theme, panels)
                terminalrender(model, frame, presentation, theme, panels)
                Tachikoma.set_string!(frame.buffer, 2, 1, "Agent owns this renderer", Tachikoma.Style(fg=theme.pink, bg=theme.background))
            end
            install!(terminal, (; render=renderer, theme=TerminalTheme(pink=Tachikoma.ColorRGB(0x7d, 0xff, 0xc4))))
            "Presentation changed"
            """,
        "Change the input handler" => raw"""
            handler = function (model, event)
                put!(inputcalls, :input)
                terminalinput!(model, event)
            end
            install!(terminal, (; input=handler, bindings=keybindings(((:ctrl, 'j') => :submit,))))
            "Input changed"
            """,
        "Remove the monitor" => raw"""
            unregister!(terminal, :cpu)
            "CPU component removed"
            """,
        "Replace the provider" => raw"""
            install!(host, (; provider=(request, emit) -> FinalResponse("Replacement provider answered")))
            "Provider installed for subsequent runs"
            """,
    )
    released, inputcalls = Channel{Symbol}(Inf), Channel{Symbol}(Inf)
    provider = (request, emit) -> componentreply(last(request.history), sources)
    agent = AgentSpec(; plugins=merge(baseplugins(), (; provider, journal=MemoryJournal(), logging=Returns(nothing))), settings=merge(defaultsettings(), (; authentication=Authentication(protocol=:none))))
    terminal = TerminalControl()
    host = Host(agent; terminal)
    bindworkspace!(agent.plugins.code, (; released, inputcalls))
    model = TerminalModel(host, activesession(host); terminal, threaded=false)
    original = hoststate(host).agent.plugins

    installed = fetch(submit(host, "Add a CPU monitor"))
    @test last(installed.history).content == "\"CPU component installed\""
    @test installed.history[2] isa ToolRequests
    @test installed.history[3] isa ToolsCompleted
    @test isempty(model.ui.panels)
    measured = first(Iterators.filter(patch -> patch isa TerminalPanel && patch.data.fraction isa Real, terminal.updates))
    @test 0 <= measured.data.fraction <= 1
    @test length(measured.data.cores) == length(Sys.cpu_info())
    @test 1 <= length(measured.data.history) <= 60
    JuliaForever5.terminalpublish!(terminal, measured)
    Tachikoma.pre_render!(model)
    @test haskey(model.ui.panels, :cpu)
    @test Tachikoma.find_text(terminalbuffer(model), "CPU") !== nothing
    @test ((), :cpu) in Components.snapshot(terminal.runtime).registered
    @test_throws MethodError unregister!(terminal, :theme)
    @test ((), :theme) in Components.snapshot(terminal.runtime).registered

    fetch(submit(host, "Replace the CPU monitor"))
    Tachikoma.pre_render!(model)
    @test model.ui.panels.cpu.data == "Agent-defined replacement"
    @test Tachikoma.find_text(terminalbuffer(model), "Agent-defined replacement") !== nothing

    before = model.ui
    fetch(submit(host, "Change the renderer and theme"))
    @test model.ui === before
    Tachikoma.pre_render!(model)
    @test model.ui.render !== before.render
    @test model.ui.theme.pink == Tachikoma.ColorRGB(0x7d, 0xff, 0xc4)
    @test model.ui.input === before.input
    @test model.ui.panels === before.panels
    @test Tachikoma.find_text(terminalbuffer(model), "Agent owns this renderer") !== nothing

    fetch(submit(host, "Change the input handler"))
    Tachikoma.pre_render!(model)
    Tachikoma.update!(model, Tachikoma.KeyEvent('x'))
    @test take!(inputcalls) === :input
    @test Tachikoma.text(model.input) == "x"
    @test keycommand(Tachikoma.KeyEvent(:ctrl, 'j'), model.ui.bindings) === :submit

    fetch(submit(host, "Remove the monitor"))
    @test take!(released) === :cpu
    Tachikoma.pre_render!(model)
    @test isempty(model.ui.panels)
    @test ((), :cpu) ∉ Components.snapshot(terminal.runtime).registered
    @test Tachikoma.find_text(terminalbuffer(model), "Agent-defined replacement") === nothing

    current = fetch(submit(host, "Replace the provider"))
    @test last(current.history).content == "\"Provider installed for subsequent runs\""
    continued = fetch(submit(host, "Continue using the modified harness"))
    @test last(continued.history).content == "Replacement provider answered"
    @test hoststate(host).agent.plugins.provider !== original.provider
    @test all(getproperty(hoststate(host).agent.plugins, name) === getproperty(original, name) for name in setdiff(keys(original), (:provider,)))
    close(terminal)
    close(host.events)
    close(host.runtime)
end

@testset "Submission work never blocks the UI or steals newer selection" begin
    entered, release = Channel{String}(1), Channel{Bool}(1)
    child = Session(:child, (FinalResponse("Child remains selected"),))
    callbacks = Dict("first" => () -> (put!(entered, "first"); take!(release); "Accepted first"), "/switch child" => Returns(child), "/quit" => Returns(Val(:quit)))
    model = TerminalModel(text -> callbacks[text](), Session(:main))
    model.views[:child] = terminalview(child)
    Tachikoma.set_text!(model.input, "first")
    Tachikoma.update!(model, Tachikoma.KeyEvent(:enter))
    @test take!(entered) == "first"
    @test Tachikoma.text(model.input) == ""
    @test model.views[:main].status == "Queued"
    @test model.views[:main].queued == ["first"]
    @test Tachikoma.find_text(terminalbuffer(model), "first") !== nothing
    Tachikoma.update!(model, Tachikoma.KeyEvent('z'))
    @test Tachikoma.text(model.input) == "z"
    Tachikoma.update!(model, Tachikoma.KeyEvent(:tab))
    @test model.selected === :child
    @test !istaskdone(model.worker)
    put!(release, true)
    firstreply, secondreply = take!(model.replies), take!(model.replies)
    put!(model.replies, firstreply)
    put!(model.replies, secondreply)
    Tachikoma.pre_render!(model)
    @test model.selected === :child
    @test model.views[:main].status == "Accepted first"
    @test Tachikoma.find_text(terminalbuffer(model), "Child remains selected") !== nothing
    Tachikoma.cleanup!(model)
    @test istaskdone(model.worker)
end

@testset "Queued prompts commit once and retain a fixed UI snapshot type" begin
    entered, release, wakes = Channel{String}(Inf), Channel{Bool}(Inf), Channel{Bool}(Inf)
    provider = (request, emit) -> (put!(entered, last(request.history).content); take!(release); FinalResponse("Reply"))
    agent = AgentSpec(; plugins=merge(baseplugins(), (; provider, journal=MemoryJournal(), logging=Returns(nothing))), settings=merge(defaultsettings(), (; authentication=Authentication(protocol=:none))))
    terminal = TerminalControl()
    host = Host(agent; terminal)
    model = TerminalModel(host, activesession(host); terminal, events=host.events)
    Tachikoma.set_wake!(model, () -> put!(wakes, true))
    before = model.views[:main]
    prompts = ["first", "second", "third"]
    for prompt in prompts
        Tachikoma.set_text!(model.input, prompt)
        Tachikoma.update!(model, Tachikoma.KeyEvent(:enter))
    end
    @test model.views[:main].queued == prompts
    @test typeof(model.views[:main]) === typeof(before)
    @test isempty(before.queued)
    replies = map(_ -> take!(model.replies), prompts)
    foreach(reply -> JuliaForever5.terminalreply!(model, reply), replies)
    for prompt in prompts
        @test take!(entered) == prompt
        put!(release, true)
    end
    fetch.(getproperty.(replies, :value))
    foreach(_ -> take!(wakes), 1:(7 * length(prompts)))
    Tachikoma.pre_render!(model)
    snapshot = model.views[:main]
    @test isempty(snapshot.queued)
    @test typeof(snapshot) === typeof(before)
    @test all(count(==(prompt), snapshot.lines) == 1 for prompt in prompts)
    @test length(activesession(host).history) == 6
    @test activesession(host).history isa Tuple
    Tachikoma.cleanup!(model)
    close(host.events)
    close(host.runtime)
end

ownershipreply(event::UserMessage) = ToolRequests((ToolCall(gensym(:scope), :julia, (; code=event.content)),))
ownershipreply(event::ToolsCompleted) = FinalResponse(only(event.results).value)
ownershiprun(host, source) = last(fetch(submit(host, source)).history).content

@testset "Host capabilities and same-name workspaces belong to their host" begin
    marker = Ref(:preserved)
    code = CodeMode(; bindings=(; marker))
    provider = (request, emit) -> ownershipreply(last(request.history))
    agent = AgentSpec(; plugins=merge(baseplugins(), (; code, provider, journal=MemoryJournal(), logging=Returns(nothing))), settings=merge(defaultsettings(), (; authentication=Authentication(protocol=:none))))
    firstcontrol, secondcontrol = TerminalControl(), TerminalControl()
    firsthost, secondhost = Host(agent; terminal=firstcontrol), Host(agent; terminal=secondcontrol)
    firstcode, secondcode = hoststate(firsthost).agent.plugins.code, hoststate(secondhost).agent.plugins.code
    @test firstcode === code
    @test secondcode !== firstcode
    @test firstcode.workspaces !== secondcode.workspaces
    @test activesession(firsthost).id === activesession(secondhost).id === :main
    @test ownershiprun(firsthost, "ownedvalue = :first; marker[]") == ":preserved"
    @test ownershiprun(secondhost, "isdefined(@__MODULE__, :ownedvalue)") == "false"
    @test ownershiprun(secondhost, "ownedvalue = :second; marker[]") == ":preserved"
    @test ownershiprun(firsthost, "ownedvalue") == ":first"
    @test ownershiprun(secondhost, "ownedvalue") == ":second"
    @test ownershiprun(firsthost, "runtime === host.runtime && terminal === host.terminal") == "true"
    @test ownershiprun(secondhost, "runtime === host.runtime && terminal === host.terminal") == "true"

    source = raw"""
        using JuliaForever5
        import Tachikoma
        current = hoststate(host).agent
        install!(host, AgentSpec(current.plugins, merge(current.settings, (; system="First host changed itself"))))
        install!(terminal, (; theme=TerminalTheme(pink=Tachikoma.ColorRGB(0x10, 0x20, 0x30))))
        :changed
        """
    @test ownershiprun(firsthost, source) == ":changed"
    @test hoststate(firsthost).agent.settings.system == "First host changed itself"
    @test hoststate(secondhost).agent.settings.system != "First host changed itself"
    @test terminalprofile(firstcontrol).theme.pink == Tachikoma.ColorRGB(0x10, 0x20, 0x30)
    @test terminalprofile(secondcontrol).theme.pink == TerminalTheme().pink

    incoming = hoststate(firsthost).agent
    effective = install!(secondhost, incoming)
    @test effective !== incoming
    @test effective === hoststate(secondhost).agent
    @test effective.plugins.code !== firstcode
    @test effective.plugins.code !== secondcode
    @test ownershiprun(secondhost, "isdefined(@__MODULE__, :ownedvalue)") == "false"
    @test ownershiprun(secondhost, "runtime === host.runtime && terminal === host.terminal && marker[] === :preserved") == "true"
    @test ownershiprun(firsthost, "ownedvalue") == ":first"

    replaced = install!(secondhost, (; code=firstcode))
    @test replaced.plugins.code !== firstcode
    @test secondhost.runtime[Service{:code}].call === replaced.plugins.code
    @test ownershiprun(secondhost, "host.terminal === terminal && marker[] === :preserved") == "true"
    replace!(secondhost.runtime, only(components((; code=firstcode))))
    resolved = install!(secondhost)
    @test resolved.plugins.code !== firstcode
    @test secondhost.runtime[Service{:code}].call === resolved.plugins.code
    @test ownershiprun(secondhost, "runtime === host.runtime && terminal === host.terminal") == "true"
    @test ownershiprun(firsthost, "ownedvalue") == ":first"
    @test install!(firsthost, hoststate(firsthost).agent) === hoststate(firsthost).agent
    close.((firstcontrol, secondcontrol, firsthost.events, secondhost.events, firsthost.runtime, secondhost.runtime))
end
