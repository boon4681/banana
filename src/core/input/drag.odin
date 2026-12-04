package input

import "core:math"
import "core:strings"
import "core:time"
import "src:core/events"
import "src:core/hit_test"
import "src:core/paint"
import "src:core/redraw"
import "src:core/platform/file"

// a press on a draggable node, and the drag once it moved far enough
Element_Drag :: struct {
    source:         ^Node,
    start_x:        f32,
    start_y:        f32,
    active:         bool,
    data:           [dynamic]events.Drag_Entry,
    effect_allowed: events.Effect_Allowed,
    image:          events.Drag_Image,
    effect:         events.Drop_Effect, // what the last "dragover" picked
    over_at:        time.Tick,
}

// how far a press move before it become a drag, so a click still click
DRAG_THRESHOLD :: 4

DRAG_OVER_INTERVAL :: 350 * time.Millisecond

// files from outside moving over the window, sends dragenter, dragleave and dragover
// return the drop effect, .None when nobody take it
on_drag_move :: proc(im: ^Input_State, x, y: f32, items: []events.Drag_Item, allowed: events.Effect_Allowed = .All) -> events.Drop_Effect {
    _active_input_state = im
    transfer := _files_transfer(items, nil, allowed)
    return _over(im, x, y, &transfer, allowed)
}

// the drag left the window without dropping
on_drag_leave :: proc(im: ^Input_State) {
    _active_input_state = im
    transfer := _files_transfer(nil, nil)
    _leave(im, im.mouse_x, im.mouse_y, &transfer)
}

// sends "drop" where "dragover" took the files
// work alone too, cuz some platform only report the drop
on_drop :: proc(im: ^Input_State, x, y: f32, items: []events.Drag_Item, files: []file.File, allowed: events.Effect_Allowed = .All) -> events.Drop_Effect {
    effect := on_drag_move(im, x, y, items, allowed)
    transfer := _files_transfer(items, files, allowed)
    return _drop(im, x, y, &transfer, effect)
}

// node under a drag got the drag, sends enter and leave as it change and "dragover"
@(private = "file")
_over :: proc(im: ^Input_State, x, y: f32, transfer: ^events.Data_Transfer, allowed: events.Effect_Allowed) -> events.Drop_Effect {
    target := hit_test.hit_test(im.root, x, y)
    if target != im.dragged_over || !im.dragging {
        if im.dragging do _send(im.dragged_over, events.DRAG_LEAVE_EVENT, x, y, im.mods, transfer)
        transfer.drop_effect = _default_effect(allowed)
        _send(target, events.DRAG_ENTER_EVENT, x, y, im.mods, transfer)
        im.dragged_over = target
        im.dragging = true
    }
    transfer.drop_effect = _default_effect(allowed)
    if !_send(target, events.DRAG_OVER_EVENT, x, y, im.mods, transfer) do return .None
    effect := transfer.drop_effect
    return effect if _effect_allowed(allowed, effect) else .None
}

@(private = "file")
_leave :: proc(im: ^Input_State, x, y: f32, transfer: ^events.Data_Transfer) {
    if !im.dragging do return
    _send(im.dragged_over, events.DRAG_LEAVE_EVENT, x, y, im.mods, transfer)
    im.dragged_over = nil
    im.dragging = false
}

@(private = "file")
_drop :: proc(im: ^Input_State, x, y: f32, transfer: ^events.Data_Transfer, effect: events.Drop_Effect) -> events.Drop_Effect {
    target := im.dragged_over
    if effect == .None {
        _leave(im, x, y, transfer)
        return .None
    }
    im.dragged_over = nil
    im.dragging = false
    transfer.drop_effect = effect
    transfer.readable = true
    _send(target, events.DROP_EVENT, x, y, im.mods, transfer)
    return effect
}

// a press on a draggable node or inside one, a drag start once it move past DRAG_THRESHOLD
// return true when it did, then text selection should not start
press_for_drag :: proc(im: ^Input_State, target: ^Node, x, y: f32) -> bool {
    source := _draggable(target)
    if source == nil do return false
    _end_element_drag(im)
    im.element_drag.source = source
    im.element_drag.start_x = x
    im.element_drag.start_y = y
    return true
}

