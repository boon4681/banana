#+build !windows
package raw_mouse

@(private)
sync :: proc() {}

@(private)
read :: proc() {}

RAW_MOUSE :: Raw_Mouse_Interface {
    sync,
    read,
}
