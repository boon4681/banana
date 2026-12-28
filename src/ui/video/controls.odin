package video

import "core:fmt"
import "core:time"
import "src:core/common"
import "src:core/events"
import "src:core/hit_test"
import "src:core/input"
import "src:core/layout"
import "src:core/node"
import "src:core/painter"
import "src:core/platform"
import "src:core/svg"
import "src:ui/box"
import "src:ui/text_node"

@(private) HIDE_AFTER :: 2500 * time.Millisecond
@(private) DOUBLE_CLICK :: 300 * time.Millisecond
@(private) FADE_IN :: 0.25
@(private) FADE_OUT :: 1.0
@(private) VOLUME_SLIDE :: 0.3
@(private) SEEK_STEP :: 5.0
@(private) VOLUME_STEP :: f32(0.1)
@(private) LARGE_FROM :: f32(1441)

@(private) TRACK_HEIGHT :: f32(4)
@(private) THUMB :: f32(12)
@(private) SLIDER_WIDTH :: f32(52)
@(private) SLIDER_PAD :: f32(16)
@(private) OVERLAY_SIZE :: f32(72)
@(private) OVERLAY_RISE :: f32(12)

@(private) ICON :: common.Color{255, 255, 255, 255}
@(private) TRACK :: common.Color{255, 255, 255, 77}
@(private) HOVER :: common.Color{32, 33, 36, 181}
@(private) BLACK :: common.Color{0, 0, 0, 255}

@(private="file")
SHADE_STOPS :: [?][2]f32{{0, 0}, {0.471, 0.45}, {0.919, 0.987}, {1, 1}}

Controls_Part :: enum {
    Root,
    Panel,
    Overlay_Play,
    Play,
    Current_Time,
    Remaining_Time,
    Timeline,
    Mute,
    Volume,
    Fullscreen,
}

Controls_Part_Style :: struct {
    hidden:     bool,
    opacity:    f32,
    color:      Color,
    background: Color,
    font_size:  f32,
}

CONTROLS_DEFAULTS :: [Controls_Part]Controls_Part_Style{
    .Root           = {opacity = 1},
    .Panel          = {opacity = 1},
    .Overlay_Play   = {opacity = 1, color = {0, 0, 0, 255}, background = {255, 255, 255, 230}},
    .Play           = {opacity = 1},
    .Current_Time   = {opacity = 1, color = {255, 255, 255, 255}, font_size = 14},
    .Remaining_Time = {opacity = 1, color = {255, 255, 255, 255}, font_size = 14},
    .Timeline       = {opacity = 1},
    .Mute           = {opacity = 1},
    .Volume         = {opacity = 1},
    .Fullscreen     = {opacity = 1},
}

@(private)
_Part :: enum {
    None,
    Video,
    Play,
    Seek,
    Mute,
    Volume,
    Fullscreen,
}

@(private)
_Icon :: enum {
    Play,
    Pause,
    Volume_Up,
    Volume_Off,
    Fullscreen,
    Fullscreen_Exit,
    Overlay_Play,
}

@(private="file")
ICON_SOURCES := [_Icon]string{
    .Play            = #load("icons/play_arrow.svg", string),
    .Pause           = #load("icons/pause.svg", string),
    .Volume_Up       = #load("icons/volume_up.svg", string),
    .Volume_Off      = #load("icons/volume_off.svg", string),
    .Fullscreen      = #load("icons/fullscreen.svg", string),
    .Fullscreen_Exit = #load("icons/fullscreen_exit.svg", string),
    .Overlay_Play    = #load("icons/play_arrow.svg", string),
}

@(private)
_Sizing :: struct {
    button:       f32,
    icon:         f32,
    row:          f32,
    pad_left:     f32,
    pad_right:    f32,
    timeline_pad: f32,
    timeline_gap: f32,
    shade:        f32,
    hover:        f32,
    slider_pad:   f32,
    pill_width:   f32,
    pill_right:   f32,
}

@(private="file")
SIZING_SMALL :: _Sizing{
    button = 48, icon = 20, row = 48, pad_left = 0, pad_right = 0,
    timeline_pad = 16, timeline_gap = 20, shade = 112, hover = 36,
    slider_pad = 22, pill_width = 112, pill_right = 4,
}

