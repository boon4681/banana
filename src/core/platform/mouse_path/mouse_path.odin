package mouse_path

REMEMBERED :: 64

Desktop_Bounds :: struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
}

// windows write straight into this, so the fields must stay the same as MOUSEMOVEPOINT
Move :: struct {
    x:     i32,
    y:     i32,
    time:  u32,
    extra: uintptr,
}

State :: struct {
    seen:       [2]Move,
    seen_count: int,
    press_time: Maybe(u32),
    points:     [REMEMBERED][2]f32,
    report:     Report,
}

Report :: struct {
    moves:  [REMEMBERED][2]f32,
    times:  [REMEMBERED]u32,
    count:  int,
    from:   int,
    to:     int,
    result: Result,
    queued: bool,
}

start :: proc(s: ^State, moves: []Move) {
    forget(s)
    if len(moves) == 0 do return
    s.press_time = moves[0].time
    _remember(s, moves)
}

forget :: proc(s: ^State) {
    s.seen_count = 0
    s.press_time = nil
    s.report = {}
}

// get the points the mouse passed since the last call, `moves` is newest first but the result is oldest first.
// the next call write over the result, so copy it if you want to keep it
take :: proc(s: ^State, moves: []Move, place: [2]f32, scale: f32, queued: [][2]f32 = nil) -> [][2]f32 {
    way := find_way(moves, s.seen[:s.seen_count])
    _report(s, moves, way, place, scale)
    if reached, ok := way.reached.?; ok do _remember(s, moves[reached:])

    if way.from == way.to {
        s.report.queued = len(queued) > 0
        return queued
    }
    path := s.points[:way.to - way.from]
    for &point, i in path do point = s.report.moves[way.to - 1 - i]
    return path
}

@(private = "file")
_report :: proc(s: ^State, moves: []Move, way: Way, place: [2]f32, scale: f32) {
    r := &s.report
    r^ = {count = len(moves), from = way.from, to = way.to, result = way.result}
    for move, i in moves {
        offset := [2]f32{f32(move.x - moves[0].x), f32(move.y - moves[0].y)}
        r.moves[i] = place + offset / scale
        r.times[i] = move.time
    }
    pressed_at, pressed := s.press_time.?
    if pressed && way.result == .Older_Than_Seen && _earlier(moves[0].time, pressed_at) do r.result = .Before_Press
}

@(private = "file")
_remember :: proc(s: ^State, moves: []Move) {
    s.seen_count = copy(s.seen[:], moves)
}

// on a virtual machine or remote desktop, windows can remember a point one whole desktop too far left or up
// so a 878 high desktop give -408 when the mouse was really at 470
bounds_wrap :: proc(place: [2]i32, desktop: Desktop_Bounds) -> [2]i32 {
    out := place
    if place.x - desktop.x >= desktop.w / 2 do out.x -= desktop.w
    if place.y - desktop.y >= desktop.h / 2 do out.y -= desktop.h
    return out
}

bounds_unwrap :: proc(move: Move, desktop: Desktop_Bounds) -> Move {
    out := move
    if move.x < desktop.x do out.x += desktop.w
    if move.y < desktop.y do out.y += desktop.h
    return out
}

bounds_contains :: proc(desktop: Desktop_Bounds, move: Move) -> bool {
    return move.x >= desktop.x && move.x < desktop.x + desktop.w &&
           move.y >= desktop.y && move.y < desktop.y + desktop.h
}
