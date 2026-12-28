package mouse_path

Mouse_Path_Interface :: struct {
    desktop_bounds: proc () -> Desktop_Bounds,
    moves_to:       proc(at: [2]i32, buffer: []Move) -> []Move
}

desktop_bounds :: proc () -> Desktop_Bounds {
    return MOUSE_PATH.desktop_bounds()
}

moves_to :: proc(at: [2]i32, buffer: []Move) -> []Move {
    return MOUSE_PATH.moves_to(at, buffer)
}