@(private="file")
SIZING_LARGE :: _Sizing{
    button = 64, icon = 32, row = 64, pad_left = 32, pad_right = 16,
    timeline_pad = 32, timeline_gap = 20, shade = 222, hover = 44,
    slider_pad = 30, pill_width = 124, pill_right = 8,
}

@(private)
_Controls :: struct {
    enabled:        bool,
    fullscreen:     bool,
    stage:          ^Node,
    root:           ^Node,
    current:        ^text_node.Text_Node,
    remaining:      ^text_node.Text_Node,
    current_style:  ^node.Style,
    remaining_style: ^node.Style,
    current_text:   string,
    remaining_text: string,
    active_at:      time.Tick,
    clicked_at:     time.Tick,
    stepped_at:     time.Tick,
    pointer_in:     bool,
    visible:        bool,
    fade:           f32,
    volume_open:    f32,
    hover:          _Part,
    drag:           _Part,
    cursor_hidden:  bool,
    icons:          [_Icon]svg.Document,
    icon_cache:     [_Icon]svg.Cache,
}

@(private)
_Bar :: struct {
    size:       _Sizing,
    shade:      common.Rect,
    play:       common.Rect,
    current:    common.Rect,
    remaining:  common.Rect,
    volume_box: common.Rect,
    mute:       common.Rect,
    volume:     common.Rect,
    fullscreen: common.Rect,
    timeline:   common.Rect,
    seek:       common.Rect,
}

@(private)
_controls_init :: proc(n: ^Video_Node) {
    n.focusable = true
    n->on(events.MOUSE_MOVE_EVENT, _on_move)
    n->on(events.MOUSE_DOWN_EVENT, _on_down)
    n->on(events.MOUSE_UP_EVENT, _on_up)
    n->on(events.MOUSE_LEAVE_EVENT, _on_leave)
    n->on(events.KEY_DOWN_EVENT, _on_key)
}

@(private)
_controls_free :: proc(n: ^Video_Node) {
    c := &_data(n).controls
    _leave_fullscreen(n)
    if c.current != nil {
        _free_label(c.current, c.current_style)
        _free_label(c.remaining, c.remaining_style)
        c.current, c.remaining = nil, nil
        c.current_style, c.remaining_style = nil, nil
        for &cache in c.icon_cache do svg.cache_destroy(&cache)
        for &doc in c.icons do svg.destroy(&doc)
    }
    delete(c.current_text)
    delete(c.remaining_text)
}

@(private="file")
_free_label :: proc(label: ^text_node.Text_Node, style: ^node.Style) {
    label.parent = nil
    label._internal_style = nil
    label->free()
    free(style)
}

@(private="file")
_new_label :: proc(n: ^Video_Node) -> (^text_node.Text_Node, ^node.Style) {
    label := text_node.New("")
    label.parent = n
    style := new(node.Style)
    label._internal_style = style
    return label, style
}

@(private)
_set_controls :: proc(n: ^Video_Node, enabled: bool) {
    c := &_data(n).controls
    if c.enabled == enabled do return
    c.enabled = enabled
    if enabled && c.current == nil {
        c.current, c.current_style = _new_label(n)
        c.remaining, c.remaining_style = _new_label(n)
        for source, which in ICON_SOURCES {
            c.icons[which], _ = svg.parse(source)
        }
    }
    c.active_at = time.tick_now()
    c.stepped_at = c.active_at
    n->damage()
}

@(private)
_controls_process :: proc(n: ^Video_Node) {
    d := _data(n)
    c := &d.controls
    if c.fullscreen && !platform.is_fullscreen(d.window) do _leave_fullscreen(n)
    if !c.enabled do return

    now := time.tick_now()
    step := f32(time.duration_seconds(time.tick_diff(c.stepped_at, now)))
    c.stepped_at = now

    visible := _controls_wanted(d)
    if visible != c.visible {
        c.visible = visible
        _damage(n)
    }
    _hide_cursor(n, !visible && !d.paused && c.pointer_in)

    fade := _approach(c.fade, 1 if visible else 0, step / (FADE_IN if visible else FADE_OUT))
    open := c.hover == .Mute || c.hover == .Volume || c.drag == .Volume
    volume_open := _approach(c.volume_open, 1 if open else 0, step / VOLUME_SLIDE)
    if fade != c.fade || volume_open != c.volume_open {
        c.fade = fade
        c.volume_open = volume_open
        _damage(n)
    }

    current := _clock(_current_time(n))
    remaining := fmt.aprintf("/ %s", _clock(d.info.duration, context.temp_allocator))
    changed := _replace_text(&c.current_text, current, c.current)
    changed |= _replace_text(&c.remaining_text, remaining, c.remaining)
    if changed && c.fade > 0 do _damage(n)
}

