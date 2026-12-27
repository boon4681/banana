package scroll

import "base:runtime"
import "core:time"
import "src:core/common"
import "src:core/events"
import "src:core/input"
import "src:core/node"
import "src:core/painter"

Node :: node.BaseNode

LINE_STEP :: f32(40)
THUMB_MIN :: f32(24)

Look :: struct {
    thumb:  common.Color,
    track:  common.Color,
    size:   f32,
    hidden: bool,
}

DEFAULT_SIZE         :: f32(10)
DEFAULT_THUMB        :: common.Color{128, 128, 128, 120}
DEFAULT_THUMB_ACTIVE :: common.Color{128, 128, 128, 200}

@(private)
Scroller :: struct {
    using port: node.Scroll_Port,
    axes:   [2]bool,
    look:   Look,
    hot:    int,
    drag:   int,
    grab:   f32,
    paging:       int,
    page_dir:     f32,
    page_started: time.Tick,
    page_last:    time.Tick,
    pointer:      [2]f32,
}

PAGE_REPEAT_DELAY :: 0.25
PAGES_PER_SECOND  :: f32(20)

@(private, thread_local)
_held: ^Node

@(init, private)
_register :: proc "contextless" () {
    node.scrollable_changed = _changed
    input.Selection_Autoscroll = _follow_drag
    input.Autoscroll_Step = user_by
    input.Scroll_Tick = _tick
}

// px per second, per px the pointer is past the edge
DRAG_SCROLL_RATE :: f32(12)
DRAG_SCROLL_MIN  :: f32(80)
DRAG_SCROLL_MAX  :: f32(1600)

@(private)
_follow_drag :: proc(im: ^input.Input_State, from: ^Node, seconds: f32) {
    past :: proc(at, low, high: f32) -> f32 {
        out := at - high if at > high else (at - low if at < low else 0)
        if out == 0 do return 0
        speed := clamp(abs(out) * DRAG_SCROLL_RATE, DRAG_SCROLL_MIN, DRAG_SCROLL_MAX)
        return speed if out > 0 else -speed
    }
    for at := from; at != nil; at = at.parent {
        port := at.scroll
        if port == nil || port.move == nil do continue
        view := port.viewport
        speed := [2]f32{past(im.mouse_x, view.x, view.x + view.w), past(im.mouse_y, view.y, view.y + view.h)}
        if speed == 0 do continue
        if to(at, port.offset.x + speed.x * seconds, port.offset.y + speed.y * seconds) do return
    }
}

// A port can belong to something else, as a scroll_area's does; only one drawn here is a Scroller.
@(private)
of :: proc(n: ^Node) -> ^Scroller {
    if n == nil || n.scroll == nil || n.scroll.draw != _draw do return nil
    return cast(^Scroller)n.scroll
}

@(private)
_changed :: proc(n: ^Node, ox, oy: node.Overflow) {
    s := of(n)
    x, y := ox != .Visible, oy != .Visible
    if !x && !y {
        if s != nil do _detach(n, s)
        return
    }
    if s == nil {
        if n.scroll != nil do return
        s = new(Scroller, runtime.default_allocator())
        s.hot, s.drag, s.paging = -1, -1, -1
        s.update, s.draw, s.move = _update, _draw, move_clamped
        n.scroll = &s.port
        n->on(events.MOUSE_WHEEL_EVENT, on_wheel)
        // Capture phase: the bars lie over children, which would take the press first.
        n->on(events.MOUSE_DOWN_EVENT, _on_down, true)
        n->on(events.MOUSE_MOVE_EVENT, _on_move, true)
        n->on(events.MOUSE_UP_EVENT, _on_up, true)
        n->on(events.MOUSE_LEAVE_EVENT, _on_leave, true)
        n->on(events.KEY_DOWN_EVENT, on_key)
        n->on(events.FOCUS_EVENT, on_focus)
        n->add_hook(.Before_Free, _freed)
    }
    s.axes = {x, y}
    s.hidden = {ox == .Hidden, oy == .Hidden}
}

// What the user's own wheel, keys and drags may move, the rest masked to zero.
user_delta :: proc(n: ^Node, d: [2]f32) -> [2]f32 {
    holder := _holder(n)
    if holder == nil do return {}
    out := d
    for axis in 0 ..< 2 {
        if holder.scroll.hidden[axis] || n.scroll.hidden[axis] do out[axis] = 0
    }
    return out
}

