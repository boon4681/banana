package video

import "core:slice"
import "core:strings"
import "core:time"
import "src:core/asset"
import "src:core/common"
import "src:core/layout"
import "src:core/node"
import "src:core/painter"
import "src:core/platform"
import "src:core/render"
import core_video "src:core/video"
import "src:ui/img"

BANANA_COMPONENT      :: true
BANANA_COMPONENT_TYPE :: ^Video_Node

@(private="file")
TIMEUPDATE_INTERVAL :: 250 * time.Millisecond

VIDEO_PATH :: #config(BANANA_VIDEO_PATH, "auto")

Fit :: img.Fit

Video_Style :: struct {
    using base: Style,
    tint:     Color,
    fit:      Fit,
    controls: [Controls_Part]Controls_Part_Style,
}

Error :: core_video.Error

Video_Node :: struct {
    using node: Node,
    style:        proc(self: ^Video_Node) -> ^Video_Style,
    set_src:      proc(self: ^Video_Node, src: string),
    set_bytes:    proc(self: ^Video_Node, encoded: []u8) -> Error,
    get_src:      proc(self: ^Video_Node) -> string,
    set_poster:   proc(self: ^Video_Node, src: string),
    get_error:    proc(self: ^Video_Node) -> Error,

    play:         proc(self: ^Video_Node),
    pause:        proc(self: ^Video_Node),
    is_paused:    proc(self: ^Video_Node) -> bool,
    seek:         proc(self: ^Video_Node, seconds: f64),
    current_time: proc(self: ^Video_Node) -> f64,
    duration:     proc(self: ^Video_Node) -> f64,
    set_autoplay: proc(self: ^Video_Node, autoplay: bool),
    set_loop:     proc(self: ^Video_Node, loop: bool),
    set_muted:    proc(self: ^Video_Node, muted: bool),
    set_volume:   proc(self: ^Video_Node, volume: f32),
    video_size:   proc(self: ^Video_Node) -> (w, h: int),
    playback_quality: proc(self: ^Video_Node) -> (shown, dropped: int),
    set_controls:     proc(self: ^Video_Node, controls: bool),
    request_fullscreen: proc(self: ^Video_Node),
    exit_fullscreen:  proc(self: ^Video_Node),
    is_fullscreen:    proc(self: ^Video_Node) -> bool,

    onloadedmetadata: proc(self: ^Video_Node),
    onplay:           proc(self: ^Video_Node),
    onpause:          proc(self: ^Video_Node),
    ontimeupdate:     proc(self: ^Video_Node),
    onended:          proc(self: ^Video_Node),
    onerror:          proc(self: ^Video_Node),
}

@(private="file")
_Surface_View :: struct {
    surface: rawptr,
    luma:    ^render.Image,
    chroma:  ^render.Image,
}

@(private)
_Video_Data :: struct {
    controls: _Controls,
    src:     string,
    bytes:   []u8,
    pending: bool,
    player:  ^core_video.Player,
    info:    core_video.Info,
    err:     Error,
    window:  ^platform.Window,
    output:  core_video.Output,
    frame:   ^render.Image,
    luma:    ^render.Image,
    chroma:  ^render.Image,
    views:   [dynamic]_Surface_View,
    shown:   _Surface_View,

    poster_src:     string,
    poster_bytes:   []u8,
    poster_pending: bool,
    poster_request: asset.Request,
    poster:         ^render.Image,

    autoplay: bool,
    loop:     bool,
    muted:    bool,
    volume:   f32,
    paused:   bool,

    ready:       bool,
    failed:      bool,
    ended:       bool,
    played:      bool,
    last_update: time.Tick,
}

New :: proc {_new_src_bytes, _new_src_string}

@(private="file")
_new_src_bytes :: proc(
    src: []u8,
    poster: string = "",
    autoplay: bool = false,
    loop: bool = false,
    muted: bool = false,
    controls: bool = false,
    style: Video_Style = {},
    key: Maybe(string) = nil,
) -> ^Video_Node {
    n := _new(style, key, autoplay, loop, muted, controls)
    _set_bytes(n, src)
    if poster != "" do _set_poster_string(n, poster)
    return n
}