// return true while an element is being dragged, the move belong to the drag then
move_for_drag :: proc(im: ^Input_State, x, y: f32) -> bool {
    d := &im.element_drag
    if d.source == nil do return false
    if !d.active {
        if math.hypot(x - d.start_x, y - d.start_y) < DRAG_THRESHOLD do return false
        if !_start(im, x, y) do return false
    }
    _element_over(im, x, y, time.tick_now())
    return true
}

drag_tick :: proc(im: ^Input_State, now: time.Tick) {
    d := &im.element_drag
    if !d.active || d.source == nil do return
    if time.tick_diff(d.over_at, now) < DRAG_OVER_INTERVAL do return
    _element_over(im, im.mouse_x, im.mouse_y, now)
}

@(private = "file")
_element_over :: proc(im: ^Input_State, x, y: f32, now: time.Tick) {
    d := &im.element_drag
    d.over_at = now
    transfer := _element_transfer(im)
    _send(d.source, events.DRAG_EVENT, x, y, im.mods, &transfer)
    if d.source == nil do return
    d.effect = _over(im, x, y, &transfer, d.effect_allowed)
    if ghost, gx, gy, ok := drag_ghost(im); ok do paint.set_drag_ghost(ghost, gx, gy)
    redraw.mark()
}

// return true when the release ended a drag, then no mouseup or click follow
release_for_drag :: proc(im: ^Input_State, x, y: f32) -> bool {
    d := &im.element_drag
    if d.source == nil do return false
    if !d.active {
        _end_element_drag(im)
        return false
    }
    transfer := _element_transfer(im)
    effect := _drop(im, x, y, &transfer, d.effect)
    _finish(im, x, y, effect)
    return true
}

// escape cancel a drag, return true when there was one
cancel_drag :: proc(im: ^Input_State) -> bool {
    d := &im.element_drag
    if !d.active do return false
    transfer := _element_transfer(im)
    _leave(im, im.mouse_x, im.mouse_y, &transfer)
    _finish(im, im.mouse_x, im.mouse_y, .None)
    return true
}

// what to paint under the cursor while an element is dragged, ok false when nothing
drag_ghost :: proc(im: ^Input_State) -> (node: ^Node, x, y: f32, ok: bool) {
    if im == nil do return nil, 0, 0, false
    d := &im.element_drag
    if !d.active || d.source == nil do return nil, 0, 0, false
    node = cast(^Node)d.image.node if d.image.set && d.image.node != nil else d.source
    grab_x := d.image.x if d.image.set else d.start_x - d.source.rect.x
    grab_y := d.image.y if d.image.set else d.start_y - d.source.rect.y
    return node, im.mouse_x - grab_x, im.mouse_y - grab_y, true
}

forget_element_drag :: proc(im: ^Input_State, n: ^Node) {
    d := &im.element_drag
    if d.source == n do _end_element_drag(im)
    if d.image.node == rawptr(n) do d.image = {}
}

@(private = "file")
_start :: proc(im: ^Input_State, x, y: f32) -> bool {
    d := &im.element_drag
    // a drag is not a selection, drop the one the press began
    selection_end(im)
    selection_clear(im)
    transfer := _element_transfer(im)
    transfer.writable = true
    if _send(d.source, events.DRAG_START_EVENT, d.start_x, d.start_y, im.mods, &transfer) {
        _end_element_drag(im)
        return false
    }
    if d.source == nil do return false
    d.active = true
    d.effect_allowed = transfer.effect_allowed
    d.image = transfer.drag_image
    im.pressed = nil
    return true
}

@(private = "file")
_finish :: proc(im: ^Input_State, x, y: f32, effect: events.Drop_Effect) {
    d := &im.element_drag
    if d.source != nil {
        transfer := _element_transfer(im)
        transfer.drop_effect = effect
        _send(d.source, events.DRAG_END_EVENT, x, y, im.mods, &transfer)
    }
    _end_element_drag(im)
    im.pressed = nil
    redraw.mark()
}

@(private = "file")
_end_element_drag :: proc(im: ^Input_State) {
    d := &im.element_drag
    if d.active {
        paint.set_drag_ghost(nil, 0, 0)
        im.dragged_over = nil
        im.dragging = false
    }
    _free_drag_data(&d.data)
    delete(d.data)
    d^ = {}
}

