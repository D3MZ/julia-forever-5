using Test
import Tachikoma

@testset "Terminal wake signals coalesce without blocking producers" begin
    wake = JuliaForever5.TerminalWake()
    producers = [Threads.@spawn JuliaForever5.terminalwake!(wake) for _ in 1:128]
    wait.(producers)
    @test isready(wake.channel)
    JuliaForever5.terminalwait!(wake)
    @test !isready(wake.channel)
    JuliaForever5.terminalwake!(wake)
    JuliaForever5.terminalwait!(wake)
    @test !wake.pending[]
    wake.active[] = false
    JuliaForever5.terminalwake!(wake)
    @test !isready(wake.channel)
end

@testset "Event-driven terminal flushes input and stays idle" begin
    input = Base.BufferStream()
    output = IOBuffer()
    frames = Channel{NamedTuple}(Inf)
    submitted = String[]
    model = TerminalModel(text -> (push!(submitted, text); nothing), Session(:latency))
    model.presentation.isreduced = true
    previous = Tachikoma.INPUT_IO[]
    terminal = Channel{Tachikoma.Terminal}(1)
    onframe = frame -> put!(frames, merge(frame, (; bytes=String(take!(output)))))
    task = Threads.@spawn JuliaForever5.terminalapp(model; io=output, input, tty_size=(rows=24, cols=80), on_frame=onframe, on_terminal=value -> put!(terminal, value))
    live = take!(terminal)
    initial = take!(frames)
    @test endswith(initial.bytes, Tachikoma.SYNC_END)
    @test occursin("Message", initial.bytes)
    sleep(0.04)
    @test !isready(frames)
    write(input, "x")
    flush(input)
    typed = take!(frames)
    @test endswith(typed.bytes, Tachikoma.SYNC_END)
    @test occursin("x", typed.bytes)
    @test typed.elapsed_ns > 0
    @test Tachikoma.text(model.input) == "x"
    JuliaForever5.terminalresize!(live, model, (; rows=16, cols=50))
    resized = take!(frames)
    @test live.size == Tachikoma.Rect(1, 1, 50, 16)
    @test occursin(Tachikoma.CLEAR_SCREEN, resized.bytes)
    write(input, "\r")
    flush(input)
    sent = take!(frames)
    @test endswith(sent.bytes, Tachikoma.SYNC_END)
    @test isempty(Tachikoma.text(model.input))
    close(input)
    wait(task)
    @test "x" in submitted
    @test last(submitted) == "/quit"
    @test istaskdone(model.worker)
    @test Tachikoma.INPUT_IO[] === previous
end

@testset "Finite compilation workload and release events" begin
    output = IOBuffer()
    model = TerminalModel(Returns(nothing), Session(:finite))
    model.presentation.isreduced = true
    JuliaForever5.terminalapp(model; io=output, input=IOBuffer("/\e[B\e[A\t\r"), tty_size=(rows=24, cols=80))
    @test count(Tachikoma.SYNC_END, String(take!(output))) >= 2
    @test istaskdone(model.worker)
    model = TerminalModel(Returns(nothing), Session(:release); threaded=false)
    Tachikoma.set_text!(model.input, "retain")
    terminal = Tachikoma.Terminal(; io=IOBuffer(), size=(rows=24, cols=80), external_size=true)
    JuliaForever5.terminalevent!(terminal, model, Tachikoma.KeyEvent(:enter, Tachikoma.key_release), true, Task[])
    @test Tachikoma.text(model.input) == "retain"
    close(model.terminal)
end

@testset "Quitting releases a waiting reader and preserves caller input" begin
    input = Base.BufferStream()
    frames = Channel{NamedTuple}(Inf)
    model = TerminalModel(Returns(nothing), Session(:owned))
    task = Threads.@spawn JuliaForever5.terminalapp(model; io=IOBuffer(), input, tty_size=(rows=16, cols=50), on_frame=frame -> put!(frames, frame))
    take!(frames)
    write(input, '\x03')
    flush(input)
    wait(task)
    @test isopen(input)
    @test istaskdone(model.worker)
    close(input)
end

@testset "SIGWINCH wakes the terminal without polling" begin
    if !Sys.iswindows()
        wake = JuliaForever5.TerminalWake()
        watcher = JuliaForever5.terminalresizewatch(wake, Val(true))
        @test ccall(:kill, Cint, (Cint, Cint), getpid(), 28) == 0
        JuliaForever5.terminalwait!(wake)
        @test !wake.pending[]
        JuliaForever5.terminalclose!(watcher)
        @test !isopen(watcher.condition)
    end
end