@(private="file")
_new_src_string :: proc(
    src: string = "",
    poster: string = "",
    autoplay: bool = false,
    loop: bool = false,
    muted: bool = false,
    controls: bool = false,
    style: Video_Style = {},
    key: Maybe(string) = nil,
) -> ^Video_Node {
    n := _new(style, key, autoplay, loop, muted, controls)
    _set_src_string(n, src)
    if poster != "" do _set_poster_string(n, poster)
    return n
}

@(private="file")
_new :: proc(style: Video_Style, key: Maybe(string), autoplay, loop, muted, controls: bool) -> ^Video_Node {
    n := new(Video_Node)
    node.Init(n, key)
    n.style = _get_style
    n.set_src = _set_src_string
    n.set_bytes = _set_bytes
    n.get_src = _get_src
    n.set_poster = _set_poster_string
    n.get_error = _get_error
    n.play = _play
    n.pause = _pause
    n.is_paused = _is_paused
    n.seek = _seek
    n.current_time = _current_time
    n.duration = _duration
    n.set_autoplay = _set_autoplay
    n.set_loop = _set_loop
    n.set_muted = _set_muted
    n.set_volume = _set_volume
    n.video_size = _video_size
    n.playback_quality = _playback_quality
    n.set_controls = _set_controls
    n.request_fullscreen = _enter_fullscreen
    n.exit_fullscreen = _leave_fullscreen
    n.is_fullscreen = _is_fullscreen
    d := new(_Video_Data)
    d.autoplay = autoplay
    d.loop = loop
    d.muted = muted
    d.volume = 1
    d.paused = true
    n.data = d
    st := style
    if st.tint == {} do st.tint = common.COLOR_WHITE
    if st.controls == {} do st.controls = CONTROLS_DEFAULTS
    node.Set_Style(auto_cast(n), new_clone(st))
    node.Init_Style(auto_cast(n))
    n.draw = transmute(proc(self: ^Node))_draw
    n.process = transmute(proc(self: ^Node))_process
    n.on_awake = transmute(proc(self: ^Node))_awake
    n.on_free = transmute(proc(self: ^Node))_free
    n.measure = transmute(node.MeasureCallback)_measure
    n->apply_measure()
    _controls_init(n)
    if controls do _set_controls(n, true)
    return n
}

@(private)
_data :: proc(n: ^Video_Node) -> ^_Video_Data {
    return auto_cast(n.data)
}

@(private="file")
_get_style :: proc(n: ^Video_Node) -> ^Video_Style {
    n->damage()
    return auto_cast(n._internal_style)
}

set_src :: proc {_set_src_string, _set_src_bytes}

set_poster :: proc {_set_poster_string, _set_poster_bytes}

set_controls :: proc(n: ^Video_Node, controls: bool) {
    _set_controls(n, controls)
}

@(private="file")
_set_src_bytes :: proc(n: ^Video_Node, src: []u8) {
    _set_bytes(n, src)
}

@(private="file")
_set_src_string :: proc(n: ^Video_Node, src: string) {
    d := _data(n)
    _close(n)
    delete(d.src)
    delete(d.bytes)
    d.bytes = nil
    d.src = strings.clone(src)
    d.pending = src != ""
    _open(n)
    n->dirty()
}

@(private="file")
_set_bytes :: proc(n: ^Video_Node, encoded: []u8) -> Error {
    d := _data(n)
    _close(n)
    delete(d.src)
    delete(d.bytes)
    d.src = ""
    d.bytes = nil
    if len(encoded) == 0 {
        d.err = .Empty_Input
        d.pending = false
        return d.err
    }
    d.bytes = slice.clone(encoded)
    d.pending = true
    _open(n)
    n->dirty()
    return .None
}

@(private="file")
_set_poster_string :: proc(n: ^Video_Node, src: string) {
    d := _data(n)
    asset.cancel(&d.poster_request)
    delete(d.poster_src)
    delete(d.poster_bytes)
    d.poster_bytes = nil
    d.poster_src = strings.clone(src)
    d.poster_pending = src != ""
    if src == "" do _release_poster(d)
    _load_poster(n)
    n->dirty()
}

@(private="file")
_set_poster_bytes :: proc(n: ^Video_Node, encoded: []u8) {
    d := _data(n)
    asset.cancel(&d.poster_request)
    delete(d.poster_src)
    delete(d.poster_bytes)
    d.poster_src = ""
    d.poster_bytes = slice.clone(encoded)
    d.poster_pending = len(encoded) > 0
    if len(encoded) == 0 do _release_poster(d)
    _load_poster(n)
    n->dirty()
}

