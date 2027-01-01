package inspector

import "core:fmt"
import "core:strings"
import "core:time"
import "src:core/common"
import "src:core/painter"
import "src:core/svg"
import "src:core/telemetry"

BAR_H          :: f32(36)
BANNER_H       :: f32(30)
TOOL_SIZE      :: f32(24)
TOOL_ICON      :: f32(14)
METER_W        :: f32(72)
SWITCH_W       :: f32(26)
SWITCH_H       :: f32(14)
SETTINGS_W     :: f32(318)
SHEET_W        :: f32(600)
SHEET_ROW      :: f32(25)
CAP_H          :: f32(18)
TIP_DELAY      :: f32(0.35)
COST_FRAMES    :: 600

C_BANNER_TEXT  :: Color{246, 199, 194, 255}
C_SWITCH_OFF   :: Color{95, 99, 104, 255}
C_CAP          :: Color{58, 60, 64, 255}
C_CAP_EDGE     :: Color{95, 99, 104, 255}
C_SHADE        :: Color{0, 0, 0, 130}
C_SHEET_EDGE   :: Color{75, 78, 82, 255}

Tool :: enum u8 {
    None,
    Record,
    Clear,
    Unlimit,
    Follow,
    Whole,
    Settings,
    Keys,
    Close,
    Limit,
    Memory_Lane,
    Hide_Inspector,
    With_Engine,
}

Tool_Hit :: struct {
    rect: common.Rect,
    tool: Tool,
}

Tool_Popup :: enum u8 {
    None,
    Settings,
    Keys,
}

Tool_Tip :: struct {
    text: string,
    key:  string,
}

TOOL_TIPS := [Tool]Tool_Tip{
    .None           = {},
    .Record         = {"Record or stop", "Space"},
    .Clear          = {"Clear the recording", ""},
    .Unlimit        = {},
    .Follow         = {"Keep the newest frame in view", "End"},
    .Whole          = {"Show the whole recording", "Home"},
    .Settings       = {"Settings", ""},
    .Keys           = {"Keyboard shortcuts", "?"},
    .Close          = {},
    .Limit          = {},
    .Memory_Lane    = {},
    .Hide_Inspector = {},
    .With_Engine    = {},
}

Icon_Art :: struct {
    doc:   svg.Document,
    cache: svg.Cache,
    ready: bool,
}

Tools :: struct {
    hits:       [dynamic]Tool_Hit,
    popup_hits: [dynamic]Tool_Hit,
    art:        [Icon_Kind]Icon_Art,
    popup:      Tool_Popup,
    bar:        common.Rect,
    hover:      Tool_Hit,
    hover_time: f32,
    mouse:      [2]f32,
    scale:      f32,
    small:      ^Text_Batch,
    body:       ^Text_Batch,
    title:      ^Text_Batch,
}

Bar_State :: struct {
    info:   telemetry.Capture_Info,
    count:  int,
    follow: bool,
}

Setting :: struct {
    group: string,
    title: string,
    note:  string,
    tool:  Tool,
    on:    bool,
}

Key_Row :: struct {
    does: string,
    caps: [2]string,
}

Key_Group :: struct {
    title: string,
    rows:  []Key_Row,
}

tools_init :: proc(t: ^Tools, small, body, title: ^Text_Batch) {
    t.small = small
    t.body = body
    t.title = title
    t.scale = 1
}

tools_destroy :: proc(t: ^Tools) {
    for &art in t.art {
        if art.ready {
            svg.cache_destroy(&art.cache)
            svg.destroy(&art.doc)
        }
    }
    delete(t.hits)
    delete(t.popup_hits)
    t^ = {}
}

tools_sync :: proc(t: ^Tools, mouse: [2]f32, scale, dt: f32) {
    t.mouse = mouse
    t.scale = scale
    hover := Tool_Hit{}
    if t.popup == .None {
        hover, _ = tool_at(t.hits[:], mouse.x, mouse.y)
    }
    if hover.tool != t.hover.tool {
        t.hover_time = 0
    } else {
        t.hover_time += dt
    }
    t.hover = hover
}

tool_at :: proc(hits: []Tool_Hit, x, y: f32) -> (Tool_Hit, bool) {
    for h in hits {
        if common.rect_intersect(h.rect, x, y) {
            return h, true
        }
    }
    return {}, false
}

tool_rect :: proc(hits: []Tool_Hit, tool: Tool) -> (common.Rect, bool) {
    for h in hits {
        if h.tool == tool {
            return h.rect, true
        }
    }
    return {}, false
}

