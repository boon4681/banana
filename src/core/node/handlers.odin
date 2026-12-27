package node

import "src:core/events"

@(private)
_listen_handlers :: proc(n: ^BaseNode) {
    n->on(events.MOUSE_CLICK_EVENT, _on_click)
    n->on(events.MOUSE_DOWN_EVENT, _on_down)
    n->on(events.MOUSE_UP_EVENT, _on_up)
    n->on(events.MOUSE_MOVE_EVENT, _on_move)
    n->on(events.MOUSE_ENTER_EVENT, _on_enter)
    n->on(events.MOUSE_LEAVE_EVENT, _on_leave)
    n->on(events.MOUSE_WHEEL_EVENT, _on_wheel)
    n->on(events.SCROLL_EVENT, _on_scroll)
    n->on(events.KEY_DOWN_EVENT, _on_key_down)
    n->on(events.KEY_UP_EVENT, _on_key_up)
    n->on(events.FOCUS_EVENT, _on_focus)
    n->on(events.BLUR_EVENT, _on_blur)
    n->on(events.DRAG_START_EVENT, _on_drag_start)
    n->on(events.DRAG_EVENT, _on_drag)
    n->on(events.DRAG_END_EVENT, _on_drag_end)
    n->on(events.DRAG_ENTER_EVENT, _on_drag_enter)
    n->on(events.DRAG_OVER_EVENT, _on_drag_over)
    n->on(events.DRAG_LEAVE_EVENT, _on_drag_leave)
    n->on(events.DROP_EVENT, _on_drop)
    n->on(events.ANIMATION_START_EVENT, _on_animation_start)
    n->on(events.ANIMATION_ITERATION_EVENT, _on_animation_iteration)
    n->on(events.ANIMATION_END_EVENT, _on_animation_end)
    n->on(events.ANIMATION_CANCEL_EVENT, _on_animation_cancel)
}

@(private="file")
_from_signal :: proc(s: ^events.Event_Signal) -> ^BaseNode {
    return auto_cast(s.current_target)
}

@(private="file")
_on_click :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onclick != nil do n->onclick(&e)
}

@(private="file")
_on_down :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onmousedown != nil do n->onmousedown(&e)
}

@(private="file")
_on_up :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onmouseup != nil do n->onmouseup(&e)
}

@(private="file")
_on_move :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onmousemove != nil do n->onmousemove(&e)
}

@(private="file")
_on_enter :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onmouseenter != nil do n->onmouseenter(&e)
}

@(private="file")
_on_leave :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onmouseleave != nil do n->onmouseleave(&e)
}

@(private="file")
_on_wheel :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Wheel_Event{base = s, payload = auto_cast(s.data)}
    if n.onwheel != nil do n->onwheel(&e)
}

@(private="file")
_on_scroll :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Scroll_Event{base = s, payload = auto_cast(s.data)}
    if n.onscroll != nil do n->onscroll(&e)
}

@(private="file")
_on_key_down :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Key_Event{base = s, payload = auto_cast(s.data)}
    if n.onkeydown != nil do n->onkeydown(&e)
}

@(private="file")
_on_key_up :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Key_Event{base = s, payload = auto_cast(s.data)}
    if n.onkeyup != nil do n->onkeyup(&e)
}

@(private="file")
_on_focus :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    if s.target != s.current_target do return
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onfocus != nil do n->onfocus(&e)
}

@(private="file")
_on_blur :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    if s.target != s.current_target do return
    e := events.Mouse_Event{base = s, payload = auto_cast(s.data)}
    if n.onblur != nil do n->onblur(&e)
}

@(private="file")
_on_drag_start :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondragstart != nil do n->ondragstart(&e)
}

@(private="file")
_on_drag :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondrag != nil do n->ondrag(&e)
}

@(private="file")
_on_drag_end :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondragend != nil do n->ondragend(&e)
}

@(private="file")
_on_drag_enter :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondragenter != nil do n->ondragenter(&e)
}

@(private="file")
_on_drag_over :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondragover != nil do n->ondragover(&e)
}

@(private="file")
_on_drag_leave :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondragleave != nil do n->ondragleave(&e)
}

@(private="file")
_on_drop :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Drag_Event{base = s, payload = auto_cast(s.data)}
    if n.ondrop != nil do n->ondrop(&e)
}

@(private="file")
_on_animation_start :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Animation_Event{base = s, payload = auto_cast(s.data)}
    if n.onanimationstart != nil do n->onanimationstart(&e)
}

@(private="file")
_on_animation_iteration :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Animation_Event{base = s, payload = auto_cast(s.data)}
    if n.onanimationiteration != nil do n->onanimationiteration(&e)
}

@(private="file")
_on_animation_end :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Animation_Event{base = s, payload = auto_cast(s.data)}
    if n.onanimationend != nil do n->onanimationend(&e)
}

@(private="file")
_on_animation_cancel :: proc(s: ^events.Event_Signal) {
    n := _from_signal(s)
    e := events.Animation_Event{base = s, payload = auto_cast(s.data)}
    if n.onanimationcancel != nil do n->onanimationcancel(&e)
}
