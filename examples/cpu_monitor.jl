using JuliaForever5, Components

# Start normally, then ask the configured agent to add a CPU monitor.
# The agent's Julia tool receives the same host, runtime and terminal objects.
terminal = TerminalControl()
host = Host(AgentSpec(); terminal)
launchterminal(host, activesession(host); terminal, events=host.events)

# The generated tool operation can be:
# register!(terminal, cpucomponent(terminal))
# New panels use Component + Service + TerminalPanel with their own render/data.
# replace!(terminal, component) swaps a panel and releases its old resources.
# unregister!(terminal, :cpu) removes the panel and stops its sampling task.
