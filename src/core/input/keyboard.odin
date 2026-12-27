package input

import "src:core/events"

// get which modifier keys are held right now
modifiers :: proc() -> events.Mods {
    return _active_input_state != nil ? _active_input_state.mods : {}
}

@(private = "file")
_accel :: proc(mods: events.Mods) -> bool {
    when ODIN_OS == .Darwin {
        return .Super in mods
    } else {
        return .Ctrl in mods
    }
}

// key went down or repeated, it goes to the focused node cuz keyboard events have no position.
on_key_down :: proc(im: ^Input_State, code: events.Key, key: rune, mods: events.Mods, repeat: bool) {
    _active_input_state = im
    im.mods = mods
    im.text_blocked = false
    if code == .Escape && cancel_drag(im) do return
    if code == .Escape && autoscroll_stop(im) do return

    ev := events.Key_Data{code = code, key = key, mods = mods, repeat = repeat}
    s := dispatch(im.focused, events.KEY_DOWN_EVENT, &ev)
    if s.cancelled {
        im.text_blocked = !(.Ctrl in mods && .Alt in mods)
        return
    }

    if code == .Tab && !_accel(mods) && .Alt not_in mods {
        if focus_step(im, .Shift in mods) do return
    }

    if _accel(mods) && !repeat {
        #partial switch code {
        case .C:
            if selection_copy(im) do return
        case .A:
            if selection_select_all(im) do return
        }
    }
}

on_key_up :: proc(im: ^Input_State, code: events.Key, key: rune, mods: events.Mods) {
    _active_input_state = im
    im.mods = mods
    im.text_blocked = false
    ev := events.Key_Data{code = code, key = key, mods = mods}
    dispatch(im.focused, events.KEY_UP_EVENT, &ev)
}

// send a typed character, already a rune, to the focused node as "input"
on_text :: proc(im: ^Input_State, codepoint: rune) {
    _active_input_state = im
    if im.text_blocked do return
    ev := events.Text_Data{codepoint = codepoint}
    dispatch(im.focused, events.TEXT_INPUT_EVENT, &ev)
}
