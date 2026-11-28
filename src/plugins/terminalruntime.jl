struct TerminalWake
    channel::Channel{Nothing}
    pending::Threads.Atomic{Bool}
    active::Threads.Atomic{Bool}
end

TerminalWake() = TerminalWake(Channel{Nothing}(Inf), Threads.Atomic{Bool}(false), Threads.Atomic{Bool}(true))

function terminalwake!(wake::TerminalWake)
    wake.active[] && !Threads.atomic_cas!(wake.pending, false, true) && put!(wake.channel, nothing)
    nothing
end

function terminalwait!(wake::TerminalWake)
    take!(wake.channel)
    wake.pending[] = false
end

struct TerminalInputEnd end

terminalavailable(source::IO, wake) = wake.active[] && !eof(source)

function terminalavailable(source::Base.LibuvStream, wake)
    Base.start_reading(source)
    lock(source.cond) do
        for _ in Iterators.takewhile(_ -> wake.active[] && isopen(source) && source.status != Base.StatusEOF && bytesavailable(source) == 0, Iterators.repeated(nothing))
            wait(source.cond)
        end
        wake.active[] && bytesavailable(source) > 0
    end
end

terminalstop!(source::IO) = nothing
terminalstop!(source::Base.LibuvStream) = lock(() -> notify(source.cond), source.cond)

function terminalread!(events, source, wake)
    for _ in Iterators.takewhile(_ -> terminalavailable(source, wake), Iterators.repeated(source))
        event = Tachikoma._read_next_event()
        event === nothing || put!(events, event)
        terminalwake!(wake)
    end
    put!(events, TerminalInputEnd())
    terminalwake!(wake)
end

terminalsource(input::IO, io) = (; stream=input, owned=false)
terminalsource(::Nothing, io::IO) = (; stream=something(Tachikoma.INPUT_IO[], IOBuffer()), owned=false)
terminalsource(::Nothing, ::Nothing) = terminalsource(Val(Sys.iswindows()))
terminalsource(::Val{true}) = (; stream=stdin, owned=false)
terminalsource(::Val{false}) = (; stream=Base.TTY(RawFD(ccall(:dup, Cint, (Cint,), Cint(0)))), owned=true)

mutable struct TerminalMotion
    timer::Union{Nothing,Timer}
    acted::UInt64
end

TerminalMotion() = TerminalMotion(nothing, UInt64(0))
terminalclose!(::Nothing) = nothing
terminalclose!(timer::Timer) = close(timer)

struct TerminalResize
    handle::Ptr{Cvoid}
    condition::Base.AsyncCondition
end

function terminalresized(handle::Ptr{Cvoid}, signal::Cint)
    condition = ccall(:uv_handle_get_data, Ptr{Cvoid}, (Ptr{Cvoid},), handle)
    ccall(:uv_async_send, Cint, (Ptr{Cvoid},), condition)
    nothing
end

terminalresizefree(handle::Ptr{Cvoid}) = Libc.free(handle)
terminalresizewatch(wake, ::Val{false}) = nothing

function terminalresizewatch(wake, ::Val{true})
    condition = Base.AsyncCondition(_ -> terminalwake!(wake))
    handle = Libc.malloc(Base._sizeof_uv_signal)
    Base.iolock_begin()
    try
        Base.uv_error("uv_signal_init", ccall(:uv_signal_init, Cint, (Ptr{Cvoid}, Ptr{Cvoid}), Base.eventloop(), handle))
        ccall(:uv_handle_set_data, Cvoid, (Ptr{Cvoid}, Ptr{Cvoid}), handle, condition.handle)
        Base.uv_error("uv_signal_start", ccall(:uv_signal_start, Cint, (Ptr{Cvoid}, Ptr{Cvoid}, Cint), handle, @cfunction(terminalresized, Cvoid, (Ptr{Cvoid}, Cint)), Cint(28)))
    finally
        Base.iolock_end()
    end
    TerminalResize(handle, condition)
end

function terminalclose!(watcher::TerminalResize)
    Base.iolock_begin()
    try
        ccall(:uv_signal_stop, Cint, (Ptr{Cvoid},), watcher.handle)
        ccall(:uv_close, Cvoid, (Ptr{Cvoid}, Ptr{Cvoid}), watcher.handle, @cfunction(terminalresizefree, Cvoid, (Ptr{Cvoid},)))
    finally
        Base.iolock_end()
    end
    close(watcher.condition)
end

function terminalresize!(terminal, model, size)
    Tachikoma.set_size!(terminal, size)
    Base.invokelatest(lock(callback -> callback[], model.wake))
end

function terminalmotion!(motion, presentation, wake)
    if presentation.acted != motion.acted
        terminalclose!(motion.timer)
        motion.acted = presentation.acted
        motion.timer = presentation.isreduced ? nothing : Timer(_ -> terminalwake!(wake), 0.016; interval=0.016)
    end
    if time_ns() - presentation.acted >= 120_000_000
        terminalclose!(motion.timer)
        motion.timer = nothing
    end
end