@(private="file")
_replace_text :: proc(held: ^string, text: string, label: ^text_node.Text_Node) -> bool {
    if text == held^ {
        delete(text)
        return false
    }
    delete(held^)
    held^ = text
    label->set_text(text)
    return true
}

@(private="file")
_approach :: proc(value, target, amount: f32) -> f32 {
    if value < target do return min(value + amount, target)
    return max(value - amount, target)
}

@(private="file")
_hide_cursor :: proc(n: ^Video_Node, hidden: bool) {
    c := &_data(n).controls
    if c.cursor_hidden == hidden do return
    c.cursor_hidden = hidden
    styles := [2]^node.Style{n->style(), (cast(^box.Box)c.stage)->style() if c.stage != nil else nil}
    for s in styles {
        if s == nil do continue
        if hidden {
            s->set_cursor(.None)
        } else {
            s->clear_inline(.Cursor)
        }
    }
}

@(private="file")
_controls_wanted :: proc(d: ^_Video_Data) -> bool {
    c := &d.controls
    if d.paused || c.drag != .None do return true
    if c.hover != .None && c.hover != .Video do return true
    return c.pointer_in && time.tick_since(c.active_at) < HIDE_AFTER
}

@(private="file")
_clock :: proc(seconds: f64, allocator := context.allocator) -> string {
    total := int(max(seconds, 0))
    h, m, s := total / 3600, (total / 60) % 60, total % 60
    if h > 0 do return fmt.aprintf("%d:%02d:%02d", h, m, s, allocator = allocator)
    return fmt.aprintf("%d:%02d", m, s, allocator = allocator)
}

@(private="file")
_part_style :: proc(n: ^Video_Node, part: Controls_Part) -> Controls_Part_Style {
    return (cast(^Video_Style)n._internal_style).controls[part]
}

@(private="file")
_shown :: proc(n: ^Video_Node, part: Controls_Part) -> bool {
    return !_part_style(n, part).hidden
}

@(private="file")
_label_width :: proc(label: ^text_node.Text_Node) -> f32 {
    if label == nil do return 0
    w, _ := label.measure(auto_cast label, 0, .Undefined, 0, .Undefined)
    return w
}

@(private)
_bar_layout :: proc(n: ^Video_Node, r: common.Rect) -> _Bar {
    c := &_data(n).controls
    b: _Bar
    b.size = SIZING_LARGE if r.w >= LARGE_FROM else SIZING_SMALL
    s := b.size
    bottom := r.y + r.h
    shade := min(s.shade, r.h)
    b.shade = {r.x, bottom - shade, r.w, shade}

    track_y := bottom - s.timeline_gap - TRACK_HEIGHT
    b.timeline = {r.x + s.timeline_pad, track_y, max(r.w - s.timeline_pad * 2, 0), TRACK_HEIGHT}
    b.seek = {b.timeline.x - THUMB * 0.5, track_y - 10, b.timeline.w + THUMB, TRACK_HEIGHT + 20}

    row := track_y - s.row
    x := r.x + s.pad_left
    if _shown(n, .Play) {
        b.play = {x, row, s.button, s.button}
        x += s.button
    }
    if _shown(n, .Current_Time) {
        w := _label_width(c.current)
        b.current = {x, row, w, s.row}
        x += w
    }
    if _shown(n, .Remaining_Time) {
        x += 4
        b.remaining = {x, row, _label_width(c.remaining), s.row}
    }

    right := r.x + r.w - s.pad_right
    if _shown(n, .Fullscreen) {
        b.fullscreen = {right - s.button, row, s.button, s.button}
        right -= s.button
    }
    if _shown(n, .Mute) || _shown(n, .Volume) {
        slider := (SLIDER_WIDTH + SLIDER_PAD) * c.volume_open if _shown(n, .Volume) else 0
        mute := s.button if _shown(n, .Mute) else 0
        width := mute + slider
        b.volume_box = {right - width, row, width, s.row}
        b.mute = {right - mute, row, mute, s.button}
        b.volume = {b.mute.x - SLIDER_WIDTH * c.volume_open, row, SLIDER_WIDTH * c.volume_open, s.row}
    }
    return b
}

