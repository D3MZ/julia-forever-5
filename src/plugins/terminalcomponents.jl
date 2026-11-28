struct TerminalPanel{F,T}
    id::Symbol
    height::Int
    render::F
    data::T
end

struct TerminalRemoval
    id::Symbol
end

struct TerminalControl
    runtime::Components.Runtime
    initial::NamedTuple
    updates::Channel{Any}
    wake::Base.Lockable{Base.RefValue{Function},ReentrantLock}
    prepare::Base.Lockable{Base.RefValue{Function},ReentrantLock}
    profile::Base.Lockable{Base.RefValue{NamedTuple},ReentrantLock}
    mutations::ReentrantLock
end

terminalprofile() = (; theme=TerminalTheme(), render=terminalrender, input=terminalinput!, bindings=Dict(KEYCOMMANDS), panels=(;))
terminalprofile(terminal::TerminalControl) = lock(profile -> profile[], terminal.profile)

function TerminalControl(; profile=terminalprofile())
    runtime = Components.Runtime()
    Components.register!(runtime, components(profile)...)
    TerminalControl(runtime, profile, Channel{Any}(Inf), Base.Lockable(Ref{Function}(Returns(nothing))), Base.Lockable(Ref{Function}(Returns(nothing))), Base.Lockable(Ref{NamedTuple}(profile)), ReentrantLock())
end

function terminalpublish!(terminal::TerminalControl, update)
    lock(terminal.profile) do profile
        changed = terminalpatch(profile[], update)
        Base.invokelatest(lock(callback -> callback[], terminal.prepare), changed)
        profile[] = changed
        put!(terminal.updates, update)
    end
    Base.invokelatest(lock(callback -> callback[], terminal.wake))
    update
end

function terminalprepare(::Type{M}, profile) where M
    foreach(values(profile.panels)) do panel
        precompile(panel.render, (typeof(panel.data), Tachikoma.Rect, Tachikoma.Buffer, typeof(profile.theme)))
    end
    precompile(profile.render, (M, Tachikoma.Frame, TerminalPresentation, typeof(profile.theme), typeof(values(profile.panels))))
    precompile(profile.input, (M, Tachikoma.KeyEvent))
    precompile(profile.input, (M, Tachikoma.MouseEvent))
end

terminalpatch(profile, changes::NamedTuple) = merge(profile, changes)
terminalpatch(profile, panel::TerminalPanel) = merge(profile, (; panels=merge(profile.panels, NamedTuple{(panel.id,)}((panel,)))))
terminalpatch(profile, removal::TerminalRemoval) = merge(profile, (; panels=Base.structdiff(profile.panels, NamedTuple{(removal.id,)}((nothing,)))))
terminalpublication(name, value) = NamedTuple{(name,)}((value,))
terminalpublication(name, panel::TerminalPanel) = panel
terminalremoval(panel::TerminalPanel) = TerminalRemoval(panel.id)

function install!(terminal::TerminalControl, changes::NamedTuple)
    lock(terminal.mutations) do
        replaced = intersect(Tuple(((), name) for name in keys(changes)), Components.snapshot(terminal.runtime).registered)
        Components.reconfigure!(terminal.runtime, components(changes); remove=replaced)
        terminalpublish!(terminal, pluginvalues(terminal.runtime, keys(changes)))
    end
end

function Components.register!(terminal::TerminalControl, component::Components.Component)
    lock(terminal.mutations) do
        Components.register!(terminal.runtime, component)
        terminalpublish!(terminal, terminalpublication(component.name, terminal.runtime[Service{component.name}, component.scope].call))
    end
end

function Components.replace!(terminal::TerminalControl, component::Components.Component)
    lock(terminal.mutations) do
        Components.replace!(terminal.runtime, component)
        terminalpublish!(terminal, terminalpublication(component.name, terminal.runtime[Service{component.name}, component.scope].call))
    end
end