user_by :: proc(n: ^Node, dx, dy: f32) -> (moved: bool) {
    d := user_delta(n, {dx, dy})
    if d == 0 do return false
    return by(n, d.x, d.y)
}

user_scrollable :: proc(n: ^Node) -> bool {
    if n == nil || n.scroll == nil do return false
    port := n.scroll
    return (port.range.x > 0 && !port.hidden[0]) || (port.range.y > 0 && !port.hidden[1])
}

@(private)
_detach :: proc(n: ^Node, s: ^Scroller) {
    n->off(events.MOUSE_WHEEL_EVENT, on_wheel)
    n->off(events.MOUSE_DOWN_EVENT, _on_down)
    n->off(events.MOUSE_MOVE_EVENT, _on_move)
    n->off(events.MOUSE_UP_EVENT, _on_up)
    n->off(events.MOUSE_LEAVE_EVENT, _on_leave)
    n->off(events.KEY_DOWN_EVENT, on_key)
    n->off(events.FOCUS_EVENT, on_focus)
    n->remove_hook(.Before_Free, _freed)
    if _held == n do _held = nil
    _smooth_stop(n)
    n.scroll = nil
    free(s, runtime.default_allocator())
}

@(private)
_freed :: proc(n: ^Node, _: rawptr) {
    if _held == n do _held = nil
    if s := of(n); s != nil {
        n.scroll = nil
        free(s, runtime.default_allocator())
    }
}

move_clamped :: proc(n: ^Node, x, y: f32) {
    port := n.scroll
    port.offset = {clamp(x, 0, port.range.x), clamp(y, 0, port.range.y)}
}

@(private)
_holder :: proc(n: ^Node) -> ^Node {
    if n == nil || n.scroll == nil do return nil
    return n.scroll.inner if n.scroll.inner != nil else n
}

offset :: proc(n: ^Node) -> [2]f32 {
    holder := _holder(n)
    return holder.scroll.offset if holder != nil else {}
}

range :: proc(n: ^Node) -> [2]f32 {
    holder := _holder(n)
    return holder.scroll.range if holder != nil else {}
}

to :: proc(n: ^Node, x, y: f32) -> (moved: bool) {
    holder := _holder(n)
    if holder == nil || holder.scroll == nil || holder.scroll.move == nil do return false
    _smooth_stop(holder)
    before := holder.scroll.offset
    holder.scroll.move(holder, x, y)
    moved = holder.scroll.offset != before
    if moved do _moved(holder)
    return
}

@(private)
_moved :: proc(holder: ^Node) {
    holder->damage()
    target := holder
    if outer := holder.parent; outer != nil && outer.scroll != nil && outer.scroll.inner == holder do target = outer
    at := events.Scroll_Data{holder.scroll.offset.x, holder.scroll.offset.y}
    input.dispatch_to_target(target, events.SCROLL_EVENT, &at)
}

notify_moved :: proc(holder: ^Node) {
    if holder == nil || holder.scroll == nil || holder.freed do return
    _moved(holder)
}

by :: proc(n: ^Node, dx, dy: f32) -> (moved: bool) {
    at := offset(n)
    return to(n, at.x + dx, at.y + dy)
}

set_look :: proc(n: ^Node, look: Look) {
    s := of(n)
    if s == nil || s.look == look do return
    s.look = look
    n->damage()
}

reveal :: proc(target, holder: ^Node) -> (moved: bool) {
    if target == nil || holder == nil || holder.scroll == nil do return false
    port := holder.scroll
    rect := target.rect
    // Rects date from the last layout; a port moved since then has not shifted them yet.
    for at := target.parent; at != nil && at != holder; at = at.parent {
        if at.scroll == nil do continue
        rect.x -= at.scroll.offset.x - at.scroll.applied.x
        rect.y -= at.scroll.offset.y - at.scroll.applied.y
    }
    rect.x -= port.offset.x - port.applied.x
    rect.y -= port.offset.y - port.applied.y

    view := port.viewport
    shift: [2]f32
    if rect.x < view.x || rect.w > view.w {
        shift.x = rect.x - view.x
    } else if rect.x + rect.w > view.x + view.w {
        shift.x = rect.x + rect.w - (view.x + view.w)
    }
    if rect.y < view.y || rect.h > view.h {
        shift.y = rect.y - view.y
    } else if rect.y + rect.h > view.y + view.h {
        shift.y = rect.y + rect.h - (view.y + view.h)
    }
    if shift == 0 do return false
    wanted := port.offset + shift
    if wants_smooth(holder) do return smooth_to(holder, wanted.x, wanted.y)
    return to(holder, wanted.x, wanted.y)
}