@(private="file")
_part_at :: proc(n: ^Video_Node, b: _Bar, r: common.Rect, x, y: f32) -> _Part {
    if !_inside(r, x, y) do return .None
    switch {
    case _inside(b.play, x, y):       return .Play
    case _inside(b.mute, x, y):       return .Mute
    case _inside(b.volume_box, x, y): return .Volume
    case _inside(b.fullscreen, x, y): return .Fullscreen
    case _shown(n, .Timeline) && _inside(b.seek, x, y): return .Seek
    }
    return .Video
}

@(private="file")
_inside :: proc(r: common.Rect, x, y: f32) -> bool {
    return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
}

@(private="file")
_controls_on :: proc(n: ^Video_Node) -> bool {
    return _data(n).controls.enabled && _shown(n, .Root)
}

@(private="file")
_target :: proc(s: ^events.Event_Signal) -> (n: ^Video_Node, r: common.Rect, x, y: f32) {
    owner := cast(^Node)s.current_target
    n = cast(^Video_Node)owner
    if owner.data != nil && _is_stage(owner) do n = cast(^Video_Node)owner.data
    e := cast(^events.Mouse_Data)s.data
    x, y = hit_test.to_local(owner, e.x, e.y)
    return n, owner.rect, x, y
}

@(private="file")
_is_stage :: proc(owner: ^Node) -> bool {
    return owner.draw == transmute(proc(self: ^Node))_draw_stage
}

@(private="file")
_on_move :: proc(s: ^events.Event_Signal) {
    n, r, x, y := _target(s)
    d := _data(n)
    c := &d.controls
    if !_controls_on(n) do return
    c.pointer_in = true
    c.active_at = time.tick_now()
    b := _bar_layout(n, r)
    switch c.drag {
    case .Seek:
        _seek_to(n, b.timeline, x)
    case .Volume:
        _volume_to(n, {b.volume.x, b.volume.y, SLIDER_WIDTH, b.volume.h}, x)
    case .None, .Video, .Play, .Mute, .Fullscreen:
    }
    hover := _part_at(n, b, r, x, y) if c.visible || c.drag != .None else .Video
    if hover != c.hover || !c.visible {
        c.hover = hover
        c.visible = true
        _damage(n)
    }
}

@(private="file")
_on_leave :: proc(s: ^events.Event_Signal) {
    n, _, _, _ := _target(s)
    c := &_data(n).controls
    if !c.enabled || c.drag != .None do return
    c.pointer_in = false
    c.hover = .None
    _damage(n)
}

@(private="file")
_on_down :: proc(s: ^events.Event_Signal) {
    n, r, x, y := _target(s)
    d := _data(n)
    c := &d.controls
    e := cast(^events.Mouse_Data)s.data
    if !_controls_on(n) || e.button != 0 do return
    c.active_at = time.tick_now()
    b := _bar_layout(n, r)
    part := _part_at(n, b, r, x, y) if c.visible else .Video
    switch part {
    case .None:
        return
    case .Video:
        now := time.tick_now()
        if time.tick_diff(c.clicked_at, now) < DOUBLE_CLICK {
            c.clicked_at = {}
            _toggle_play(n)
            _toggle_fullscreen(n)
        } else {
            c.clicked_at = now
            _toggle_play(n)
        }
    case .Play:
        _toggle_play(n)
    case .Mute:
        _set_muted(n, !d.muted)
    case .Fullscreen:
        _toggle_fullscreen(n)
    case .Seek:
        c.drag = .Seek
        input.capture_pointer(auto_cast s.current_target)
        _seek_to(n, b.timeline, x)
    case .Volume:
        if x < b.volume.x || x >= b.volume.x + b.volume.w do return
        c.drag = .Volume
        input.capture_pointer(auto_cast s.current_target)
        _volume_to(n, {b.volume.x, b.volume.y, SLIDER_WIDTH, b.volume.h}, x)
    }
    input.focus_node(cast(^Node)s.current_target, false)
    events.prevent_default(s)
    _damage(n)
}