function Components.unregister!(terminal::TerminalControl, name::Symbol)
    lock(terminal.mutations) do
        removal = terminalremoval(terminal.runtime[Service{name}].call)
        Components.unregister!(terminal.runtime, name)
        terminalpublish!(terminal, removal)
    end
end

function Base.close(terminal::TerminalControl)
    lock(terminal.mutations) do
        close(terminal.runtime)
        close(terminal.updates)
        lock(callback -> callback[] = Returns(nothing), terminal.wake)
    end
end

const CPUTIMES = Symbol.("cpu_times!" .* ("user", "nice", "sys", "irq", "idle"))

struct CPUSample
    fraction::Union{Nothing,Float64}
    cores::Vector{Float64}
    history::Vector{Float64}
    sampled::UInt64
end

function cpucounter(info)
    times = getfield.(Ref(info), CPUTIMES)
    (; busy=sum(times[1:4]), total=sum(times))
end

cpucounters() = cpucounter.(Sys.cpu_info())
cpufraction(previous, current) = clamp((current.busy - previous.busy) / max(1, current.total - previous.total), 0.0, 1.0)

function cpusample(previous, current, history; samples=60)
    cores = map(cpufraction, previous, current)
    fraction = sum(cores) / max(1, length(cores))
    recent = [history; fraction]
    CPUSample(fraction, cores, recent[max(1, length(recent) - max(1, samples) + 1):end], time_ns())
end

function cpurender(data, area, buffer, theme)
    interior = Tachikoma.render(Tachikoma.Block(title="CPU", title_style=Tachikoma.Style(fg=theme.cyan, bg=theme.background, bold=true), border_style=Tachikoma.Style(fg=theme.border, bg=theme.background)), area, buffer)
    cpurender(data.fraction, data, interior, buffer, theme)
end

cpurender(::Nothing, data, area, buffer, theme) = Tachikoma.render(Tachikoma.Paragraph("Sampling $(length(data.cores)) cores"; style=Tachikoma.Style(fg=theme.muted, bg=theme.background)), area, buffer)

function cpurender(fraction::Real, data, area, buffer, theme)
    rows = Tachikoma.split_layout(Tachikoma.Layout(Tachikoma.Vertical, [Tachikoma.Fixed(1), Tachikoma.Fixed(1), Tachikoma.Fill()]), area)
    Tachikoma.render(Tachikoma.Paragraph("$(round(fraction * 100; digits=1))% · $(length(data.cores)) cores"; style=Tachikoma.Style(fg=theme.cyan, bg=theme.background, bold=true)), rows[1], buffer)
    Tachikoma.render(Tachikoma.Gauge(fraction; filled_style=Tachikoma.Style(fg=theme.violet, bg=theme.background), empty_style=Tachikoma.Style(fg=theme.border, bg=theme.background), label=" ", tick=nothing), rows[2], buffer)
    Tachikoma.render(Tachikoma.Sparkline(data.history; max_val=1, style=Tachikoma.Style(fg=theme.pink, bg=theme.background)), rows[3], buffer)
end

function cpucomponent(terminal::TerminalControl; interval=0.5, samples=60)
    Components.Component(:cpu; provides=(Service{:cpu},)) do
        initial = cpucounters()
        data = CPUSample(nothing, zeros(length(initial)), Float64[], time_ns())
        ticks = Channel{Bool}(Inf)
        timer = Timer(_ -> put!(ticks, true), interval; interval)
        task = Threads.@spawn begin
            previous, history = initial, Float64[]
            for _ in Iterators.takewhile(identity, ticks)
                current = cpucounters()
                measured = cpusample(previous, current, history; samples)
                terminalpublish!(terminal, TerminalPanel(:cpu, 7, cpurender, measured))
                previous, history = current, measured.history
            end
        end
        shutdown = () -> (close(timer); put!(ticks, false); wait(task))
        Service{:cpu}(TerminalPanel(:cpu, 7, cpurender, data)), shutdown
    end
end
