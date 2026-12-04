package file

import "core:strings"


// mime type guessed from the name, empty when unknown.
//
//` NOT ACCURATE AGAINST FILE SPOOFING;`
//
// `NOT RECOMMEND TO USE` IF YOUR APP IS SENSITIVE TO FILE SPOOFING
mime_type :: proc(name: string) -> string {
    dot := strings.last_index_byte(name, '.')
    ext := strings.to_lower(name[dot:] if dot >= 0 else "", context.temp_allocator)
    switch ext {
    case ".png":           return "image/png"
    case ".jpg", ".jpeg":  return "image/jpeg"
    case ".gif":           return "image/gif"
    case ".webp":          return "image/webp"
    case ".svg":           return "image/svg+xml"
    case ".bmp":           return "image/bmp"
    case ".ico":           return "image/x-icon"
    case ".txt":           return "text/plain"
    case ".md":            return "text/markdown"
    case ".csv":           return "text/csv"
    case ".html", ".htm":  return "text/html"
    case ".css":           return "text/css"
    case ".js", ".mjs":    return "text/javascript"
    case ".json":          return "application/json"
    case ".xml":           return "application/xml"
    case ".pdf":           return "application/pdf"
    case ".zip":           return "application/zip"
    case ".wasm":          return "application/wasm"
    case ".mp3":           return "audio/mpeg"
    case ".wav":           return "audio/wav"
    case ".ogg":           return "audio/ogg"
    case ".mp4":           return "video/mp4"
    case ".webm":          return "video/webm"
    case ".ttf":           return "font/ttf"
    case ".otf":           return "font/otf"
    case ".woff":          return "font/woff"
    case ".woff2":         return "font/woff2"
    }
    return ""
}

