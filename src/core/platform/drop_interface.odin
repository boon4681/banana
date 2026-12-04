package platform

// per OS hook that feed files dragged in from outside into the window
Drop_Interface :: struct #all_or_none {
    enable:  proc(w: ^Window) -> bool, // return false when the platform cant take drops
    disable: proc(w: ^Window),
}
