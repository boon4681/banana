package platform

import "src:core/events"
import "src:core/hit_test"
import "src:core/input"
import "src:core/platform/file"

@(private)
_effect_allowed :: proc(copy, move, link: bool) -> events.Effect_Allowed {
    switch {
    case copy && move && link: return .All
    case copy && move:         return .Copy_Move
    case copy && link:         return .Copy_Link
    case link && move:         return .Link_Move
    case copy:                 return .Copy
    case move:                 return .Move
    case link:                 return .Link
    }
    return .None
}

// files are over the window at x, y in logical pixels
// return what a drop there would do, the platform show it on the cursor
@(private)
_file_drag_over :: proc(w: ^Window, x, y: f32, items: []events.Drag_Item, allowed: events.Effect_Allowed) -> events.Drop_Effect {
    if w == nil do return .None
    prev := scoped_current(w)
    defer restore_current(prev)
    // drag come between frames, tree may moved since the last hit test
    hit_test.invalidate()
    effect := input.on_drag_move(&w.input, x, y, items, allowed)
    request_frame(w)
    return effect
}

@(private)
_file_drag_leave :: proc(w: ^Window) {
    if w == nil do return
    prev := scoped_current(w)
    defer restore_current(prev)
    input.on_drag_leave(&w.input)
    request_frame(w)
}

// files nobody take get released here, so register them first
@(private)
_file_drop :: proc(w: ^Window, x, y: f32, items: []events.Drag_Item, files: []file.File, allowed: events.Effect_Allowed) -> events.Drop_Effect {
    effect := events.Drop_Effect.None
    if w != nil {
        prev := scoped_current(w)
        hit_test.invalidate()
        effect = input.on_drop(&w.input, x, y, items, files, allowed)
        request_frame(w)
        restore_current(prev)
    }
    if effect == .None {
        for f in files do file.release(f)
    }
    return effect
}

@(private)
_drag_items :: proc(names: []string) -> []events.Drag_Item {
    items := make([]events.Drag_Item, len(names), context.temp_allocator)
    for name, i in names do items[i] = {kind = .File, type = file.mime_type(name)}
    return items
}
