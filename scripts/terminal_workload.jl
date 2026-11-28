using JuliaForever5, Components
import Tachikoma

function terminalworkload()
    terminal = TerminalControl()
    agent = AgentSpec(; plugins=merge(baseplugins(), (; provider=(request, emit) -> FinalResponse("Compiled response"), journal=MemoryJournal(), logging=Returns(nothing))), settings=merge(defaultsettings(), (; authentication=Authentication(protocol=:none))))
    host = Host(agent; terminal)
    model = TerminalModel(host, activesession(host); terminal, events=host.events)
    output = IOBuffer()
    native = Tachikoma.Terminal(; io=output, size=(rows=36, cols=120), external_size=true)
    draw() = (Tachikoma.pre_render!(model); Tachikoma.draw!(frame -> Tachikoma.view(model, frame), native); truncate(output, 0); seekstart(output))
    draw()
    for event in (Tachikoma.KeyEvent('x'), Tachikoma.KeyEvent(:backspace), Tachikoma.KeyEvent('/'), Tachikoma.KeyEvent(:down), Tachikoma.KeyEvent(:up), Tachikoma.KeyEvent(:enter), Tachikoma.KeyEvent(:backspace))
        Tachikoma.update!(model, event)
        draw()
    end
    for index in 1:8
        Tachikoma.set_text!(model.input, "Prompt $index")
        Tachikoma.update!(model, Tachikoma.KeyEvent(:enter))
        draw()
        reply = take!(model.replies)
        put!(model.replies, reply)
        wait(reply.value)
        draw()
    end
    Components.register!(terminal, cpucomponent(terminal; interval=0.01))
    measured = first(Iterators.filter(value -> value isa TerminalPanel && value.data.fraction isa Real, terminal.updates))
    JuliaForever5.terminalpublish!(terminal, measured)
    draw()
    Components.unregister!(terminal, :cpu)
    draw()
    for event in (Tachikoma.KeyEvent(:pageup), Tachikoma.KeyEvent(:end_key), Tachikoma.KeyEvent(:tab), Tachikoma.KeyEvent(:backtab), Tachikoma.KeyEvent(:ctrl, 'x'))
        Tachikoma.update!(model, event)
        draw()
    end
    Tachikoma.cleanup!(model)
    close(host.events)
    close(host.runtime)

    # Exercise the production channel scheduler and native terminal teardown.
    control = TerminalControl()
    apphost = Host(agent; terminal=control)
    appmodel = TerminalModel(apphost, activesession(apphost); terminal=control, events=apphost.events)
    JuliaForever5.terminalapp(appmodel; io=IOBuffer(), input=IOBuffer("z\x7f/\e[B\e[A\e[27u"), tty_size=(rows=36, cols=120))
    close(apphost.events)
    close(apphost.runtime)
end

terminalworkload()