@(private = "file")
_draggable :: proc(n: ^Node) -> ^Node {
    for x := n; x != nil; x = x.parent do if x.draggable do return x
    return nil
}

@(private = "file")
_element_transfer :: proc(im: ^Input_State) -> events.Data_Transfer {
    d := &im.element_drag
    transfer := _data_transfer(&d.data)
    transfer.effect_allowed = d.effect_allowed
    types := make([]string, len(d.data), context.temp_allocator)
    items := make([]events.Drag_Item, len(d.data), context.temp_allocator)
    for entry, i in d.data {
        types[i] = entry.type
        items[i] = {kind = .String, type = entry.type}
    }
    transfer.types = types
    transfer.items = items
    return transfer
}

@(private = "file")
_files_transfer :: proc(items: []events.Drag_Item, files: []file.File, allowed: events.Effect_Allowed = .All) -> events.Data_Transfer {
    transfer := _data_transfer()
    transfer.effect_allowed = allowed
    if len(items) > 0 || len(files) > 0 {
        types := make([]string, 1, context.temp_allocator)
        types[0] = "Files"
        transfer.types = types
    }
    transfer.items = items
    transfer.files = files
    return transfer
}

// return true when a handler called prevent_default
@(private = "file")
_send :: proc(target: ^Node, type: string, x, y: f32, mods: events.Mods, transfer: ^events.Data_Transfer) -> bool {
    data := events.Drag_Data{x = x, y = y, mods = mods, data_transfer = transfer}
    result := dispatch(target, type, &data)
    return result.cancelled
}

@(private = "file")
_data_transfer :: proc(data: ^[dynamic]events.Drag_Entry = nil) -> events.Data_Transfer {
    return {
        data           = data,
        set_data       = _set_data,
        get_data       = _get_data,
        clear_data     = _clear_data,
        set_drag_image = _set_drag_image,
    }
}

@(private = "file")
_effect_allowed :: proc(allowed: events.Effect_Allowed, effect: events.Drop_Effect) -> bool {
    switch allowed {
    case .All:       return effect != .None
    case .None:      return false
    case .Copy:      return effect == .Copy
    case .Move:      return effect == .Move
    case .Link:      return effect == .Link
    case .Copy_Move: return effect == .Copy || effect == .Move
    case .Copy_Link: return effect == .Copy || effect == .Link
    case .Link_Move: return effect == .Link || effect == .Move
    }
    return false
}

@(private = "file")
_default_effect :: proc(allowed: events.Effect_Allowed) -> events.Drop_Effect {
    switch allowed {
    case .All:                          return .Copy
    case .None:                         return .None
    case .Move, .Copy_Move, .Link_Move: return .Move
    case .Copy, .Copy_Link:             return .Copy
    case .Link:                         return .Link
    }
    return .None
}

@(private = "file")
_free_drag_data :: proc(data: ^[dynamic]events.Drag_Entry) {
    for entry in data {
        delete(entry.type)
        delete(entry.value)
    }
    clear(data)
}

// the strings are copied, they live until the drag ends
@(private = "file")
_set_data :: proc(t: ^events.Data_Transfer, type, value: string) {
    if t == nil || t.data == nil || !t.writable do return
    for &entry in t.data {
        if entry.type != type do continue
        delete(entry.value)
        entry.value = strings.clone(value)
        return
    }
    append(t.data, events.Drag_Entry{type = strings.clone(type), value = strings.clone(value)})
}

@(private = "file")
_get_data :: proc(t: ^events.Data_Transfer, type: string) -> string {
    if t == nil || t.data == nil || !t.readable do return ""
    for entry in t.data do if entry.type == type do return entry.value
    return ""
}

@(private = "file")
_clear_data :: proc(t: ^events.Data_Transfer) {
    if t == nil || t.data == nil || !t.writable do return
    _free_drag_data(t.data)
}

@(private = "file")
_set_drag_image :: proc(t: ^events.Data_Transfer, node: rawptr, x, y: f32) {
    if t == nil || !t.writable do return
    t.drag_image = {node = node, x = x, y = y, set = true}
}