wants_smooth :: proc(n: ^Node) -> bool {
    if n == nil do return false
    if node.Resolve_Scroll_Behavior(n) == .Smooth do return true
    if n.scroll != nil && n.scroll.inner != nil && node.Resolve_Scroll_Behavior(n.scroll.inner) == .Smooth do return true
    if outer := n.parent; outer != nil && outer.scroll != nil && outer.scroll.inner == n {
        return node.Resolve_Scroll_Behavior(outer) == .Smooth
    }
    return false
}

into_view :: proc(target: ^Node) {
    if target == nil do return
    for at := target.parent; at != nil; at = at.parent {
        if at.scroll != nil do reveal(target, at)
    }
}

on_key :: proc(sig: ^events.Event_Signal) {
    n := cast(^Node)sig.current_target
    e := cast(^events.Key_Data)sig.data
    holder := _holder(n)
    if holder == nil || holder.scroll == nil || sig.cancelled do return
    port := holder.scroll
    // A text field moves its caret with the arrows, Home, End and Space.
    typing := false
    if target := cast(^Node)sig.target; target != nil do typing = target.text_entry
    page := [2]f32{page_step(port.viewport.w), page_step(port.viewport.h)}
    wanted := target(n)
    #partial switch e.code {
    case .Page_Down: wanted.y += page.y
    case .Page_Up:   wanted.y -= page.y
    case .Down:  if typing do return; wanted.y += LINE_STEP
    case .Up:    if typing do return; wanted.y -= LINE_STEP
    case .Right: if typing do return; wanted.x += LINE_STEP
    case .Left:  if typing do return; wanted.x -= LINE_STEP
    case .Home:  if typing do return; wanted.y = 0
    case .End:   if typing do return; wanted.y = port.range.y
    case .Space: if typing do return; wanted.y += -page.y if .Shift in e.mods else page.y
    case: return
    }
    at := target(n)
    step := user_delta(n, wanted - at)
    if smooth_to(n, at.x + step.x, at.y + step.y) {
        events.prevent_default(sig)
        events.stop_propagation(sig)
    }
}

on_focus :: proc(sig: ^events.Event_Signal) {
    holder := cast(^Node)sig.current_target
    target := cast(^Node)sig.target
    if holder == nil || target == nil || target == holder || !input.focus_is_visible() do return
    reveal(target, holder)
}

page_step :: proc(length: f32) -> f32 {
    return max(length * 0.875, length - LINE_STEP)
}

padding_box :: proc(n: ^Node) -> common.Rect {
    return node.padding_box(n)
}

@(private)
_extent :: proc(n: ^Node, end: ^[2]f32) {
    for c in n.children {
        if c.freed || node.Resolve_Fixed(c) || node.is_hidden(c) do continue
        end.x = max(end.x, c.rect.x + c.rect.w)
        end.y = max(end.y, c.rect.y + c.rect.h)
        if c.clip_mode == .None do _extent(c, end)
    }
}

// Where what `n` holds ends once unscrolled, and no sooner than `floor`. The rects
// below `n` are shifted by `applied`; `floor` is not.
content_end :: proc(n: ^Node, floor, applied: [2]f32) -> [2]f32 {
    end := floor - applied
    _extent(n, &end)
    return end + applied
}

set_range :: proc(port: ^node.Scroll_Port, range: [2]f32) {
    for axis in 0 ..< 2 {
        port.range[axis] = range[axis] if range[axis] >= 0.5 else 0
        port.offset[axis] = clamp(port.offset[axis], 0, port.range[axis])
    }
}

// A thumb's length and place along a track `length` long, for a view showing `shown` of `shown + range`.
thumb_span :: proc(length, shown, range, offset, least: f32) -> (extent, at: f32) {
    if range <= 0 do return length, 0
    extent = clamp(length * shown / (shown + range), min(least, length), length)
    return extent, (length - extent) * offset / range
}

