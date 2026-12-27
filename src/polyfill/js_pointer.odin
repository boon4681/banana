#+build js
package polyfill

foreign import banana_env "banana_env"

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    pointer_capture :: proc(canvas: string, pointer_id: i32) ---
}

// Sends the pointer's events to the canvas until its buttons are up, also from outside the page.
capture_pointer :: proc(canvas: string, pointer_id: int) {
    pointer_capture(canvas, i32(pointer_id))
}