@(private="file")
_on_up :: proc(s: ^events.Event_Signal) {
    n, _, _, _ := _target(s)
    c := &_data(n).controls
    if c.drag == .None do return
    c.drag = .None
    input.release_pointer()
    _damage(n)
}

@(private="file")
_on_key :: proc(s: ^events.Event_Signal) {
    if s.cancelled do return
    owner := cast(^Node)s.current_target
    n := cast(^Video_Node)owner
    if _is_stage(owner) do n = cast(^Video_Node)owner.data
    d := _data(n)
    if !_controls_on(n) do return
    e := cast(^events.Key_Data)s.data
    #partial switch e.code {
    case .Space, .K:
        _toggle_play(n)
    case .Left:
        _seek(n, max(_current_time(n) - SEEK_STEP, 0))
    case .Right:
        _seek(n, min(_current_time(n) + SEEK_STEP, d.info.duration))
    case .Up:
        _set_volume(n, d.volume + VOLUME_STEP)
    case .Down:
        _set_volume(n, d.volume - VOLUME_STEP)
    case .M:
        _set_muted(n, !d.muted)
    case .F:
        _toggle_fullscreen(n)
    case .Escape:
        if !d.controls.fullscreen do return
        _leave_fullscreen(n)
    case:
        return
    }
    d.controls.active_at = time.tick_now()
    events.prevent_default(s)
    _damage(n)
}

@(private="file")
_toggle_play :: proc(n: ^Video_Node) {
    if _data(n).paused {
        _play(n)
    } else {
        _pause(n)
    }
}

@(private="file")
_seek_to :: proc(n: ^Video_Node, track: common.Rect, x: f32) {
    d := _data(n)
    if d.info.duration <= 0 || track.w <= 0 do return
    amount := clamp((x - track.x) / track.w, 0, 1)
    _seek(n, f64(amount) * d.info.duration)
}

@(private="file")
_volume_to :: proc(n: ^Video_Node, track: common.Rect, x: f32) {
    amount := clamp((x - track.x) / max(track.w, 1), 0, 1)
    _set_volume(n, amount)
    if amount > 0 && _data(n).muted do _set_muted(n, false)
}

@(private="file")
_toggle_fullscreen :: proc(n: ^Video_Node) {
    if _data(n).controls.fullscreen {
        _leave_fullscreen(n)
    } else {
        _enter_fullscreen(n)
    }
}

@(private)
_enter_fullscreen :: proc(n: ^Video_Node) {
    d := _data(n)
    c := &d.controls
    if c.fullscreen do return
    _hide_cursor(n, false)
    w := layout.get_window(auto_cast n)
    if w == nil do return
    root := cast(^Node)n
    for root.parent != nil do root = root.parent
    stage := box.New({background = BLACK}, "video-fullscreen")
    stage->style()->
        set_position(.Absolute)->
        set_left(0)->
        set_top(0)->
        set_width(100, .Percent)->
        set_height(100, .Percent)->
        set_user_select(.None)->
        set_z_index(100000)
    stage.data = n
    stage.focusable = true
    stage.draw = transmute(proc(self: ^Node))_draw_stage
    stage->on(events.MOUSE_MOVE_EVENT, _on_move)
    stage->on(events.MOUSE_DOWN_EVENT, _on_down)
    stage->on(events.MOUSE_UP_EVENT, _on_up)
    stage->on(events.MOUSE_LEAVE_EVENT, _on_leave)
    stage->on(events.KEY_DOWN_EVENT, _on_key)
    root->add(stage)
    c.stage = stage
    c.root = root
    c.fullscreen = true
    d.window = w
    platform.set_fullscreen(w, true)
    input.focus_node(stage, false)
    n->damage()
}

@(private)
_leave_fullscreen :: proc(n: ^Video_Node) {
    d := _data(n)
    c := &d.controls
    if !c.fullscreen do return
    _hide_cursor(n, false)
    c.fullscreen = false
    stage := c.stage
    c.stage = nil
    if c.drag != .None {
        c.drag = .None
        input.release_pointer()
    }
    if platform.is_fullscreen(d.window) do platform.set_fullscreen(d.window, false)
    stage.data = nil
    c.root->remove(stage)
    if stage.awaken {
        stage->queue_free()
    } else {
        stage->free()
    }
    c.root = nil
    input.focus_node(cast(^Node)n, false)
    n->damage()
}

