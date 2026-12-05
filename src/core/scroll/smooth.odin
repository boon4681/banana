package scroll

import "base:runtime"
import "core:time"
import "src:core/input"

SMOOTH_SECONDS :: f32(0.2)
WHEEL_NOTCH    :: f32(50)

@(private)
_Smooth :: struct {
    holder: ^Node,
    from:   [2]f32,
    target: [2]f32,
    start:  time.Tick,
}

@(private, thread_local)
_smooth: [dynamic]_Smooth

@(private)
_smooth_index :: proc(holder: ^Node) -> int {
    for entry, i in _smooth {
        if entry.holder == holder do return i
    }
    return -1
}

@(private)
_smooth_forget :: proc(holder: ^Node) {
    if i := _smooth_index(holder); i >= 0 {
        unordered_remove(&_smooth, i)
    }
}

@(private)
_smooth_freed :: proc(n: ^Node, _: rawptr) {
    _smooth_forget(n)
}

@(private)
_smooth_stop :: proc(holder: ^Node) {
    if i := _smooth_index(holder); i >= 0 {
        unordered_remove(&_smooth, i)
        holder->remove_hook(.Before_Free, _smooth_freed)
    }
}

target :: proc(n: ^Node) -> [2]f32 {
    holder := _holder(n)
    if holder == nil do return {}
    if i := _smooth_index(holder); i >= 0 do return _smooth[i].target
    return holder.scroll.offset
}

smooth_to :: proc(n: ^Node, x, y: f32) -> (moved: bool) {
    holder := _holder(n)
    if holder == nil || holder.scroll == nil || holder.scroll.move == nil do return false
    port := holder.scroll
    wanted := [2]f32{clamp(x, 0, port.range.x), clamp(y, 0, port.range.y)}
    if wanted == target(holder) do return false
    now := time.tick_now()
    if i := _smooth_index(holder); i >= 0 {
        _smooth[i].from = port.offset
        _smooth[i].target = wanted
        _smooth[i].start = now
    } else {
        if _smooth == nil do _smooth = make([dynamic]_Smooth, runtime.default_allocator())
        append(&_smooth, _Smooth{holder = holder, from = port.offset, target = wanted, start = now})
        holder->add_hook(.Before_Free, _smooth_freed)
    }
    holder->damage()
    return true
}

smooth_by :: proc(n: ^Node, dx, dy: f32) -> (moved: bool) {
    at := target(n)
    return smooth_to(n, at.x + dx, at.y + dy)
}

@(private)
_animate :: proc(now: time.Tick) {
    for i := len(_smooth) - 1; i >= 0; i -= 1 {
        entry := _smooth[i]
        holder := entry.holder
        t := min(f32(time.duration_seconds(time.tick_diff(entry.start, now))) / SMOOTH_SECONDS, 1)
        eased := 1 - (1 - t) * (1 - t) * (1 - t)
        at := entry.from + (entry.target - entry.from) * eased
        before := holder.scroll.offset
        holder.scroll.move(holder, at.x, at.y)
        if holder.scroll.offset != before do holder->damage()
        if t >= 1 {
            unordered_remove(&_smooth, i)
            holder->remove_hook(.Before_Free, _smooth_freed)
        }
    }
}

@(private)
_tick :: proc(im: ^input.Input_State, now: time.Tick) {
    _hold(im, now)
    _animate(now)
}
