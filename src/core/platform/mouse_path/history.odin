package mouse_path

// Physical pixels no mouse passes between two events.
@(private = "file")
TOO_FAR :: 8192

// Why moves were taken or left out.
Result :: enum {
    Taken,
    Not_Found,
    Older_Than_Seen,
    Before_Press,
    Too_Far,
}

// `moves[from:to]` lie between the last place
Way :: struct {
    reached: Maybe(int),
    from:    int,
    to:      int,
    result:  Result,
}

find_way :: proc(moves, seen: []Move) -> Way {
    if len(moves) == 0 do return {result = .Not_Found}

    new_moves := moves[:count_new(moves, seen)]
    if len(new_moves) == 0 {
        return _nothing_new(moves[0], seen[0])
    }

    reached := _first_visit(new_moves)
    from := reached + 1
    to := len(new_moves)
    if _strays(new_moves[from:to], new_moves[0]) {
        return {reached = reached, result = .Too_Far}
    }

    return {reached = reached, from = from, to = to, result = .Taken}
}

@(private = "file")
_nothing_new :: proc(newest, last_seen: Move) -> Way {
    if newest == last_seen || _earlier(newest.time, last_seen.time) {
        return {result = .Older_Than_Seen}
    }
    return {reached = 0, result = .Not_Found}
}

count_new :: proc(moves, seen: []Move) -> int {
    if len(moves) == 0 do return 0
    if len(seen) == 0 do return 1

    for _, i in moves {
        if _starts_with(moves[i:], seen) {
            return i
        }
    }

    if _all_later(moves, seen[0].time) {
        return len(moves)
    }
    return 0
}

@(private = "file")
_starts_with :: proc(moves, seen: []Move) -> bool {
    for i in 0 ..< min(len(moves), len(seen)) {
        if moves[i] != seen[i] {
            return false
        }
    }
    return true
}

@(private = "file")
_all_later :: proc(moves: []Move, time: u32) -> bool {
    if time == 0 || moves[0].time == time {
        return false
    }

    for move, i in moves {
        if move.time == 0 || _earlier(move.time, time) {
            return false
        }
        if i > 0 && _earlier(moves[i - 1].time, move.time) {
            return false
        }
    }
    return true
}

@(private = "file")
_first_visit :: proc(moves: []Move) -> int {
    #reverse for move, i in moves {
        if move.x == moves[0].x && move.y == moves[0].y {
            return i
        }
    }
    return 0
}

@(private = "file")
_strays :: proc(moves: []Move, from: Move) -> bool {
    for move in moves {
        if abs(move.x - from.x) > TOO_FAR || abs(move.y - from.y) > TOO_FAR {
            return true
        }
    }
    return false
}

@(private)
_earlier :: proc(a, b: u32) -> bool {
    return i32(a - b) < 0
}