// The offset that puts a thumb `at` along the `travel` its track leaves it.
offset_at :: proc(at, travel, range: f32) -> f32 {
    if travel <= 0 do return 0
    return clamp(at, 0, travel) * range / travel
}

@(private)
_update :: proc(n: ^Node, laid_out: bool) {
    s := of(n)
    if s == nil do return
    s.viewport = padding_box(n)
    if !laid_out do return
    border, content := n->get_rect(.Border), n->get_rect(.Content)
    inner_end := [2]f32{
        n.rect.x + content.x - border.x + content.w,
        n.rect.y + content.y - border.y + content.h,
    }
    reach := content_end(n, inner_end, s.applied) - inner_end
    set_range(&s.port, {reach.x if s.axes[0] else 0, reach.y if s.axes[1] else 0})
}

@(private)
_bar :: proc(s: ^Scroller, axis: int) -> (track, thumb: common.Rect, ok: bool) {
    if s.range[axis] <= 0 || s.hidden[axis] || s.look.hidden do return
    size := s.look.size if s.look.size > 0 else DEFAULT_SIZE
    inset := min(size * 0.2, 2)
    view := s.viewport
    other := size if s.range[1 - axis] > 0 else 0
    length := (view.w if axis == 0 else view.h) - other - inset * 2
    if length <= 0 do return
    extent, at := thumb_span(length, view.w if axis == 0 else view.h, s.range[axis], s.offset[axis], THUMB_MIN)
    thick := size - inset * 2
    if axis == 0 {
        track = {view.x + inset, view.y + view.h - size, length, size}
        thumb = {track.x + at, track.y + inset, extent, thick}
    } else {
        track = {view.x + view.w - size, view.y + inset, size, length}
        thumb = {track.x + inset, track.y + at, thick, extent}
    }
    return track, thumb, true
}

@(private)
_inside :: proc(r: common.Rect, x, y: f32) -> bool {
    return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h
}

@(private)
_draw :: proc(n: ^Node) {
    s := of(n)
    if s == nil do return
    p := painter.get()
    for axis in 0 ..< 2 {
        track, thumb, ok := _bar(s, axis)
        if !ok do continue
        active := s.drag == axis || s.hot == axis
        if s.look.track.a > 0 do painter.rect(p, track, s.look.track)
        color := DEFAULT_THUMB_ACTIVE if active else DEFAULT_THUMB
        if s.look.thumb.a > 0 {
            color = s.look.thumb
            if !active do color.a = u8(f32(color.a) * 0.75)
        }
        painter.rect(p, thumb, color, min(thumb.w, thumb.h) * 0.5)
    }
}

on_wheel :: proc(sig: ^events.Event_Signal) {
    n := cast(^Node)sig.current_target
    e := cast(^events.Wheel_Data)sig.data
    if n == nil || n.scroll == nil || sig.cancelled do return
    view := n.scroll.viewport
    raw := [2]f32{e.delta_x, e.delta_y}
    if .Shift in e.mods && raw.x == 0 do raw = {raw.y, 0}
    d := user_delta(n, {clamp(-raw.x, -view.w, view.w), clamp(-raw.y, -view.h, view.h)})
    if d == 0 do return
    dx, dy := d.x, d.y
    notched := abs(raw.x) >= WHEEL_NOTCH || abs(raw.y) >= WHEEL_NOTCH
    moved: bool
    if notched {
        moved = smooth_by(n, dx, dy)
    } else {
        moved = by(n, dx, dy)
    }
    if moved {
        events.prevent_default(sig)
        events.stop_propagation(sig)
    }
}

@(private)
_drag_to :: proc(n: ^Node, s: ^Scroller, axis: int, pointer: f32) {
    track, thumb, ok := _bar(s, axis)
    if !ok do return
    start := track.x if axis == 0 else track.y
    length := track.w if axis == 0 else track.h
    extent := thumb.w if axis == 0 else thumb.h
    travel := length - extent
    if travel <= 0 do return
    wanted := offset_at(pointer - s.grab - start, travel, s.range[axis])
    if axis == 0 {
        to(n, wanted, s.offset.y)
    } else {
        to(n, s.offset.x, wanted)
    }
}