tools_toggle :: proc(t: ^Tools, popup: Tool_Popup) {
    t.popup = .None if t.popup == popup else popup
}

icon_paint :: proc(t: ^Tools, p: painter.Painter, kind: Icon_Kind, r: common.Rect, color: Color) {
    art := &t.art[kind]
    if !art.ready {
        art.doc, _ = svg.parse(ICON_SVG[kind])
        art.ready = true
    }
    svg.draw_cached(&art.doc, p, &art.cache, r, true, color)
}

@(private)
_text_y :: proc(b: ^Text_Batch, cy: f32) -> f32 {
    return cy - b.size * 0.62
}

text_strong :: proc(b: ^Text_Batch, x, y: f32, s: string, color: Color, scale: f32) {
    text_draw(b, x, y, s, color, scale)
    text_draw(b, x + 0.45, y, s, color, scale)
}

text_wrap :: proc(b: ^Text_Batch, s: string, room: f32) -> []string {
    lines := make([dynamic]string, 0, 4, context.temp_allocator)
    rest := s
    for len(rest) > 0 {
        cut := len(rest)
        for cut > 0 && text_width(b, rest[:cut]) > room {
            next := strings.last_index_byte(rest[:cut], ' ')
            if next <= 0 {
                break
            }
            cut = next
        }
        append(&lines, rest[:cut])
        rest = strings.trim_left_space(rest[cut:])
    }
    return lines[:]
}

@(private = "file")
_tool_hot :: proc(t: ^Tools, r: common.Rect) -> bool {
    return t.popup == .None && common.rect_intersect(r, t.mouse.x, t.mouse.y)
}

@(private = "file")
_icon_button :: proc(t: ^Tools, p: painter.Painter, x, cy: f32, kind: Icon_Kind, tool: Tool, active := false, enabled := true) {
    r := common.Rect{x, cy - TOOL_SIZE * 0.5, TOOL_SIZE, TOOL_SIZE}
    hot := enabled && _tool_hot(t, r)
    ink := TEXT if hot else TEXT_DIM
    if active {
        painter.rect(p, r, ROW_SELECT, RADIUS_MD)
        ink = ACCENT
    } else if hot {
        painter.rect(p, r, BTN_HOVER, RADIUS_MD)
    } else if !enabled {
        ink = C_SWITCH_OFF
    }
    pad := (TOOL_SIZE - TOOL_ICON) * 0.5
    icon_paint(t, p, kind, {r.x + pad, r.y + pad, TOOL_ICON, TOOL_ICON}, ink)
    if enabled {
        append(&t.hits, Tool_Hit{rect = r, tool = tool})
    }
}

@(private = "file")
_split :: proc(p: painter.Painter, x, cy: f32) {
    painter.rect(p, {x, cy - 8, 1, 16}, LINE)
}

@(private = "file")
_banner_button :: proc(t: ^Tools, p: painter.Painter, right, cy: f32, caption: string, tool: Tool) -> f32 {
    b := t.body
    w := text_width(b, caption) + 18
    r := common.Rect{right - w, cy - 11, w, 22}
    painter.rect(p, r, REC_EDGE if _tool_hot(t, r) else REC_BG, RADIUS_MD)
    painter.border(p, r, REC_EDGE, 1, RADIUS_MD)
    text_draw(b, r.x + 9, _text_y(b, cy), caption, TEXT, t.scale)
    append(&t.hits, Tool_Hit{rect = r, tool = tool})
    return w
}

recording_ns :: proc(count: int) -> f64 {
    if count == 0 {
        return 0
    }
    first, last := telemetry.frame_at(0), telemetry.frame_at(count - 1)
    return f64(time.tick_diff(first.start, last.start)) + f64(last.total)
}

inspector_cost_ms :: proc(count: int) -> f64 {
    if count == 0 {
        return 0
    }
    from := max(0, count - COST_FRAMES)
    sum := 0.0
    for i in from ..< count {
        sum += f64(telemetry.frame_at(i).zones[.Inspector].ns)
    }
    return sum / f64(count - from) / 1e6
}

tools_bar_height :: proc(info: telemetry.Capture_Info) -> f32 {
    return BAR_H + (BANNER_H if info.limit_hit else 0)
}

