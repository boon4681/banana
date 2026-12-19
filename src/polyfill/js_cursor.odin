#+build js
package polyfill

foreign import banana_env "banana_env"

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    cursor_set :: proc(canvas: string, cursor: string) ---
}

set_cursor :: proc(canvas: string, cursor: string) {
    cursor_set(canvas, cursor)
}
