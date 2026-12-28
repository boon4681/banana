#+build windows
package mouse_path

import win32 "core:sys/windows"

@(private = "file")
GMMP_USE_DISPLAY_POINTS :: 1

foreign import user32 "system:User32.lib"
@(private = "file", default_calling_convention = "system")
foreign user32 {
    GetMouseMovePointsEx :: proc(size: win32.UINT, find: ^Move, out: [^]Move, count: win32.INT, resolution: win32.DWORD) -> win32.INT ---
}

@(private="file")
desktop_bounds :: proc() -> Desktop_Bounds {
    return {
        x = win32.GetSystemMetrics(win32.SM_XVIRTUALSCREEN),
        y = win32.GetSystemMetrics(win32.SM_YVIRTUALSCREEN),
        w = win32.GetSystemMetrics(win32.SM_CXVIRTUALSCREEN),
        h = win32.GetSystemMetrics(win32.SM_CYVIRTUALSCREEN),
    }
}

// The moves up to the one that brought the mouse to `at`, in physical pixels of the screen.
@(private="file")
moves_to :: proc(at: [2]i32, buffer: []Move) -> []Move {
    desktop := desktop_bounds()
    moves := _ask(at, buffer)
    if len(moves) == 0 do moves = _ask(bounds_wrap(at, desktop), buffer)

    for &move, i in moves {
        move = bounds_unwrap(move, desktop)
        // Whatever else is wrong with a list, the mouse was never off the screens.
        if !bounds_contains(desktop, move) do return moves[:i]
    }
    return moves
}

// Windows keeps 16 bits of a place, which is negative on a screen left of or above the main one.
@(private = "file")
_ask :: proc(place: [2]i32, buffer: []Move) -> []Move {
    find := Move{x = place.x & 0xFFFF, y = place.y & 0xFFFF}
    count := GetMouseMovePointsEx(size_of(Move), &find, raw_data(buffer), i32(len(buffer)), GMMP_USE_DISPLAY_POINTS)
    // -1 when the place is not in the list.
    if count <= 0 do return nil
    for &move in buffer[:count] do move.x, move.y = i32(i16(move.x)), i32(i16(move.y))
    return buffer[:count]
}

MOUSE_PATH :: Mouse_Path_Interface {
    desktop_bounds,
    moves_to
}