tools_bar_paint :: proc(t: ^Tools, r: common.Rect, s: Bar_State) {
    p := painter.get()
    b := t.body
    clear(&t.hits)
    t.bar = {r.x, r.y, r.w, BAR_H}
    painter.rect(p, t.bar, PANEL)
    painter.rect(p, {r.x, r.y + BAR_H - 1, r.w, 1}, LINE)
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    cy := r.y + (BAR_H - 1) * 0.5
    ty := _text_y(b, cy)

    caption := "Stop" if s.info.capturing else "Record"
    x := r.x + 8
    button := common.Rect{x, cy - TOOL_SIZE * 0.5, text_width(b, caption) + 32, TOOL_SIZE}
    hot := _tool_hot(t, button)
    if s.info.capturing {
        painter.rect(p, button, REC_EDGE if hot else REC_BG, RADIUS_MD)
        painter.rect(p, {x + 8, cy - 4, 8, 8}, DANGER, 1.5)
    } else {
        painter.rect(p, button, BTN_HOVER if hot else BTN_BG, RADIUS_MD)
        painter.rect(p, {x + 8, cy - 4, 8, 8}, DANGER, 4)
    }
    text_draw(b, x + 23, ty, caption, TEXT, t.scale)
    append(&t.hits, Tool_Hit{rect = button, tool = .Record})
    x += button.w + 4
    _icon_button(t, p, x, cy, .Clear, .Clear, enabled = s.count > 0)
    x += TOOL_SIZE + 8
    _split(p, x, cy)
    x += 9

    right := r.x + r.w - 8 - TOOL_SIZE
    _icon_button(t, p, right, cy, .Keyboard, .Keys, t.popup == .Keys)
    right -= TOOL_SIZE
    _icon_button(t, p, right, cy, .Sliders, .Settings, t.popup == .Settings)
    right -= 9
    _split(p, right, cy)
    right -= 8 + TOOL_SIZE
    _icon_button(t, p, right, cy, .Fit, .Whole, enabled = s.count > 0)
    follow := common.Rect{w = text_width(b, "Follow live") + 30, h = TOOL_SIZE}
    follow.x = right - 2 - follow.w
    follow.y = cy - TOOL_SIZE * 0.5
    if _tool_hot(t, follow) {
        painter.rect(p, follow, BTN_HOVER, RADIUS_MD)
    }
    _check(p, follow.x + 6, cy - 6, ACCENT if s.follow else TEXT_DIM, s.follow)
    text_draw(b, follow.x + 24, ty, "Follow live", TEXT, t.scale)
    append(&t.hits, Tool_Hit{rect = follow, tool = .Follow})

    frames := _fmt_n(s.count)
    length := _fmt_t(recording_ns(s.count)) if s.count > 0 else "0 s"
    size := _fmt_b(f64(s.info.bytes))
    of := " of 2 GB" if s.info.limited else ""
    room := follow.x - 12 - x
    frames_w := text_width(b, frames) + text_width(b, " frames") + 14
    length_w := text_width(b, length) + 14
    size_w := text_width(b, size)
    of_w := text_width(b, of)
    if frames_w <= room {
        text_draw(b, x, ty, frames, TEXT, t.scale)
        text_draw(b, x + text_width(b, frames), ty, " frames", TEXT_DIM, t.scale)
        x += frames_w
        room -= frames_w
    }
    if length_w + size_w <= room {
        text_draw(b, x, ty, length, TEXT, t.scale)
        x += length_w
        room -= length_w
    }
    if s.info.limited && METER_W + 8 + size_w + of_w <= room {
        meter := common.Rect{x, cy - 2, METER_W, 4}
        painter.rect(p, meter, LINE, 2)
        share := min(f32(f64(s.info.bytes) / f64(telemetry.CAPTURE_LIMIT)), 1)
        if share > 0 {
            painter.rect(p, {meter.x, meter.y, max(meter.w * share, 3), meter.h}, DANGER if share > 0.9 else ACCENT, 2)
        }
        x += METER_W + 8
        room -= METER_W + 8
    }
    if size_w <= room {
        text_draw(b, x, ty, size, TEXT, t.scale)
        if size_w + of_w <= room {
            text_draw(b, x + size_w, ty, of, TEXT_DIM, t.scale)
        }
    }

    if s.info.limit_hit {
        band := common.Rect{r.x, r.y + BAR_H, r.w, BANNER_H}
        painter.rect(p, band, REC_BG)
        painter.rect(p, {band.x, band.y + band.h - 1, band.w, 1}, REC_EDGE)
        bcy := band.y + BANNER_H * 0.5
        edge := band.x + band.w - 10
        edge -= _banner_button(t, p, edge, bcy, "Clear", .Clear) + 8
        edge -= _banner_button(t, p, edge, bcy, "Remove limit", .Unlimit) + 8
        text_draw(b, band.x + 12, _text_y(b, bcy), text_fit(b, "Recording stopped at the 2 GB limit.", max(edge - band.x - 12, 0)), C_BANNER_TEXT, t.scale)
    }
    text_flush(b, p)
}

