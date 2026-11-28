function baseplugins(; root=pwd(), directory=joinpath(root, ".juliaforever"))
    (; policy=nextactions, context, provider, authentication=authheaders, tools=toolplan, code=CodeMode(), files=FileTools(root), shell=ShellTools(root), journal=Journal(directory), logging=lognotice, skills=loadskills, spawn=spawnplan, usage, limits, configuration, keybindings, commands=command, terminal=launchterminal, web=serveweb, cli=launchcli)
end

function defaultconfiguration()
    protocol = Symbol(get(ENV, "JULIAFOREVER_PROTOCOL", "chat"))
    model = (; protocol, model=get(ENV, "JULIAFOREVER_MODEL", ""), (name => ENV[variable] for (name, variable) in (:endpoint => "JULIAFOREVER_ENDPOINT",) if haskey(ENV, variable))...)
    authentication = (; (name => ENV[variable] for (name, variable) in (:environment => "JULIAFOREVER_CREDENTIAL",) if haskey(ENV, variable))...)
    (; model, authentication, system="You are Julia Forever. Use tools for external work. Spawn independent agents with explicit context when useful. The julia tool has persistent session bindings host, runtime, and terminal. To modify the running harness use JuliaForever5 and Components: install!(host, (; provider=callback)) replaces the provider component; install!(terminal, (; theme=TerminalTheme(), render=terminalrender, input=terminalinput!)) replaces UI components. Register arbitrary live widgets with Components.register!(terminal, Component(...)) providing Service{:name} whose call is a TerminalPanel. Components.replace! and unregister! replace and remove them with lifecycle cleanup. For a CPU monitor, register!(terminal, cpucomponent(terminal)); no restart is needed. Read AGENTS.md before changing CLI/TUI code; produce Tachikoma performance and recording evidence. Keep functions small and mathematical.", tools=basetools(), skills=(roots=(), selected=()), prices=nothing, limits=(turns=Inf, tokens=Inf), options=(;), keys=())
end

defaultsettings() = settingsconfiguration(defaultconfiguration())
AgentSpec(; plugins=baseplugins(), settings=defaultsettings()) = AgentSpec(plugins, settings)

function configuredagent(path; plugins=baseplugins(), overrides=(;))
    profile = readconfig(path)
    values = plugins.configuration((defaults=defaultconfiguration(), profile, overrides))
    AgentSpec(plugins, settingsconfiguration(values))
end

function settingsconfiguration(values)
    model = modelconfiguration(values.model)
    authentication = authenticationconfiguration(values.authentication, model.protocol)
    merge(values, (; model, authentication))
end

modelconfiguration(model::Model) = model
modelconfiguration(model::NamedTuple) = Model(; merge(model, (; protocol=Symbol(get(model, :protocol, :chat))))...)
authenticationconfiguration(authentication::Authentication, protocol) = authentication
authenticationconfiguration(authentication::NamedTuple, protocol) = Authentication(; merge(authentication, (; protocol=Symbol(get(authentication, :protocol, protocol))))...)