@(private="file")
_get_src :: proc(n: ^Video_Node) -> string {
    return _data(n).src
}

@(private="file")
_get_error :: proc(n: ^Video_Node) -> Error {
    return _data(n).err
}

@(private)
_play :: proc(n: ^Video_Node) {
    d := _data(n)
    if !d.paused do return
    d.paused = false
    if d.ended {
        d.ended = false
        if d.player != nil do core_video.player_seek(d.player, 0)
    }
    if d.player != nil && d.ready do core_video.player_play(d.player)
    d.last_update = time.tick_now()
    if n.onplay != nil do n->onplay()
}

@(private)
_pause :: proc(n: ^Video_Node) {
    d := _data(n)
    if d.paused do return
    d.paused = true
    if d.player != nil do core_video.player_pause(d.player)
    if n.onpause != nil do n->onpause()
}

@(private="file")
_is_paused :: proc(n: ^Video_Node) -> bool {
    return _data(n).paused
}

@(private)
_seek :: proc(n: ^Video_Node, seconds: f64) {
    d := _data(n)
    if d.player == nil do return
    d.ended = false
    core_video.player_seek(d.player, seconds)
    if n.ontimeupdate != nil do n->ontimeupdate()
}

@(private)
_current_time :: proc(n: ^Video_Node) -> f64 {
    d := _data(n)
    if d.player == nil || !d.ready do return 0
    t := core_video.player_time(d.player)
    if d.info.duration > 0 do t = min(t, d.info.duration)
    return max(t, 0)
}

@(private="file")
_duration :: proc(n: ^Video_Node) -> f64 {
    return _data(n).info.duration
}

@(private="file")
_set_autoplay :: proc(n: ^Video_Node, autoplay: bool) {
    _data(n).autoplay = autoplay
}

@(private="file")
_set_loop :: proc(n: ^Video_Node, loop: bool) {
    _data(n).loop = loop
}

@(private)
_set_muted :: proc(n: ^Video_Node, muted: bool) {
    d := _data(n)
    d.muted = muted
    if d.player != nil do core_video.player_set_muted(d.player, muted)
}

@(private)
_set_volume :: proc(n: ^Video_Node, volume: f32) {
    d := _data(n)
    d.volume = clamp(volume, 0, 1)
    if d.player != nil do core_video.player_set_volume(d.player, d.volume)
}

@(private="file")
_playback_quality :: proc(n: ^Video_Node) -> (shown, dropped: int) {
    d := _data(n)
    if d.player == nil do return 0, 0
    return core_video.player_quality(d.player)
}

@(private="file")
_video_size :: proc(n: ^Video_Node) -> (w, h: int) {
    d := _data(n)
    return d.info.width, d.info.height
}

@(private="file")
_wake :: proc(user: rawptr) {
    platform.request_frame(cast(^platform.Window)user)
}

@(private="file")
_open :: proc(n: ^Video_Node) {
    d := _data(n)
    if !d.pending do return
    w := layout.get_window(auto_cast(n))
    if w == nil do return
    d.pending = false
    d.window = w
    d.err = .None
    device: rawptr
    d.output, device = _choose_output(w)
    if d.bytes != nil {
        d.player = core_video.player_open(d.bytes, d.output, device, _wake, w)
    } else {
        d.player = core_video.player_open(d.src, d.output, device, _wake, w)
    }
    core_video.player_set_volume(d.player, d.volume)
    core_video.player_set_muted(d.player, d.muted)
}

@(private="file")
_close :: proc(n: ^Video_Node) {
    d := _data(n)
    if d.player != nil {
        core_video.player_close(d.player)
        d.player = nil
    }
    for image in ([]^^render.Image{&d.frame, &d.luma, &d.chroma}) {
        if image^ == nil do continue
        platform.free_image(d.window, image^)
        image^ = nil
    }
    for view in d.views {
        platform.free_image(d.window, view.luma)
        platform.free_image(d.window, view.chroma)
    }
    delete(d.views)
    d.views = nil
    d.shown = {}
    d.info = {}
    d.ready = false
    d.failed = false
    d.ended = false
    d.played = false
}

