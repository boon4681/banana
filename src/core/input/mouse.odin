package input

import "core:slice"
import "core:time"
import "src:core/events"
import "src:core/node"
import "src:core/hit_test"

Scroll_Tick: proc(im: ^Input_State, now: time.Tick)

scroll_tick :: proc(im: ^Input_State, now: time.Tick) {
    if Scroll_Tick != nil do Scroll_Tick(im, now)
}

// make this node get every pointer event until you release, used for drags
capture_pointer :: proc(node: ^node.Node) {
    if _active_input_state != nil do _active_input_state.captured = node
}

// Release a capture started with capture_pointer.
release_pointer :: proc() {
    if _active_input_state != nil do _active_input_state.captured = nil
}

set_capture :: proc(im: ^Input_State, node: ^Node) {
    im.captured = node
}

// Release a prior set_capture. Called automatically on mouseup.
release_capture :: proc(im: ^Input_State) {
    im.captured = nil
}

// The node currently capturing the pointer, or nil.
captured_node :: proc(im: ^Input_State) -> ^Node {
    return im.captured
}

// move the pointer, fires enter and leave when hover changes and sends "mousemove".
// while captured only the capturing node gets the move and hover stays as it was.
// `path` is where the mouse passed on its way there, handed on with the event.
on_mouse_move :: proc(im: ^Input_State, x, y: f32, path: [][2]f32 = nil) {
    _active_input_state = im
    im.mouse_x = x
    im.mouse_y = y

    if move_for_drag(im, x, y) do return

    if im.captured != nil {
        ev := events.Mouse_Data{x = x, y = y, mods = im.mods, path = path}
        dispatch(im.captured, events.MOUSE_MOVE_EVENT, &ev)
        return
    }

    target := hit_test.hit_test(im.root, x, y)

    _hover(im, target)
    target = im.hovered

    ev := events.Mouse_Data{x = x, y = y, mods = im.mods, path = path}
    result := dispatch(target, events.MOUSE_MOVE_EVENT, &ev)
    move_cancelled := result.cancelled

    if im.selection.gesture.dragging && !move_cancelled do selection_extend(im, x, y)
}

// Pointer left the window.
on_mouse_leave :: proc(im: ^Input_State) {
    _active_input_state = im
    if im.captured != nil {
        ev := events.Mouse_Data{x = im.mouse_x, y = im.mouse_y, mods = im.mods}
        dispatch(nil, events.MOUSE_LEAVE_EVENT, &ev)
        return
    }
    _hover(im, nil)
    ev := events.Mouse_Data{x = im.mouse_x, y = im.mouse_y, mods = im.mods}
    dispatch(nil, events.MOUSE_LEAVE_EVENT, &ev)
}

@(private = "file")
_hover :: proc(im: ^Input_State, target: ^Node) {
    chain := hit_test.ancestor_chain(target)
    im.hovered = target
    ev := events.Mouse_Data{x = im.mouse_x, y = im.mouse_y, mods = im.mods}
    leaving: for {
        #reverse for n, i in im.entered {
            if slice.contains(chain, n) do continue
            ordered_remove(&im.entered, i)
            dispatch_to_target(n, events.MOUSE_LEAVE_EVENT, &ev)
            continue leaving
        }
        break
    }
    for n in chain {
        if im.hovered != target do return
        if slice.contains(im.entered[:], n) do continue
        append(&im.entered, n)
        dispatch_to_target(n, events.MOUSE_ENTER_EVENT, &ev)
    }
}

// button went down, sends "mousedown" and remembers the node for click and focus.
// mods is what handlers read back later through modifiers().
on_mouse_down :: proc(im: ^Input_State, button: int, mods: events.Mods = {}) {
    _active_input_state = im
    // glfw only gives mods on the button callback
    im.mods = mods
    if _autoscroll_press(im, button) do return
    target := hit_test.hit_test(im.root, im.mouse_x, im.mouse_y)
    im.pressed = target

    ev := events.Mouse_Data{x = im.mouse_x, y = im.mouse_y, button = button, mods = im.mods}
    result := dispatch(target, events.MOUSE_DOWN_EVENT, &ev)
    down_cancelled := result.cancelled

    if button == AUTOSCROLL_BUTTON && !down_cancelled && im.captured == nil do _autoscroll_begin(im, im.pressed)

    if button == 0 && !down_cancelled do focus(im, focus_target(im.pressed))

    drag := button == 0 && !down_cancelled && im.captured == nil && press_for_drag(im, im.pressed, im.mouse_x, im.mouse_y)
    if button == 0 && !down_cancelled && im.captured == nil && !drag {
        selection_begin(im, im.mouse_x, im.mouse_y, time.tick_now())
    }
}

on_mouse_up :: proc(im: ^Input_State, button: int, path: [][2]f32 = nil) {
    _active_input_state = im
    if _autoscroll_release(im, button) {
        im.pressed = nil
        return
    }
    if button == 0 && release_for_drag(im, im.mouse_x, im.mouse_y) {
        im.captured = nil
        return
    }
    if button == 0 && im.selection.gesture.dragging {
        selection_extend(im, im.mouse_x, im.mouse_y)
        selection_end(im)
    }

    captured := im.captured
    target := captured
    if target == nil do target = hit_test.hit_test(im.root, im.mouse_x, im.mouse_y)
    ev := events.Mouse_Data{x = im.mouse_x, y = im.mouse_y, button = button, mods = im.mods, path = path}
    dispatch(target, events.MOUSE_UP_EVENT, &ev)

    click_target := target if captured != nil else _common_ancestor(im.pressed, target)
    if button == 0 && (click_target != nil || (im.pressed == nil && target == nil)) {
        ev := events.Mouse_Data{x = im.mouse_x, y = im.mouse_y, button = button, mods = im.mods}
        dispatch(click_target, events.MOUSE_CLICK_EVENT, &ev)
    }
    im.captured = nil
    im.pressed = nil
}

@(private = "file")
_common_ancestor :: proc(a, b: ^Node) -> ^Node {
    if a == nil || b == nil do return nil
    for x := a; x != nil; x = x.parent {
        for y := b; y != nil; y = y.parent {
            if x == y do return x
        }
    }
    return nil
}

// Wheel scrolled. Dispatches "wheel" at the node under the cursor.
on_wheel :: proc(im: ^Input_State, dx, dy: f32) {
    _active_input_state = im
    target := hit_test.hit_test(im.root, im.mouse_x, im.mouse_y)
    ev := events.Wheel_Data{x = im.mouse_x, y = im.mouse_y, delta_x = dx, delta_y = dy, mods = im.mods}
    dispatch(target, events.MOUSE_WHEEL_EVENT, &ev)
}