@(private)
_pop_box :: proc(p: painter.Painter, r: common.Rect, radius := RADIUS_LG) {
    painter.rect(p, {r.x - 2, r.y + 2, r.w + 4, r.h + 6}, Color{0, 0, 0, 60}, radius + 2)
    painter.rect(p, r, SURFACE_POP, radius)
    painter.border(p, r, LINE, 1, radius)
}

@(private = "file")
_switch :: proc(p: painter.Painter, x, cy: f32, on: bool) {
    r := common.Rect{x, cy - SWITCH_H * 0.5, SWITCH_W, SWITCH_H}
    painter.rect(p, r, BTN_ON if on else C_SWITCH_OFF, SWITCH_H * 0.5)
    knob := SWITCH_H - 4
    kx := r.x + r.w - knob - 2 if on else r.x + 2
    painter.rect(p, {kx, r.y + 2, knob, knob}, Color{255, 255, 255, 255}, knob * 0.5)
}

settings_paint :: proc(t: ^Tools, window: common.Rect, settings: []Setting, cost_ms: f64) {
    p := painter.get()
    b, sm := t.body, t.small
    clear(&t.popup_hits)
    PAD :: f32(15)
    FOOT :: f32(38)
    room := SETTINGS_W - PAD * 2 - SWITCH_W - 22

    height := f32(0)
    group := ""
    for s in settings {
        if s.group != group {
            group = s.group
            height += 32
        }
        height += 30 + f32(len(text_wrap(sm, s.note, room))) * 14
    }
    height += FOOT
    r := common.Rect{t.bar.x + t.bar.w - 8 - SETTINGS_W, t.bar.y + BAR_H, SETTINGS_W, height}
    r.x = max(r.x, window.x + 6)
    r.y = max(window.y + 6, min(r.y, window.y + window.h - r.h - 6))
    _pop_box(p, r, 8)

    y := r.y
    group = ""
    for s in settings {
        if s.group != group {
            if group != "" {
                painter.rect(p, {r.x, y, r.w, 1}, LINE)
            }
            group = s.group
            text_draw(sm, r.x + PAD, y + 13, group, TEXT_FAINT, t.scale)
            y += 32
        }
        lines := text_wrap(sm, s.note, room)
        row := common.Rect{r.x, y, r.w, 30 + f32(len(lines)) * 14}
        if common.rect_intersect(row, t.mouse.x, t.mouse.y) {
            painter.rect(p, {row.x + 5, row.y, row.w - 10, row.h - 4}, ROW_HOVER, RADIUS_MD)
        }
        text_draw(b, row.x + PAD, row.y + 6, s.title, TEXT, t.scale)
        for line, i in lines {
            text_draw(sm, row.x + PAD, row.y + 22 + f32(i) * 14, line, TEXT_DIM, t.scale)
        }
        _switch(p, row.x + row.w - PAD - SWITCH_W, row.y + (row.h - 4) * 0.5, s.on)
        append(&t.popup_hits, Tool_Hit{rect = row, tool = s.tool})
        y += row.h
    }
    painter.rect(p, {r.x, y, r.w, 1}, LINE)
    cy := y + FOOT * 0.5
    cost := fmt.tprintf("%.2f ms / frame", cost_ms)
    text_draw(b, r.x + PAD, _text_y(b, cy), "Inspector cost", TEXT_DIM, t.scale)
    text_draw(b, r.x + r.w - PAD - text_width(b, cost), _text_y(b, cy), cost, TEXT, t.scale)
    text_flush(b, p)
    text_flush(sm, p)
}

@(private = "file")
_cap_width :: proc(b: ^Text_Batch, cap: string) -> f32 {
    switch cap {
    case "up", "down", "left", "right":
        return 20
    }
    return max(text_width(b, cap) + 13, 20)
}

