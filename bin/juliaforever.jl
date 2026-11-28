using JuliaForever5

agent = AgentSpec()
terminal = TerminalControl()
host = Host(agent; terminal)
bindings = agent.plugins.keybindings(agent.settings.keys)
agent.plugins.terminal(host, activesession(host); bindings, events=host.events, terminal)
