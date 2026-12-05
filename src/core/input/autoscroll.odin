package input

import "core:time"

AUTOSCROLL_BUTTON    :: 2
AUTOSCROLL_DEAD_ZONE :: f32(12)
AUTOSCROLL_RATE      :: f32(10)
AUTOSCROLL_MAX       :: f32(6000)

Autoscroll_State :: struct {
    holder:    ^Node,
    anchor:    [2]f32,
    held:      bool,
    moved:     bool,
    last_tick: time.Tick,
    eat_up:    Maybe(int),
}

Autoscroll_Step: proc(holder: ^Node, dx, dy: f32) -> bool

autoscroll_active :: proc(im: ^Input_State) -> bool {
    return im.autoscroll.holder != nil
}

autoscroll_stop :: proc(im: ^Input_State) -> bool {
    if im.autoscroll.holder == nil do return false
    eat_up := im.autoscroll.eat_up
    im.autoscroll = {eat_up = eat_up}
    return true
}

@(private)
_autoscroll_holder :: proc(from: ^Node) -> ^Node {
    for at := from; at != nil; at = at.parent {
        port := at.scroll
        if port == nil || port.move == nil do continue
        if (port.range.x > 0 && !port.hidden[0]) || (port.range.y > 0 && !port.hidden[1]) do return at
    }
    return nil
}

@(private)
_autoscroll_begin :: proc(im: ^Input_State, target: ^Node) -> bool {
    holder := _autoscroll_holder(target)
    if holder == nil do return false
    im.autoscroll = {
        holder = holder,
        anchor = {im.mouse_x, im.mouse_y},
        held   = true,
    }
    return true
}

@(private)
_autoscroll_press :: proc(im: ^Input_State, button: int) -> (eaten: bool) {
    a := &im.autoscroll
    if a.holder == nil || a.held do return false
    autoscroll_stop(im)
    a.eat_up = button
    return true
}

@(private)
_autoscroll_release :: proc(im: ^Input_State, button: int) -> (eaten: bool) {
    a := &im.autoscroll
    if eat, ok := a.eat_up.?; ok && eat == button {
        a.eat_up = nil
        return true
    }
    if a.holder == nil || !a.held || button != AUTOSCROLL_BUTTON do return false
    a.held = false
    if a.moved do autoscroll_stop(im)
    return true
}

@(private)
_autoscroll_speed :: proc(distance: f32) -> f32 {
    past := abs(distance) - AUTOSCROLL_DEAD_ZONE
    if past <= 0 do return 0
    speed := min(past * AUTOSCROLL_RATE, AUTOSCROLL_MAX)
    return speed if distance > 0 else -speed
}

autoscroll_tick :: proc(im: ^Input_State, now: time.Tick) {
    a := &im.autoscroll
    if a.holder == nil do return
    distance := [2]f32{im.mouse_x, im.mouse_y} - a.anchor
    if a.held && (abs(distance.x) > AUTOSCROLL_DEAD_ZONE || abs(distance.y) > AUTOSCROLL_DEAD_ZONE) {
        a.moved = true
    }
    seconds: f32
    if a.last_tick != {} do seconds = min(f32(time.duration_seconds(time.tick_diff(a.last_tick, now))), 0.05)
    a.last_tick = now
    speed := [2]f32{_autoscroll_speed(distance.x), _autoscroll_speed(distance.y)}
    if speed == 0 || seconds == 0 || Autoscroll_Step == nil do return
    Autoscroll_Step(a.holder, speed.x * seconds, speed.y * seconds)
}