@(private="file")
_load_poster :: proc(n: ^Video_Node) {
    d := _data(n)
    if !d.poster_pending do return
    if layout.get_window(auto_cast(n)) == nil do return
    d.poster_pending = false
    if d.poster_bytes != nil {
        _decode_poster(n, d.poster_bytes)
        return
    }
    asset.begin(&d.poster_request, d.poster_src, _poster_wake, n)
    _finish_poster_request(n)
}

// The node, not its window: the node can be moved while the file loads, and it
// cancels the request when freed.
@(private="file")
_poster_wake :: proc(user: rawptr) {
    if w := layout.get_window(cast(^Video_Node)user); w != nil do platform.request_frame(w)
}

@(private="file")
_finish_poster_request :: proc(n: ^Video_Node) {
    encoded, state := asset.poll(&_data(n).poster_request)
    if state != .Ready do return
    defer delete(encoded)
    _decode_poster(n, encoded)
}

@(private="file")
_decode_poster :: proc(n: ^Video_Node, encoded: []u8) {
    d := _data(n)
    w := layout.get_window(auto_cast(n))
    if w == nil do return
    image, err := platform.load_image_from_bytes(w, encoded)
    if err != .None do return
    _release_poster(d)
    d.poster = image
    d.window = w
    n->dirty()
}

@(private="file")
_release_poster :: proc(d: ^_Video_Data) {
    if d.poster == nil do return
    platform.free_image(d.window, d.poster)
    d.poster = nil
}

@(private="file")
_awake :: proc(n: ^Video_Node) {
    _open(n)
    _load_poster(n)
}

@(private="file")
_process :: proc(n: ^Video_Node) {
    d := _data(n)
    _controls_process(n)
    _finish_poster_request(n)
    if d.player == nil do return

    if !d.ready && !d.failed {
        state, info, err := core_video.player_state(d.player)
        switch state {
        case .Opening:
            return
        case .Failed:
            d.failed = true
            d.err = err
            if n.onerror != nil do n->onerror()
            return
        case .Ready:
            d.ready = true
            d.info = info
            n->dirty()
            if err != .None {
                d.err = err
                if n.onerror != nil do n->onerror()
            }
            if n.onloadedmetadata != nil do n->onloadedmetadata()
            if d.autoplay && d.paused {
                _play(n)
            } else if !d.paused {
                core_video.player_play(d.player)
            }
        }
    }
    if !d.ready do return

    if d.info.has_video {
        frame, changed := core_video.player_frame(d.player)
        if changed {
            _upload(d, frame)
            if !d.paused do d.played = true
            _damage(n)
        }
    }

    if d.paused || d.ended do return
    now := time.tick_now()
    if time.tick_diff(d.last_update, now) >= TIMEUPDATE_INTERVAL {
        d.last_update = now
        if n.ontimeupdate != nil do n->ontimeupdate()
    }
    if core_video.player_ended(d.player) {
        if d.loop {
            core_video.player_seek(d.player, 0)
            return
        }
        d.ended = true
        d.paused = true
        core_video.player_pause(d.player)
        if n.ontimeupdate != nil do n->ontimeupdate()
        if n.onended != nil do n->onended()
    }
}

@(private="file")
_upload :: proc(d: ^_Video_Data, frame: core_video.Frame) {
    width, height := d.info.width, d.info.height
    if frame.surface != nil {
        when ODIN_OS == .JS {
            platform.update_video_image(d.window, &d.frame, frame.surface, width, height)
        } else {
            d.shown = _surface_view(d, frame.surface)
        }
        return
    }
    if frame.bgra != nil {
        _upload_image(d.window, &d.frame, frame.bgra, width, height, .BGRA8)
        return
    }
    chroma_width, chroma_height := core_video.chroma_size(width, height)
    _upload_image(d.window, &d.luma, frame.planes.y, width, height, .R8)
    _upload_image(d.window, &d.chroma, frame.planes.uv, chroma_width, chroma_height, .RG8)
    d.shown = {luma = d.luma, chroma = d.chroma}
}

@(private="file")
_surface_view :: proc(d: ^_Video_Data, surface: rawptr) -> _Surface_View {
    for view in d.views {
        if view.surface == surface do return view
    }
    luma, chroma := platform.wrap_video_surface(d.window, surface, d.info.width, d.info.height)
    view := _Surface_View{surface, luma, chroma}
    append(&d.views, view)
    return view
}

