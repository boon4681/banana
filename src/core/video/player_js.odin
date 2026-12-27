#+build js
package core_video

import "src:polyfill"

Player :: struct {
    id:      u32,
    output:  Output,
    paused:  bool,
    shown:   int,
}

player_open :: proc(source: Source, output: Output, device: rawptr = nil, wake: proc(user: rawptr) = nil, wake_user: rawptr = nil) -> ^Player {
    p := new(Player)
    p.output = output
    p.paused = true
    switch s in source {
    case string:
        p.id = polyfill.web_video_open(s, wake, wake_user)
    case []u8:
        p.id = polyfill.web_video_open(s, wake, wake_user)
    }
    return p
}

player_close :: proc(p: ^Player) {
    if p == nil do return
    if p.id != 0 do polyfill.web_video_close(p.id)
    free(p)
}

player_state :: proc(p: ^Player) -> (State, Info, Error) {
    if p.id == 0 do return .Failed, {}, .Empty_Input
    switch polyfill.web_video_state(p.id) {
    case .Opening:
        return .Opening, {}, .None
    case .Failed:
        return .Failed, {}, .Unsupported_Codec
    case .Ready:
    }
    width, height := polyfill.web_video_size(p.id)
    info := Info {
        width     = width,
        height    = height,
        duration  = polyfill.web_video_duration(p.id),
        has_video = width > 0 && height > 0,
        has_audio = true,
    }
    return .Ready, info, .None
}

player_play :: proc(p: ^Player) {
    p.paused = false
    polyfill.web_video_play(p.id)
}

player_pause :: proc(p: ^Player) {
    p.paused = true
    polyfill.web_video_pause(p.id)
}

player_is_paused :: proc(p: ^Player) -> bool {
    return p.paused
}

player_seek :: proc(p: ^Player, seconds: f64) {
    polyfill.web_video_seek(p.id, max(seconds, 0))
    if !p.paused do polyfill.web_video_play(p.id)
}

player_time :: proc(p: ^Player) -> f64 {
    return polyfill.web_video_time(p.id)
}

player_set_volume :: proc(p: ^Player, volume: f32) {
    polyfill.web_video_set_volume(p.id, volume)
}

player_set_muted :: proc(p: ^Player, muted: bool) {
    polyfill.web_video_set_muted(p.id, muted)
}

player_frame :: proc(p: ^Player) -> (frame: Frame, changed: bool) {
    _, fresh := polyfill.web_video_take_frame(p.id)
    if fresh do p.shown += 1
    return Frame{surface = rawptr(uintptr(p.id))}, fresh
}

player_quality :: proc(p: ^Player) -> (shown, dropped: int) {
    return p.shown, polyfill.web_video_dropped(p.id)
}

player_ended :: proc(p: ^Player) -> bool {
    return polyfill.web_video_ended(p.id)
}
