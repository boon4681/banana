#+build js
package polyfill

foreign import banana_env "banana_env"

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    color_scheme_dark :: proc() -> bool ---
}

prefers_dark :: proc() -> bool {
    return color_scheme_dark()
}
