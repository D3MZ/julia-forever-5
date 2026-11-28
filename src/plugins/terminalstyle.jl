Base.@kwdef struct TerminalTheme
    background::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0x0b, 0x0b, 0x14)
    surface::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0x19, 0x16, 0x27)
    text::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0xe7, 0xe3, 0xf4)
    muted::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0x99, 0x92, 0xad)
    border::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0x40, 0x39, 0x56)
    pink::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0xff, 0x5f, 0xd2)
    cyan::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0x53, 0xe2, 0xe8)
    violet::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0xb4, 0x8c, 0xff)
    success::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0xb4, 0xed, 0x8b)
    warning::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0xff, 0xd4, 0x79)
    error::Tachikoma.AbstractColor = Tachikoma.ColorRGB(0xff, 0x6b, 0x8b)
end

Base.@kwdef mutable struct TerminalPresentation
    cache::Dict{Symbol,NamedTuple} = Dict{Symbol,NamedTuple}()
    menu::Int = 1
    action::Symbol = :ready
    acted::UInt64 = 0
    isreduced::Bool = get(ENV, "JULIAFOREVER_REDUCED_MOTION", "0") == "1"
end

terminalmenu(model, presentation) = commandcompletions(Tachikoma.text(model.input))
movemenu!(model, presentation, shift) = presentation.menu = mod1(presentation.menu + shift, length(terminalmenu(model, presentation)))
feedbackstrength(presentation, now=time_ns()) = !presentation.isreduced * (1 - clamp((now - presentation.acted) / 120_000_000, 0, 1))^2

function selectedcommand(model, presentation)
    commands = terminalmenu(model, presentation)
    commands[mod1(presentation.menu, length(commands))]
end

function feedback!(presentation, action; now=time_ns())
    presentation.action = action
    presentation.acted = now
end

const COMMANDDETAILS = Dict("/new" => "Start session", "/switch" => "Select session", "/fork" => "Branch history", "/resume" => "Restore session", "/model" => "Choose model", "/skills" => "Select skills", "/agents" => "Running agents", "/cancel" => "Stop run", "/compact" => "Compact context", "/settings" => "Configuration", "/help" => "Commands", "/quit" => "Exit")
const STATUSCOLORS = Dict("Ready" => :cyan, "Scheduled" => :violet, "Queued" => :violet, "Running" => :violet, "Streaming" => :cyan, "Complete" => :success)

# Tachikoma's paragraph layout preserves graphemes and splits overlong words.
wrapterminal(text, width) = map(line -> join(first.(line)), Tachikoma._layout_lines([Tachikoma.Span(text)], width, Tachikoma.word_wrap))

function transcriptlines(lines, width, theme)
    roles = (; You=theme.cyan, Assistant=theme.pink)
    mapreduce(vcat, enumerate(lines); init=Vector{Tachikoma.Span}[]) do (index, line)
        islabel = mod1(index, 3) == 1
        color = islabel ? get(roles, Symbol(line), theme.violet) : theme.text
        style = Tachikoma.Style(fg=color, bg=theme.background, bold=islabel)
        [Tachikoma.Span[Tachikoma.Span(text, style)] for part in split(line, '\n') for text in wrapterminal(part, width)]
    end
end

function transcriptcontent!(presentation, snapshot, width, theme)
    previous = get(presentation.cache, snapshot.session, nothing)
    if previous === nothing || previous.lines !== snapshot.lines || previous.width != width || previous.theme !== theme
        committed = transcriptlines(snapshot.lines, width, theme)
        previous = (; lines=snapshot.lines, streaming=nothing, width, theme, committed, content=committed)
    end
    if previous.streaming !== snapshot.streaming
        streaming = [Tachikoma.Span[Tachikoma.Span(line, Tachikoma.Style(fg=theme.text, bg=theme.background))] for part in split(snapshot.streaming, '\n') for line in wrapterminal(part, width)]
        previous = merge(previous, (; streaming=snapshot.streaming, content=vcat(previous.committed, streaming)))
    end
    presentation.cache[snapshot.session] = previous
    previous.content
end

function terminalheader!(model, area, buffer, theme)
    name = Tachikoma.Span(" Julia Forever ", Tachikoma.Style(fg=theme.pink, bg=theme.background, bold=true))
    count = Tachikoma.Span("sessions $(length(model.views)) ", Tachikoma.Style(fg=theme.muted, bg=theme.background))
    Tachikoma.render(Tachikoma.StatusBar(left=[name], right=[count], style=Tachikoma.Style(bg=theme.background)), area, buffer)
    tabs = [Tachikoma.Span(" $(id) ", Tachikoma.Style(fg=id == model.selected ? theme.background : theme.muted, bg=id == model.selected ? theme.cyan : theme.background, bold=id == model.selected)) for id in sort(collect(keys(model.views)))]
    Tachikoma.render(Tachikoma.Paragraph(tabs), Tachikoma.Rect(area.x + 1, area.y + 1, max(0, area.width - 2), max(0, area.height - 1)), buffer)
end

function terminaltranscript!(model, area, buffer, presentation, theme)
    pane = transcriptpane(model)
    pane.block = nothing
    pane.word_wrap = false
    pane.scrollbar_style = Tachikoma.Style(fg=theme.border, bg=theme.background)
    pane.scrollbar_thumb_style = Tachikoma.Style(fg=theme.violet, bg=theme.background)
    content = transcriptcontent!(presentation, presentedview(model.views[model.selected]), max(1, area.width - 1), theme)
    Tachikoma.set_content!(pane, content)
    Tachikoma.render(pane, area, buffer)
