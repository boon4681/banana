#+build js
package polyfill

foreign import banana_env "banana_env"

Web_Video_State :: enum i32 {
    Opening,
    Ready,
    Failed,
}

Web_Video_Wake :: proc(user: rawptr)

@(private = "file")
Video_Waker :: struct {
    wake: Web_Video_Wake,
    user: rawptr,
}

@(private = "file")
_wakers: map[u32]Video_Waker

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    video_open_url :: proc(url: string) -> u32 ---

    @(private = "file")
    video_open_bytes :: proc(data: []u8) -> u32 ---

    @(private = "file")
    video_close :: proc(id: u32) ---

    @(private = "file")
    video_state :: proc(id: u32) -> Web_Video_State ---

    @(private = "file")
    video_width :: proc(id: u32) -> i32 ---

    @(private = "file")
    video_height :: proc(id: u32) -> i32 ---

    @(private = "file")
    video_duration :: proc(id: u32) -> f64 ---

    @(private = "file")
    video_play :: proc(id: u32) ---

    @(private = "file")
    video_pause :: proc(id: u32) ---

    @(private = "file")
    video_seek :: proc(id: u32, seconds: f64) ---

    @(private = "file")
    video_time :: proc(id: u32) -> f64 ---

    @(private = "file")
    video_ended :: proc(id: u32) -> bool ---

    @(private = "file")
    video_set_volume :: proc(id: u32, volume: f32) ---

    @(private = "file")
    video_set_muted :: proc(id: u32, muted: bool) ---

    @(private = "file")
    video_take_frame :: proc(id: u32) -> i32 ---

    @(private = "file")
    video_dropped :: proc(id: u32) -> i32 ---

    @(private = "file")
    video_upload :: proc(id: u32, canvas: string) -> bool ---
}

web_video_open :: proc(source: union{string, []u8}, wake: Web_Video_Wake, user: rawptr) -> u32 {
    id: u32
    switch s in source {
    case string:
        id = video_open_url(s)
    case []u8:
        id = video_open_bytes(s)
    }
    if id != 0 && wake != nil do _wakers[id] = {wake, user}
    return id
}

web_video_close :: proc(id: u32) {
    delete_key(&_wakers, id)
    video_close(id)
}

web_video_state :: proc(id: u32) -> Web_Video_State {
    return video_state(id)
}

web_video_size :: proc(id: u32) -> (width, height: int) {
    return int(video_width(id)), int(video_height(id))
}

web_video_duration :: proc(id: u32) -> f64 {
    return video_duration(id)
}

web_video_play :: proc(id: u32) {
    video_play(id)
}

web_video_pause :: proc(id: u32) {
    video_pause(id)
}

web_video_seek :: proc(id: u32, seconds: f64) {
    video_seek(id, seconds)
}

web_video_time :: proc(id: u32) -> f64 {
    return video_time(id)
}

web_video_ended :: proc(id: u32) -> bool {
    return video_ended(id)
}

web_video_set_volume :: proc(id: u32, volume: f32) {
    video_set_volume(id, volume)
}

web_video_set_muted :: proc(id: u32, muted: bool) {
    video_set_muted(id, muted)
}

web_video_take_frame :: proc(id: u32) -> (presented: int, changed: bool) {
    count := video_take_frame(id)
    return int(max(count, 0)), count > 0
}

web_video_dropped :: proc(id: u32) -> int {
    return int(video_dropped(id))
}

web_video_upload :: proc(id: u32, canvas: string) -> bool {
    return video_upload(id, canvas)
}

@(export)
banana_video_wake :: proc(id: u32) {
    waker, ok := _wakers[id]
    if !ok do return
    waker.wake(waker.user)
}
