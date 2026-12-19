#+build js
package polyfill

foreign import banana_env "banana_env"

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    fullscreen_set :: proc(fullscreen: bool) ---

    @(private = "file")
    fullscreen_active :: proc() -> bool ---
}

set_fullscreen :: proc(fullscreen: bool) {
    fullscreen_set(fullscreen)
}

is_fullscreen :: proc() -> bool {
    return fullscreen_active()
}