key_cap_paint :: proc(t: ^Tools, p: painter.Painter, x, cy: f32, cap: string) -> f32 {
    b := t.small
    r := common.Rect{x, cy - CAP_H * 0.5, _cap_width(b, cap), CAP_H}
    painter.rect(p, {r.x, r.y + 1, r.w, r.h}, C_CAP_EDGE, RADIUS_MD)
    painter.rect(p, r, C_CAP_EDGE, RADIUS_MD)
    painter.rect(p, {r.x + 1, r.y + 1, r.w - 2, r.h - 2}, C_CAP, RADIUS_SM)
    c := [2]f32{r.x + r.w * 0.5, cy}
    along: [2]f32
    switch cap {
    case "up":
        along = {0, -1}
    case "down":
        along = {0, 1}
    case "left":
        along = {-1, 0}
    case "right":
        along = {1, 0}
    case:
        text_draw(b, c.x - text_width(b, cap) * 0.5, _text_y(b, cy), cap, TEXT, t.scale)
        return r.w
    }
    side := [2]f32{-along.y, along.x}
    head := c + along * 3.5
    painter.line(p, c - along * 3.5, head, TEXT, 1.1)
    painter.line(p, head, head - along * 2.6 + side * 2.6, TEXT, 1.1)
    painter.line(p, head, head - along * 2.6 - side * 2.6, TEXT, 1.1)
    return r.w
}

keys_paint :: proc(t: ^Tools, window: common.Rect, columns: [2][]Key_Group) {
    p := painter.get()
    b, sm := t.body, t.small
    clear(&t.popup_hits)
    painter.rect(p, window, C_SHADE)
    PAD :: f32(21)
    HEAD :: f32(52)
    tallest := f32(0)
    for column in columns {
        h := f32(0)
        for group in column {
            h += 32 + f32(len(group.rows)) * SHEET_ROW
        }
        tallest = max(tallest, h)
    }
    w := min(SHEET_W, window.w - 24)
    h := HEAD + tallest + 14
    r := common.Rect{window.x + (window.w - w) * 0.5, max(window.y + 8, window.y + (window.h - h) * 0.42), w, h}
    _pop_box(p, r, 8)
    painter.border(p, r, C_SHEET_EDGE, 1, 8)
    append(&t.popup_hits, Tool_Hit{rect = r, tool = .None})
    text_strong(t.title, r.x + PAD, r.y + 20, "Keyboard shortcuts", TEXT, t.scale)
    close := common.Rect{r.x + r.w - PAD - TOOL_SIZE, r.y + 17, TOOL_SIZE, TOOL_SIZE}
    hot := common.rect_intersect(close, t.mouse.x, t.mouse.y)
    if hot {
        painter.rect(p, close, BTN_HOVER, RADIUS_MD)
    }
    icon_paint(t, p, .Close, {close.x + 5, close.y + 5, TOOL_ICON, TOOL_ICON}, TEXT if hot else TEXT_DIM)
    inject_at(&t.popup_hits, 0, Tool_Hit{rect = close, tool = .Close})

    column_w := (r.w - PAD * 2 - 36) * 0.5
    for column, i in columns {
        x := r.x + PAD + f32(i) * (column_w + 36)
        y := r.y + HEAD
        for group in column {
            text_draw(sm, x, y + 8, group.title, TEXT_FAINT, t.scale)
            y += 27
            for row in group.rows {
                cy := y + SHEET_ROW * 0.5
                cx := x + column_w
                #reverse for cap in row.caps {
                    if cap == "" {
                        continue
                    }
                    cx -= _cap_width(sm, cap)
                    key_cap_paint(t, p, cx, cy, cap)
                    cx -= 4
                }
                text_draw(b, x, _text_y(b, cy), text_fit(b, row.does, cx - x - 6), TEXT, t.scale)
                y += SHEET_ROW
            }
            y += 5
        }
    }
    text_flush(t.title, p)
    text_flush(b, p)
    text_flush(sm, p)
}

tools_tip_paint :: proc(t: ^Tools, window: common.Rect) {
    tip := TOOL_TIPS[t.hover.tool]
    if t.popup != .None || tip.text == "" || t.hover_time < TIP_DELAY {
        return
    }
    tooltip_paint(t, window, t.hover.rect, tip.text, tip.key)
}

tooltip_paint :: proc(t: ^Tools, window, anchor: common.Rect, caption, key: string) {
    p := painter.get()
    b := t.body
    w := text_width(b, caption) + 18
    if key != "" {
        w += _cap_width(t.small, key) + 8
    }
    x := clamp(anchor.x + (anchor.w - w) * 0.5, window.x + 4, max(window.x + window.w - w - 4, window.x + 4))
    r := common.Rect{x, anchor.y + anchor.h + 6, w, 28}
    painter.rect(p, r, SURFACE_TIP, RADIUS_LG)
    painter.border(p, r, LINE, 1, RADIUS_LG)
    cy := r.y + r.h * 0.5
    text_draw(b, r.x + 9, _text_y(b, cy), caption, TEXT, t.scale)
    if key != "" {
        key_cap_paint(t, p, r.x + r.w - 8 - _cap_width(t.small, key), cy, key)
    }
    text_flush(b, p)
    text_flush(t.small, p)
}