@(private)
_on_down :: proc(sig: ^events.Event_Signal) {
    n := cast(^Node)sig.current_target
    e := cast(^events.Mouse_Data)sig.data
    s := of(n)
    if s == nil || e.button != 0 do return
    for axis in 0 ..< 2 {
        track, thumb, ok := _bar(s, axis)
        if !ok || !_inside(track, e.x, e.y) do continue
        pointer := e.x if axis == 0 else e.y
        thumb_start := thumb.x if axis == 0 else thumb.y
        // A held thumb is drawn brighter.
        n->damage()
        if _inside(thumb, e.x, e.y) {
            s.grab = pointer - thumb_start
            s.drag = axis
            _drag_to(n, s, axis, pointer)
        } else if .Shift in e.mods {
            s.grab = (thumb.w if axis == 0 else thumb.h) * 0.5
            s.drag = axis
            _drag_to(n, s, axis, pointer)
        } else {
            s.paging = axis
            s.page_dir = -1 if pointer < thumb_start else 1
            s.pointer = {e.x, e.y}
            s.page_started = time.tick_now()
            s.page_last = s.page_started
            step: [2]f32
            step[axis] = s.page_dir * page_step(_view_length(s, axis))
            smooth_by(n, step.x, step.y)
            _held = n
        }
        input.capture_pointer(auto_cast n)
        events.prevent_default(sig)
        events.stop_propagation(sig)
        return
    }
}

@(private)
_on_move :: proc(sig: ^events.Event_Signal) {
    n := cast(^Node)sig.current_target
    e := cast(^events.Mouse_Data)sig.data
    s := of(n)
    if s == nil do return
    if s.paging >= 0 {
        s.pointer = {e.x, e.y}
        events.stop_propagation(sig)
        return
    }
    if s.drag >= 0 {
        _drag_to(n, s, s.drag, e.x if s.drag == 0 else e.y)
        events.stop_propagation(sig)
        return
    }
    hot := -1
    for axis in 0 ..< 2 {
        if track, _, ok := _bar(s, axis); ok && _inside(track, e.x, e.y) do hot = axis
    }
    if hot != s.hot do n->damage()
    s.hot = hot
}

@(private)
_on_up :: proc(sig: ^events.Event_Signal) {
    n := cast(^Node)sig.current_target
    s := of(n)
    if s == nil || (s.drag < 0 && s.paging < 0) do return
    n->damage()
    s.drag = -1
    s.paging = -1
    if _held == n do _held = nil
    input.release_pointer()
    events.stop_propagation(sig)
}

@(private)
_view_length :: proc(s: ^Scroller, axis: int) -> f32 {
    return s.viewport.w if axis == 0 else s.viewport.h
}

@(private)
_page :: proc(n: ^Node, s: ^Scroller, axis: int, distance: f32) {
    wanted := s.offset
    wanted[axis] += distance
    to(n, wanted.x, wanted.y)
}

@(private)
_hold :: proc(im: ^input.Input_State, now: time.Tick) {
    n := _held
    s := of(n)
    if s == nil || s.paging < 0 {
        _held = nil
        return
    }
    axis := s.paging
    track, thumb, ok := _bar(s, axis)
    if !ok do return
    pointer := s.pointer[axis]
    start := thumb.x if axis == 0 else thumb.y
    length := thumb.w if axis == 0 else thumb.h
    beyond := pointer >= start + length if s.page_dir > 0 else pointer < start
    beyond = beyond && _inside(track, s.pointer.x, s.pointer.y)
    waited := f32(time.duration_seconds(time.tick_diff(s.page_started, now))) >= PAGE_REPEAT_DELAY
    if !beyond || !waited {
        s.page_last = now
        return
    }
    seconds := min(f32(time.duration_seconds(time.tick_diff(s.page_last, now))), 0.05)
    s.page_last = now
    _page(n, s, axis, s.page_dir * page_step(_view_length(s, axis)) * PAGES_PER_SECOND * seconds)
}

@(private)
_on_leave :: proc(sig: ^events.Event_Signal) {
    n := cast(^Node)sig.current_target
    s := of(n)
    if s == nil || s.hot < 0 do return
    n->damage()
    s.hot = -1
}
