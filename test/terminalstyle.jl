using Test
import Tachikoma

@testset "Neon presentation retains text, focus, and small layouts" begin
    theme = JuliaForever5.TerminalTheme()
    session = Session(:style, (UserMessage("Inspect the worker"), FinalResponse("Worker ready")))
    model = TerminalModel(Returns(nothing), session; threaded=false)
    for (width, height) in ((120, 36), (80, 24), (40, 12), (20, 8))
        backend = terminalbuffer(model; width, height)
        @test Tachikoma.find_text(backend, "Message") !== nothing
        @test Tachikoma.find_text(backend, "Ready") !== nothing
        @test any(cell -> cell.style.fg == theme.pink, backend.buf.content)
        @test any(cell -> cell.style.bg == theme.cyan, backend.buf.content)
    end
    backend = terminalbuffer(model; width=100, height=28)
    @test Tachikoma.find_text(backend, "Inspect the worker") !== nothing
    @test Tachikoma.find_text(backend, "Worker ready") !== nothing
    close(model.terminal)
end

@testset "Transcript reflow is cached and preserves graphemes" begin
    theme = JuliaForever5.TerminalTheme()
    presentation = JuliaForever5.TerminalPresentation()
    snapshot = terminalview(Session(:cached, (UserMessage("Unicode e\u0301界"), FinalResponse("Retained history"))))
    content = JuliaForever5.transcriptcontent!(presentation, snapshot, 60, theme)
    committed = presentation.cache[:cached].committed
    @test JuliaForever5.transcriptcontent!(presentation, snapshot, 60, theme) === content
    streaming = merge(snapshot, (; streaming="New delta"))
    JuliaForever5.transcriptcontent!(presentation, streaming, 60, theme)
    @test presentation.cache[:cached].committed === committed
    JuliaForever5.transcriptcontent!(presentation, streaming, 30, theme)
    @test presentation.cache[:cached].committed !== committed
    @test JuliaForever5.wrapterminal("e\u0301界a", 3) == ["e\u0301界", "a"]
    @test JuliaForever5.wrapterminal("immutable samples", 12) == ["immutable ", "samples"]
    @test JuliaForever5.wrapterminal("", 3) == [""]
end

@testset "Command selection and bounded feedback" begin
    model = TerminalModel(Returns(nothing), Session(:menu); threaded=false)
    presentation = JuliaForever5.TerminalPresentation(isreduced=false)
    Tachikoma.set_text!(model.input, "/")
    commands = JuliaForever5.terminalmenu(model, presentation)
    @test length(commands) > 5
    @test JuliaForever5.selectedcommand(model, presentation) == first(commands)
    JuliaForever5.movemenu!(model, presentation, -1)
    @test JuliaForever5.selectedcommand(model, presentation) == last(commands)
    JuliaForever5.movemenu!(model, presentation, 1)
    @test JuliaForever5.selectedcommand(model, presentation) == first(commands)
    for (width, height) in ((100, 30), (40, 12))
        backend = terminalbuffer(model; width, height)
        @test Tachikoma.find_text(backend, "Commands") !== nothing
        @test Tachikoma.find_text(backend, first(commands)) !== nothing
        @test Tachikoma.find_text(backend, "Ready") !== nothing
    end
    JuliaForever5.feedback!(presentation, :submit; now=UInt64(10))
    @test JuliaForever5.feedbackstrength(presentation, UInt64(10)) == 1
    @test JuliaForever5.feedbackstrength(presentation, UInt64(60_000_010)) == 0.25
    @test JuliaForever5.feedbackstrength(presentation, UInt64(120_000_010)) == 0
    presentation.isreduced = true
    @test JuliaForever5.feedbackstrength(presentation, UInt64(10)) == 0
    close(model.terminal)
end

@testset "Component panels use the live renderer in wide and narrow terminals" begin
    calls = Tuple{Int,Int}[]
    panel = (; id=:proof, height=4, data="Live panel", render=(data, area, buffer, theme) -> begin
        push!(calls, (area.width, area.height))
        Tachikoma.render(Tachikoma.Paragraph(data; style=Tachikoma.Style(fg=theme.cyan)), area, buffer)
    end)
    model = TerminalModel(Returns(nothing), Session(:panels); threaded=false)
    for (width, height) in ((120, 36), (80, 24))
        backend = Tachikoma.TestBackend(width, height)
        frame = Tachikoma.Frame(backend.buf, Tachikoma.Rect(1, 1, width, height), Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
        JuliaForever5.terminalrender(model, frame, JuliaForever5.TerminalPresentation(), JuliaForever5.TerminalTheme(), (panel,))
        @test Tachikoma.find_text(backend, "Live panel") !== nothing
    end
    @test calls == [(32, 4), (78, 4)]
    close(model.terminal)
end

@testset "Long conversations preserve Unicode, compaction and scroll position" begin
    events = Event[UserMessage("Opening café e\u0301界")]
    for index in 2:96
        push!(events, isodd(index) ? UserMessage("Question $index") : FinalResponse("Answer $index"))
    end
    append!(events, (ContextChanged("Summary café e\u0301界"), ToolRequests((ToolCall(:probe, :measure, (; label="測定")),); content="Inspect counters"), ToolsCompleted((ToolResult(:probe, "測定 42"),)), FinalResponse("Latest completion café e\u0301界")))
    session = Session(:longunicode, Tuple(events))
    snapshot = terminalview(session)
    @test length(session.history) == 100
    @test snapshot.lines isa Vector{String}
    @test typeof(snapshot) === typeof(terminalview(Session(:empty)))
    @test "Opening café e\u0301界" in snapshot.lines
    @test "Latest completion café e\u0301界" in snapshot.lines
    @test occursin("Summary café e\u0301界", join(snapshot.lines, '\n'))
    @test "probe = 測定 42" in snapshot.lines

    model = TerminalModel(Returns(nothing), snapshot; threaded=false)
    tail = terminalbuffer(model; width=80, height=24)
    @test Tachikoma.find_text(tail, "Latest completion") !== nothing
    @test Tachikoma.find_text(tail, "probe =") !== nothing
    @test model.panes[:longunicode].following
    Tachikoma.update!(model, Tachikoma.KeyEvent(:home))
    firstpage = terminalbuffer(model; width=80, height=24)
    @test Tachikoma.find_text(firstpage, "Opening café") !== nothing
    @test !model.panes[:longunicode].following
    Tachikoma.update!(model, Tachikoma.KeyEvent(:end_key))
    @test Tachikoma.find_text(terminalbuffer(model; width=80, height=24), "Latest completion") !== nothing

    continued = appendhistory(compact(session, "Retain the result λ"), (UserMessage("Continue after compaction"), FinalResponse("Post-compaction reply")))
    put!(model.inbox, Notice(:longunicode, :continuation, :finished, continued))
    Tachikoma.pre_render!(model)
    @test typeof(model.views[:longunicode]) === typeof(snapshot)
    @test Tachikoma.find_text(terminalbuffer(model; width=80, height=24), "Post-compaction reply") !== nothing
    @test continued.history[1:100] === session.history
    @test length(session.history) == 100
    close(model.terminal)
end
