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
    vel:    [2]f32, // initial velocity in px/s (preserves momentum across repeated wheel ticks)
    start:  time.Tick,
}

@(private = "file")
_hermite_pos :: proc(from, target, vel: [2]f32, t: f32) -> [2]f32 {
    t2 := t * t
    t3 := t2 * t
    h00 := 2 * t3 - 3 * t2 + 1
    h10 := t3 - 2 * t2 + t
    h01 := -2 * t3 + 3 * t2
    return from * h00 + (vel * SMOOTH_SECONDS) * h10 + target * h01
}

@(private = "file")
_hermite_vel :: proc(from, target, vel: [2]f32, t: f32) -> [2]f32 {
    t2 := t * t
    dh00 := 6 * t2 - 6 * t
    dh10 := 3 * t2 - 4 * t + 1
    dh01 := -6 * t2 + 6 * t
    return ((from - target) * dh00 + (vel * SMOOTH_SECONDS) * dh10) / SMOOTH_SECONDS
}

@(private = "file")
_clamp_vel :: proc(v, delta: [2]f32) -> [2]f32 {
    out := v
    max_v := delta * (3.0 / SMOOTH_SECONDS)
    for axis in 0 ..< 2 {
        d := delta[axis]
        if d == 0 || out[axis] * d <= 0 {
            out[axis] = 0
        } else if abs(out[axis]) > abs(max_v[axis]) {
            out[axis] = max_v[axis]
        }
    }
    return out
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
        cur := _smooth[i]
        elapsed := f32(time.duration_seconds(time.tick_diff(cur.start, now)))
        t := clamp(elapsed / SMOOTH_SECONDS, 0, 1)
        delta := wanted - port.offset
        vel: [2]f32
        if t <= 0 && port.offset == cur.from {
            // Multiple wheel ticks before the first animation frame: treat as a fresh impulse.
            vel = delta * (3.0 / SMOOTH_SECONDS)
        } else {
            vel = _clamp_vel(_hermite_vel(cur.from, cur.target, cur.vel, t), delta)
        }
        _smooth[i].from = port.offset
        _smooth[i].target = wanted
        _smooth[i].vel = vel
        _smooth[i].start = now
    } else {
        if _smooth == nil do _smooth = make([dynamic]_Smooth, runtime.default_allocator())
        delta := wanted - port.offset
        // Initial velocity 3*delta/T makes the cubic Hermite identical to ease-out cubic 1-(1-t)^3.
        vel := delta * (3.0 / SMOOTH_SECONDS)
        append(&_smooth, _Smooth{holder = holder, from = port.offset, target = wanted, vel = vel, start = now})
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
        if i >= len(_smooth) do continue
        entry := _smooth[i]
        holder := entry.holder
        t := clamp(f32(time.duration_seconds(time.tick_diff(entry.start, now))) / SMOOTH_SECONDS, 0, 1)
        at := entry.target if t >= 1 else _hermite_pos(entry.from, entry.target, entry.vel, t)
        before := holder.scroll.offset
        holder.scroll.move(holder, at.x, at.y)
        moved := holder.scroll.offset != before
        if t >= 1 {
            unordered_remove(&_smooth, i)
            holder->remove_hook(.Before_Free, _smooth_freed)
        }
        if moved do _moved(holder)
    }
}

@(private)
_tick :: proc(im: ^input.Input_State, now: time.Tick) {
    _hold(im, now)
    _animate(now)
}