@(private="file")
_draw_stage :: proc(stage: ^Node) {
    if stage.data == nil do return
    n := cast(^Video_Node)stage.data
    p := painter.get()
    painter.rect(p, stage.rect, BLACK)
    _draw_media(n, stage.rect, .Contain)
    _draw_controls(n, stage.rect)
}

@(private)
_damage :: proc(n: ^Video_Node) {
    n->damage()
    c := &_data(n).controls
    if c.stage != nil do c.stage->damage()
}

@(private="file")
_alpha :: proc(color: Color, alpha: f32) -> Color {
    out := color
    out.a = u8(clamp(f32(color.a) * alpha + 0.5, 0, 255))
    return out
}

@(private)
_draw_controls :: proc(n: ^Video_Node, r: common.Rect) {
    d := _data(n)
    c := &d.controls
    if !_controls_on(n) do return
    p := painter.get()
    root := _part_style(n, .Root).opacity

    if d.paused && c.drag == .None && _shown(n, .Overlay_Play) {
        _draw_overlay_play(n, p, r, root)
    }

    panel := _part_style(n, .Panel)
    alpha := c.fade * root * panel.opacity
    if panel.hidden || alpha <= 0 do return

    b := _bar_layout(n, r)
    _draw_shade(p, b.shade, alpha)

    if _shown(n, .Play) {
        a := alpha * _part_style(n, .Play).opacity
        if c.hover == .Play do _draw_hover(p, b.play, b.size.hover, a)
        _icon(p, c, .Play if d.paused else .Pause, b.play, b.size.icon, a)
    }
    if _shown(n, .Current_Time) do _draw_label(n, c.current, c.current_style, .Current_Time, b.current, alpha)
    if _shown(n, .Remaining_Time) do _draw_label(n, c.remaining, c.remaining_style, .Remaining_Time, b.remaining, alpha)

    if b.volume_box.w > 0 {
        if c.volume_open > 0 {
            s := b.size
            width := s.hover + (s.pill_width - s.hover) * c.volume_open
            pill := common.Rect{b.volume_box.x + b.volume_box.w - s.pill_right - width, b.volume_box.y + (s.row - s.hover) * 0.5, width, s.hover}
            painter.rect(p, pill, _alpha(HOVER, alpha * c.volume_open), s.hover * 0.5)
        }
        if b.mute.w > 0 {
            a := alpha * _part_style(n, .Mute).opacity
            _icon(p, c, .Volume_Off if d.muted || d.volume <= 0 else .Volume_Up, b.mute, b.size.icon, a)
        }
        if b.volume.w > 1 {
            a := alpha * _part_style(n, .Volume).opacity * c.volume_open
            line := common.Rect{b.volume.x, b.volume.y + (b.volume.h - TRACK_HEIGHT) * 0.5, b.volume.w, TRACK_HEIGHT}
            _draw_slider(p, line, 0 if d.muted else d.volume, c.hover == .Volume || c.drag == .Volume, a)
        }
    }

    if _shown(n, .Fullscreen) {
        a := alpha * _part_style(n, .Fullscreen).opacity
        if c.hover == .Fullscreen do _draw_hover(p, b.fullscreen, b.size.hover, a)
        _icon(p, c, .Fullscreen_Exit if c.fullscreen else .Fullscreen, b.fullscreen, b.size.icon, a)
    }

    if _shown(n, .Timeline) {
        a := alpha * _part_style(n, .Timeline).opacity
        amount := f32(_current_time(n) / d.info.duration) if d.info.duration > 0 else 0
        _draw_slider(p, b.timeline, amount, c.hover == .Seek || c.drag == .Seek, a)
    }
}

@(private="file")
_draw_label :: proc(n: ^Video_Node, label: ^text_node.Text_Node, style: ^node.Style, part: Controls_Part, r: common.Rect, alpha: f32) {
    if label == nil do return
    ps := _part_style(n, part)
    style.text.color = _alpha(ps.color, alpha * ps.opacity)
    style.text.font_size = ps.font_size
    label.rect = r
    _, h := label.measure(auto_cast label, 0, .Undefined, 0, .Undefined)
    label.rect.y = r.y + (r.h - h) * 0.5
    label.rect.h = h
    label.draw(cast(^Node)label)
}