@(private="file")
_upload_image :: proc(w: ^platform.Window, image: ^^render.Image, pixels: []u8, width, height: int, format: render.Pixel_Format) {
    if image^ == nil {
        image^ = platform.create_image_from_pixels(w, pixels, width, height, format)
        return
    }
    platform.update_image_pixels(w, image^, pixels)
}

@(private)
_has_frame :: proc(d: ^_Video_Data) -> bool {
    return d.frame != nil || (d.shown.luma != nil && d.shown.chroma != nil)
}

@(private)
_show_poster :: proc(d: ^_Video_Data) -> bool {
    return d.poster != nil && (!d.played || !_has_frame(d))
}

@(private="file")
_choose_output :: proc(w: ^platform.Window) -> (core_video.Output, rawptr) {
    when ODIN_OS == .JS {
        return .Texture, nil
    } else when VIDEO_PATH == "cpu" {
        return .BGRA, nil
    } else {
        when VIDEO_PATH != "gpu" {
            if device := platform.video_device(w); device != nil do return .Texture, device
        }
        when render.RENDERER_NAME != "nil" {
            if render.RENDERER.supports_format(.RG8) do return .NV12, nil
        }
        return .BGRA, nil
    }
}

@(private="file")
_intrinsic :: proc(d: ^_Video_Data) -> (w, h: f32) {
    if d.ready && d.info.has_video do return f32(d.info.width), f32(d.info.height)
    if d.poster != nil do return f32(d.poster.w), f32(d.poster.h)
    return 0, 0
}

@(private="file")
_measure :: proc(n: ^Video_Node, w: f32, wm: node.MeasureMode, h: f32, hm: node.MeasureMode) -> (ow, oh: f32) {
    iw, ih := _intrinsic(_data(n))
    ow, oh = iw, ih
    if wm == .Exactly do ow = w
    if hm == .Exactly do oh = h
    if wm == .AtMost do ow = min(ow, w)
    if hm == .AtMost do oh = min(oh, h)

    if iw <= 0 || ih <= 0 do return ow, oh

    w_fixed := wm != .Undefined
    h_fixed := hm != .Undefined
    if w_fixed && !h_fixed {
        oh = ow * ih / iw
    } else if h_fixed && !w_fixed {
        ow = oh * iw / ih
    }
    return ow, oh
}

@(private)
_fit_rect :: proc(dst: common.Rect, iw, ih: f32, fit: Fit) -> common.Rect {
    if iw <= 0 || ih <= 0 do return dst

    s: f32
    switch fit {
    case .Fill:       return dst
    case .Contain:    s = min(dst.w / iw, dst.h / ih)
    case .Cover:      s = max(dst.w / iw, dst.h / ih)
    case .None:       s = 1
    case .Scale_Down: s = min(1, min(dst.w / iw, dst.h / ih))
    }

    r := dst
    r.w = iw * s
    r.h = ih * s
    r.x += (dst.w - r.w) * 0.5
    r.y += (dst.h - r.h) * 0.5
    return r
}

@(private="file")
_draw :: proc(n: ^Video_Node) {
    d := _data(n)
    if d.controls.fullscreen do return
    st := cast(^Video_Style)n._internal_style
    p := painter.get()
    radius := node.Resolve_Corner_Radius(n)
    painter.decoration_under(p, n.rect, radius, st.decoration)
    if st.background.a > 0 {
        painter.rect(p, n.rect, st.background, radius)
    } else if d.controls.enabled {
        painter.rect(p, n.rect, BLACK, radius)
    }
    painter.decoration_fill(p, n.rect, node.padding_box(n), radius, st.decoration)
    if st.border_width != 0 do painter.border_sides(p, n.rect, st.border_color, st.border_width, radius)
    _draw_media(n, n.rect, st.fit)
    _draw_controls(n, n.rect)
    painter.decoration_over(p, n.rect, radius, st.decoration)
}

@(private="file")
_free :: proc(n: ^Video_Node) {
    d := _data(n)
    _controls_free(n)
    _close(n)
    asset.cancel(&d.poster_request)
    _release_poster(d)
    delete(d.src)
    delete(d.bytes)
    delete(d.poster_src)
    delete(d.poster_bytes)
    free(d)
    free(n._internal_style)
}
