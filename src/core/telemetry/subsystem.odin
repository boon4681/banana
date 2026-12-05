package telemetry

Subsystem :: enum u8 {
    Nodes,
    Style,
    Text,
    Layout,
    Image,
    SVG,
    Render,
    Events,
    Components,
    User_Code,
    Odin_Library,
    Inspector,
}

@(private = "file")
Subsystem_Dir :: struct {
    dir:       string,
    subsystem: Subsystem,
}

@(private = "file")
SUBSYSTEM_DIRS := [?]Subsystem_Dir{
    {"src/core/inspector/", .Inspector},
    {"src/core/telemetry/", .Inspector},
    {"src/core/style/", .Style},
    {"src/core/text/", .Text},
    {"src/ui/text_node/", .Text},
    {"src/ui/textarea/", .Text},
    {"src/ui/input/", .Text},
    {"src/harfbuzz/", .Text},
    {"src/sheenbidi/", .Text},
    {"src/textbreak/", .Text},
    {"src/msdfgen/", .Text},
    {"src/core/layout/", .Layout},
    {"src/yoga/", .Layout},
    {"src/ui/img/", .Image},
    {"src/webp/", .Image},
    {"src/core/svg/", .SVG},
    {"src/ui/svg_node/", .SVG},
    {"src/lunasvg/", .SVG},
    {"src/core/painter/", .Render},
    {"src/core/render/", .Render},
    {"src/core/paint/", .Render},
    {"src/core/redraw/", .Render},
    {"src/core/platform/", .Render},
    {"src/core/events/", .Events},
    {"src/core/input/", .Events},
    {"src/core/eventloop/", .Events},
    {"src/core/hit_test/", .Events},
    {"src/core/signal/", .Events},
    {"src/banana_runtime/", .Components},
    {"src/core/binding/", .Components},
    {"src/core/", .Nodes},
    {"src/ui/", .Nodes},
    {"src/polyfill/", .Nodes},
}

subsystem_of :: proc(path: string) -> Subsystem {
    if _starts_with_path(path, ODIN_ROOT) {
        return .Odin_Library
    }
    for d in SUBSYSTEM_DIRS {
        if _has_dir(path, d.dir) {
            return d.subsystem
        }
    }
    return .User_Code
}

@(private = "file")
_slash :: proc(c: u8) -> bool {
    return c == '/' || c == '\\'
}

@(private = "file")
_same :: proc(a, b: u8) -> bool {
    if _slash(a) && _slash(b) {
        return true
    }
    lower :: proc(c: u8) -> u8 {
        return c + 32 if c >= 'A' && c <= 'Z' else c
    }
    return lower(a) == lower(b)
}

@(private = "file")
_starts_with_path :: proc(path, prefix: string) -> bool {
    if len(prefix) == 0 || len(path) < len(prefix) {
        return false
    }
    for i in 0 ..< len(prefix) {
        if !_same(path[i], prefix[i]) {
            return false
        }
    }
    return true
}

@(private = "file")
_has_dir :: proc(path, dir: string) -> bool {
    for start := len(path) - len(dir); start >= 0; start -= 1 {
        if start > 0 && !_slash(path[start - 1]) {
            continue
        }
        if _starts_with_path(path[start:], dir) {
            return true
        }
    }
    return false
}