"Render, diff and flush one frame. The callback runs after native `SYNC_END` is flushed."
function terminalframe!(terminal, model; started=time_ns(), on_frame=Returns(nothing))
    Tachikoma.pre_render!(model)
    Tachikoma.draw!(terminal) do frame
        Tachikoma.view(model, frame)
    end
    Tachikoma.post_render!(model)
    on_frame((; frame=terminal.frame_count, elapsed_ns=time_ns() - started))
end

terminalevent!(terminal, model, event, default_bindings, recordings) = Tachikoma.update!(model, event)
terminalevent!(terminal, model, ::TerminalInputEnd, default_bindings, recordings) = model.quit = true

const TERMINALKEYS = Dict((:ctrl, 'r') => :record, (:ctrl_c, '\0') => :quit)

function terminalevent!(terminal, model, event::Tachikoma.KeyEvent, default_bindings::Bool, recordings)
    event.action == Tachikoma.key_release && !Tachikoma.handle_all_key_actions(model) && return nothing
    action = default_bindings ? get(TERMINALKEYS, (event.key, event.char), :model) : :model
    terminalevent!(terminal, model, event, Val(action), recordings)
end

terminalevent!(terminal, model, event, ::Val{:model}, recordings) = Tachikoma.update!(model, event)
terminalevent!(terminal, model, event, ::Val{:quit}, recordings) = model.quit = true
terminalevent!(terminal, model, event, ::Val{:record}, recordings) = terminalrecord!(terminal, Val(terminal.recorder.active), recordings)

function terminalrecord!(terminal, ::Val{false}, recordings)
    Tachikoma.start_recording!(terminal.recorder, terminal.size.width, terminal.size.height)
    terminal.recorder.countdown = 0
end

function terminalrecord!(terminal, ::Val{true}, recordings)
    terminal.recorder.active = false
    snapshot = Tachikoma.snapshot_recording(terminal.recorder)
    push!(recordings, Threads.@spawn Tachikoma.write_tach(snapshot.filename, snapshot.width, snapshot.height, snapshot.cell_snapshots, snapshot.timestamps, snapshot.pixel_snapshots))
end

"""
    terminalapp(model; io=nothing, input=nothing, tty_size=nothing, on_frame=Returns(nothing), ...)

Run the native Tachikoma renderer when input or component output arrives. A
blocking channel replaces fixed frame pacing; feedback alone schedules a timer,
which stops after 120 ms. `io`/`input`/`tty_size` support a finite, headless
compilation workload. `on_frame` measures through output flush, not display paint.
Ctrl+R starts/stops native `.tach` capture; saving runs on a worker thread.
The native Windows console uses Tachikoma's own console loop; its fixed frame
pacing is not qualified by the POSIX latency gate. Embedded inputs use this
event-driven loop on every platform.
"""
function terminalapp(model::TerminalModel; io=nothing, input=nothing, tty_out=nothing, tty_size=nothing, on_terminal=nothing, on_frame=Returns(nothing), on_stdout=nothing, on_stderr=nothing, default_bindings=true)
    Sys.iswindows() && io === nothing && input === nothing && tty_out === nothing && return Tachikoma.app(model; tty_size, on_terminal, on_stdout, on_stderr, default_bindings)
    previous = Tachikoma.INPUT_IO[]
    source = terminalsource(input, io)
    Tachikoma.INPUT_IO[] = source.stream
    wake = TerminalWake()
    events = Channel{Union{Tachikoma.Event,TerminalInputEnd}}(Inf)
    motion = TerminalMotion()
    resizewatcher = terminalresizewatch(wake, Val(io === nothing && !Sys.iswindows()))
    recordings = Task[]
    reader = Ref{Union{Nothing,Task}}(nothing)
    readerinput = Ref{IO}(source.stream)
    Tachikoma.set_wake!(model, () -> terminalwake!(wake))
    try
        Tachikoma.with_terminal(; io, tty_out, tty_size, on_stdout, on_stderr) do terminal
            on_terminal === nothing || on_terminal(terminal)
            Tachikoma.init!(model, terminal)
            terminalframe!(terminal, model; on_frame)
            readerinput[] = Tachikoma._input_io()
            reader[] = Threads.@spawn :interactive terminalread!(events, readerinput[], wake)
            for _ in Iterators.takewhile(_ -> !Tachikoma.should_quit(model), Iterators.repeated(nothing))
                terminalwait!(wake)
                started = time_ns()
                for inbox in Iterators.takewhile(isready, Iterators.repeated(events))
                    terminalevent!(terminal, model, take!(inbox), default_bindings, recordings)
                end
                terminalframe!(terminal, model; started, on_frame)
                terminalmotion!(motion, model.presentation, wake)
            end
            terminal.recorder.active && terminalrecord!(terminal, Val(true), recordings)
        end
    finally
        wake.active[] = false
        terminalclose!(motion.timer)
        terminalclose!(resizewatcher)
        Tachikoma.set_wake!(model, Returns(nothing))
        terminalstop!(readerinput[])
        source.owned && close(source.stream)
        reader[] !== nothing && wait(reader[])
        wait.(recordings)
        Tachikoma.INPUT_IO[] = previous
        Tachikoma.cleanup!(model)
    end
    nothing
end