end

function terminalcommands!(model, area, buffer, presentation, theme)
    commands = terminalmenu(model, presentation)
    interior = Tachikoma.render(Tachikoma.Block(title=Tachikoma.truncate_to_width("Commands", max(0, area.width - 6)), title_style=Tachikoma.Style(fg=theme.violet, bg=theme.background, bold=true), border_style=Tachikoma.Style(fg=theme.border, bg=theme.background)), area, buffer)
    selected = mod1(presentation.menu, max(1, length(commands)))
    start = clamp(selected - interior.height + 1, 1, max(1, length(commands) - interior.height + 1))
    for (row, index) in enumerate(start:min(length(commands), start + interior.height - 1))
        isselected = index == selected
        background = isselected ? theme.surface : theme.background
        foreground = isselected ? theme.pink : theme.text
        prefix = isselected ? "> " : "  "
        item = commands[index]
        style = Tachikoma.Style(fg=foreground, bg=background, bold=isselected)
        description = Tachikoma.Span(" $(get(COMMANDDETAILS, item, "")) ", Tachikoma.Style(fg=theme.muted, bg=background))
        Tachikoma.render(Tachikoma.StatusBar(; left=[Tachikoma.Span(prefix * item, style)], right=[description], style), Tachikoma.Rect(interior.x, interior.y + row - 1, interior.width, 1), buffer)
    end
end

function terminalcomposer!(model, area, buffer, presentation, theme)
    strength = Float64(feedbackstrength(presentation))
    accent = Tachikoma.color_lerp(Tachikoma.to_rgb(theme.pink), Tachikoma.to_rgb(theme.cyan), strength)
    title = Tachikoma.truncate_to_width("Message", max(0, area.width - 6))
    interior = Tachikoma.render(Tachikoma.Block(; title, title_style=Tachikoma.Style(fg=accent, bg=theme.background, bold=true), border_style=Tachikoma.Style(fg=accent, bg=theme.background)), area, buffer)
    model.input.style = Tachikoma.Style(fg=theme.text, bg=theme.background)
    model.input.label_style = Tachikoma.Style(fg=theme.cyan, bg=theme.background, bold=true)
    model.input.cursor_style = Tachikoma.Style(fg=theme.background, bg=theme.cyan)
    model.input.tick = nothing
    if isempty(model.input.buffer)
        Tachikoma.set_string!(buffer, interior.x + textwidth(model.input.label), interior.y, " Message or /command", Tachikoma.Style(fg=theme.muted, bg=theme.background); max_x=Tachikoma.right(interior))
    end
    Tachikoma.render(model.input, interior, buffer)
end

function terminalstatus!(model, area, buffer, theme)
    snapshot = model.views[model.selected]
    color = getproperty(theme, get(STATUSCOLORS, snapshot.status, :warning))
    left = [Tachikoma.Span(" $(snapshot.status) ", Tachikoma.Style(fg=color, bg=theme.background, bold=true)), Tachikoma.Span(snapshot.usage, Tachikoma.Style(fg=theme.muted, bg=theme.background))]
    bindings = area.width >= 100 ? model.ui.bindings : filter(pair -> last(pair) === :submit, model.ui.bindings)
    hints = "/ commands  " * bindinghints(bindings) * " "
    Tachikoma.render(Tachikoma.StatusBar(; left, right=[Tachikoma.Span(hints, Tachikoma.Style(fg=theme.muted, bg=theme.background))], style=Tachikoma.Style(bg=theme.background)), area, buffer)
end

function terminalpanels!(panels, area, buffer, theme)
    rectangles = Tachikoma.split_layout(Tachikoma.Layout(Tachikoma.Vertical, [Tachikoma.Fixed(panel.height) for panel in panels]), area)
    for (panel, rectangle) in zip(panels, rectangles)
        Base.invokelatest(panel.render, panel.data, rectangle, buffer, theme)
    end
end

function terminalrender(model, frame, presentation, theme, panels=())
    fill!(frame.buffer.content, Tachikoma.Cell(' ', Tachikoma.Style(fg=theme.text, bg=theme.background)))
    commands = terminalmenu(model, presentation)
    menuheight = min(length(commands) + 2, 7, max(0, frame.area.height - 8)) * !isempty(commands)
    rows = Tachikoma.split_layout(Tachikoma.Layout(Tachikoma.Vertical, [Tachikoma.Fixed(2), Tachikoma.Fill(), Tachikoma.Fixed(menuheight), Tachikoma.Fixed(3), Tachikoma.Fixed(1)]), frame.area)
    terminalheader!(model, rows[1], frame.buffer, theme)
    body = Tachikoma.margin(rows[2]; left=1, right=1, top=1)
    iswide = body.width >= 102
    extent = iswide ? 32 * !isempty(panels) : min(sum(panel.height for panel in panels; init=0), body.height ÷ 2)
    regions = Tachikoma.split_layout(Tachikoma.Layout(iswide ? Tachikoma.Horizontal : Tachikoma.Vertical, [Tachikoma.Fill(), Tachikoma.Fixed(extent)]), body)
    terminaltranscript!(model, regions[1], frame.buffer, presentation, theme)
    terminalpanels!(panels, regions[2], frame.buffer, theme)
    isempty(commands) || terminalcommands!(model, rows[3], frame.buffer, presentation, theme)
    terminalcomposer!(model, rows[4], frame.buffer, presentation, theme)
    terminalstatus!(model, rows[5], frame.buffer, theme)
end