@(private="file")
_draw_shade :: proc(p: painter.Painter, r: common.Rect, alpha: f32) {
    stops: [len(SHADE_STOPS)]common.Gradient_Stop
    for stop, i in SHADE_STOPS {
        stops[i] = {color = {0, 0, 0, stop.y}, position = stop.x}
    }
    painter.gradient(p, r, r, {}, {kind = .Linear, angle = 180, stops = stops[:]}, alpha)
}

@(private="file")
_draw_hover :: proc(p: painter.Painter, button: common.Rect, size: f32, alpha: f32) {
    circle := common.Rect{button.x + (button.w - size) * 0.5, button.y + (button.h - size) * 0.5, size, size}
    painter.rect(p, circle, _alpha(HOVER, alpha), size * 0.5)
}

@(private="file")
_draw_slider :: proc(p: painter.Painter, line: common.Rect, amount: f32, active: bool, alpha: f32) {
    painter.rect(p, line, _alpha(TRACK, alpha), TRACK_HEIGHT * 0.5)
    filled := line
    filled.w = line.w * clamp(amount, 0, 1)
    if filled.w > 0 do painter.rect(p, filled, _alpha(ICON, alpha), TRACK_HEIGHT * 0.5)
    if !active do return
    x := line.x + filled.w
    thumb := common.Rect{x - THUMB * 0.5, line.y + TRACK_HEIGHT * 0.5 - THUMB * 0.5, THUMB, THUMB}
    painter.rect(p, thumb, _alpha(ICON, alpha), THUMB * 0.5)
}

@(private="file")
_draw_overlay_play :: proc(n: ^Video_Node, p: painter.Painter, r: common.Rect, root: f32) {
    if r.w < OVERLAY_SIZE || r.h < OVERLAY_SIZE + OVERLAY_RISE * 2 do return
    ps := _part_style(n, .Overlay_Play)
    alpha := root * ps.opacity
    circle := common.Rect{
        r.x + (r.w - OVERLAY_SIZE) * 0.5,
        r.y + (r.h - OVERLAY_SIZE) * 0.5 - OVERLAY_RISE,
        OVERLAY_SIZE,
        OVERLAY_SIZE,
    }
    painter.rect(p, circle, _alpha(ps.background, alpha), OVERLAY_SIZE * 0.5)
    c := &_data(n).controls
    _icon(p, c, .Overlay_Play, circle, OVERLAY_SIZE * 0.5, alpha, ps.color)
}

@(private="file")
_icon :: proc(p: painter.Painter, c: ^_Controls, which: _Icon, r: common.Rect, size: f32, alpha: f32, color := ICON) {
    if alpha <= 0 do return
    dst := common.Rect{r.x + (r.w - size) * 0.5, r.y + (r.h - size) * 0.5, size, size}
    svg.draw_cached(&c.icons[which], p, &c.icon_cache[which], dst, true, _alpha(color, alpha))
}

@(private)
_draw_media :: proc(n: ^Video_Node, r: common.Rect, fit: Fit) {
    d := _data(n)
    poster := _show_poster(d)
    if !poster && !_has_frame(d) do return
    iw, ih: f32
    if poster {
        iw, ih = f32(d.poster.w), f32(d.poster.h)
    } else {
        iw, ih = f32(d.info.width), f32(d.info.height)
    }
    st := cast(^Video_Style)n._internal_style
    dst := _fit_rect(r, iw, ih, fit)
    p := painter.get()
    crop := dst.w > r.w + 0.5 || dst.h > r.h + 0.5
    if crop do painter.push_clip(p, r, .Scissor)
    switch {
    case poster:
        painter.image(p, d.poster, dst, st.tint)
    case d.frame != nil:
        painter.image(p, d.frame, dst, st.tint)
    case:
        painter.video(p, d.shown.luma, d.shown.chroma, dst, st.tint, u32(d.info.color_matrix))
    }
    if crop do painter.pop_clip(p)
}

@(private)
_is_fullscreen :: proc(n: ^Video_Node) -> bool {
    return _data(n).controls.fullscreen
}
