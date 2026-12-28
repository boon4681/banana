#+build !windows
package mouse_path

// These systems hand on every move, or tell nothing about those they joined.
@(private="file")
desktop_bounds :: proc() -> Desktop_Bounds {
    return {}
}

@(private="file")
moves_to :: proc(at: [2]i32, buffer: []Move) -> []Move {
    return nil
}

MOUSE_PATH :: Mouse_Path_Interface {
    desktop_bounds,
    moves_to
}
