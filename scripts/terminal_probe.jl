using JuliaForever5

# Deterministic provider, normal Host → tool → CodeMode → Components path.
# A channel delay keeps inference active while input responsiveness is measured.
function probereply(event::UserMessage)
    probereply(Val(event.content == "installcpu"))
end

probereply(::Val{true}) = ToolRequests((ToolCall(:cpu, :julia, (; code="using JuliaForever5, Components; register!(terminal, cpucomponent(terminal; interval=0.02)); :installed")),))
probereply(::Val{false}) = FinalResponse("Acknowledged")
probereply(::ToolsCompleted) = FinalResponse("CPU monitor installed")

function probeprovider(request, emit)
    ready = Channel{Nothing}(1)
    timer = Timer(_ -> put!(ready, nothing), 0.03)
    take!(ready)
    close(timer)
    probereply(last(request.history))
end

terminal = TerminalControl()
agent = AgentSpec(; plugins=merge(baseplugins(), (; provider=probeprovider, journal=MemoryJournal(), logging=Returns(nothing))), settings=merge(defaultsettings(), (; authentication=Authentication(protocol=:none))))
history = Tuple(UserMessage("History row $index") for index in 1:40)
host = Host(agent; terminal, session=Session(:main, history))
submit(host, "/new worker")
submit(host, "/switch main")
model = TerminalModel(host, activesession(host); terminal, events=host.events)
model.views[:worker] = terminalview(Session(:worker, (FinalResponse("Worker session"),)))
JuliaForever5.terminalapp(model)
