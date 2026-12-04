#+build windows
package platform

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import win32 "core:sys/windows"
import glfw "vendor:glfw"
import "src:core/events"
import "src:core/platform/file"

// WM_DROPFILES only tell on release, OLE also tell on hover

foreign import ole32 "system:Ole32.lib"

@(private = "file", default_calling_convention = "system")
foreign ole32 {
    OleInitialize    :: proc(reserved: rawptr) -> win32.HRESULT ---
    OleUninitialize  :: proc() ---
    RegisterDragDrop :: proc(hwnd: win32.HWND, target: ^Drop_Target) -> win32.HRESULT ---
    RevokeDragDrop   :: proc(hwnd: win32.HWND) -> win32.HRESULT ---
    ReleaseStgMedium :: proc(medium: ^STGMEDIUM) ---
}

@(private = "file")
DROPEFFECT_NONE :: win32.DWORD(0)

@(private = "file")
DROPEFFECT_COPY :: win32.DWORD(1)

@(private = "file")
DROPEFFECT_MOVE :: win32.DWORD(2)

@(private = "file")
DROPEFFECT_LINK :: win32.DWORD(4)

@(private = "file")
DVASPECT_CONTENT :: win32.DWORD(1)

@(private = "file")
TYMED_HGLOBAL :: win32.DWORD(1)

@(private = "file")
IID_IDropTarget :: win32.GUID{0x00000122, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}

@(private = "file")
IID_IUnknown :: win32.GUID{0x00000000, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}

@(private = "file")
POINTL :: struct {
    x: win32.LONG,
    y: win32.LONG,
}

@(private = "file")
FORMATETC :: struct {
    cfFormat: win32.WORD,
    ptd:      rawptr,
    dwAspect: win32.DWORD,
    lindex:   win32.LONG,
    tymed:    win32.DWORD,
}

@(private = "file")
STGMEDIUM :: struct {
    tymed:          win32.DWORD,
    hGlobal:        win32.HGLOBAL,
    pUnkForRelease: rawptr,
}

// A browser drags a page image as a virtual file: a descriptor naming it, then its bytes by index.
@(private = "file")
FILE_DESCRIPTOR_SIZE :: 592

@(private = "file")
FD_FILESIZE :: 0x40

@(private = "file")
Virtual_File :: struct {
    name: string,
    size: int, // 0 when the source does not say
}

// only GetData is used, the rawptr before it keep its slot in the vtable
@(private = "file")
Data_Object_VTable :: struct {
    QueryInterface: rawptr,
    AddRef:         rawptr,
    Release:        rawptr,
    GetData:        proc "system" (self: ^Data_Object, format: ^FORMATETC, medium: ^STGMEDIUM) -> win32.HRESULT,
}

@(private = "file")
Data_Object :: struct {
    using vtable: ^Data_Object_VTable,
}

@(private = "file")
Drop_Target_VTable :: struct {
    QueryInterface: proc "system" (self: ^Drop_Target, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT,
    AddRef:         proc "system" (self: ^Drop_Target) -> win32.ULONG,
    Release:        proc "system" (self: ^Drop_Target) -> win32.ULONG,
    DragEnter:      proc "system" (self: ^Drop_Target, data: ^Data_Object, keys: win32.DWORD, point: POINTL, effect: ^win32.DWORD) -> win32.HRESULT,
    DragOver:       proc "system" (self: ^Drop_Target, keys: win32.DWORD, point: POINTL, effect: ^win32.DWORD) -> win32.HRESULT,
    DragLeave:      proc "system" (self: ^Drop_Target) -> win32.HRESULT,
    Drop:           proc "system" (self: ^Drop_Target, data: ^Data_Object, keys: win32.DWORD, point: POINTL, effect: ^win32.DWORD) -> win32.HRESULT,
}

// drop target OLE call into, one per window, freed in disable
@(private = "file")
Drop_Target :: struct {
    using vtable: ^Drop_Target_VTable,
    refs:         win32.ULONG, // only to answer COM, disable is what free it
    window:       ^Window,
    hwnd:         win32.HWND,
    ctx:          runtime.Context,
    paths:        []string, // from DragEnter, cuz DragOver dont get the data again
    virtual:      []Virtual_File, // used when the source offers no file on disk
}

@(private = "file")
_vtable := Drop_Target_VTable {
    QueryInterface = _query_interface,
    AddRef         = _add_ref,
    Release        = _release,
    DragEnter      = _drag_enter,
    DragOver       = _drag_over,
    DragLeave      = _drag_leave,
    Drop           = _drop,
}

@(private = "file", thread_local)
_targets: map[^Window]^Drop_Target

@(private = "file", thread_local)
_ole_users: int

@(private = "file")
_enable :: proc(w: ^Window) -> bool {
    state: ^GLFW_STATE = auto_cast(w.platform_state)
    if state == nil || state.handle == nil do return false
    hwnd := glfw.GetWin32Window(state.handle)
    if hwnd == nil do return false

    // OLE need a single threaded apartment
    if win32.FAILED(OleInitialize(nil)) do return false
    _ole_users += 1

    target := new(Drop_Target, w.allocator)
    target^ = {vtable = &_vtable, refs = 1, window = w, hwnd = hwnd, ctx = context}
    // or glfw WM_DROPFILES answer the same drop again
    win32.DragAcceptFiles(hwnd, false)
    if win32.FAILED(RegisterDragDrop(hwnd, target)) {
        runtime.mem_free(target, w.allocator)
        _leave_ole()
        return false
    }
    _targets[w] = target
    return true
}

@(private = "file")
_disable :: proc(w: ^Window) {
    target, ok := _targets[w]
    if !ok do return
    delete_key(&_targets, w)
    RevokeDragDrop(target.hwnd)
    _forget_paths(target)
    runtime.mem_free(target, w.allocator)
    _leave_ole()
    if len(_targets) == 0 {
        delete(_targets)
        _targets = nil
    }
}

@(private = "file")
_leave_ole :: proc() {
    _ole_users -= 1
    OleUninitialize()
}

@(private = "file")
_query_interface :: proc "system" (self: ^Drop_Target, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT {
    if out == nil do return transmute(win32.HRESULT)u32(win32.E_POINTER)
    if iid^ == IID_IUnknown || iid^ == IID_IDropTarget {
        out^ = self
        self.refs += 1
        return win32.S_OK
    }
    out^ = nil
    return transmute(win32.HRESULT)u32(win32.E_NOINTERFACE)
}

@(private = "file")
_add_ref :: proc "system" (self: ^Drop_Target) -> win32.ULONG {
    self.refs += 1
    return self.refs
}

@(private = "file")
_release :: proc "system" (self: ^Drop_Target) -> win32.ULONG {
    if self.refs > 0 do self.refs -= 1
    return self.refs
}

@(private = "file")
_drag_enter :: proc "system" (self: ^Drop_Target, data: ^Data_Object, keys: win32.DWORD, point: POINTL, effect: ^win32.DWORD) -> win32.HRESULT {
    context = self.ctx
    _forget_paths(self)
    self.paths = _read_paths(data, self.window.allocator)
    if len(self.paths) == 0 do self.virtual = _read_virtual(data, self.window.allocator)
    _answer(self, point, effect)
    return win32.S_OK
}

@(private = "file")
_drag_over :: proc "system" (self: ^Drop_Target, keys: win32.DWORD, point: POINTL, effect: ^win32.DWORD) -> win32.HRESULT {
    context = self.ctx
    _answer(self, point, effect)
    return win32.S_OK
}

@(private = "file")
_drag_leave :: proc "system" (self: ^Drop_Target) -> win32.HRESULT {
    context = self.ctx
    if _carries_files(self) do _file_drag_leave(self.window)
    _forget_paths(self)
    return win32.S_OK
}

@(private = "file")
_drop :: proc "system" (self: ^Drop_Target, data: ^Data_Object, keys: win32.DWORD, point: POINTL, effect: ^win32.DWORD) -> win32.HRESULT {
    context = self.ctx
    chosen := events.Drop_Effect.None
    if _carries_files(self) && effect != nil {
        x, y := _client_point(self, point)
        paths := self.paths
        if len(paths) == 0 do paths = _save_virtual(data, self.virtual)
        names := _names(self)
        files := make([]file.File, len(paths), context.temp_allocator)
        for path, i in paths do files[i] = file.register_path(path, names[i] if i < len(names) else filepath.base(path))
        chosen = _file_drop(self.window, x, y, _items(self), files, _source_allowed(effect^))
    }
    _forget_paths(self)
    if effect != nil do effect^ = _dropeffect(chosen)
    return win32.S_OK
}

// tell the node under the files, and answer the source if it take them
@(private = "file")
_answer :: proc(self: ^Drop_Target, point: POINTL, effect: ^win32.DWORD) {
    chosen := events.Drop_Effect.None
    // a drag with no file, like text from another app, is not ours
    if _carries_files(self) && effect != nil {
        x, y := _client_point(self, point)
        chosen = _file_drag_over(self.window, x, y, _items(self), _source_allowed(effect^))
    }
    if effect != nil do effect^ = _dropeffect(chosen)
}

// names stay hidden until the drop
@(private = "file")
_items :: proc(self: ^Drop_Target) -> []events.Drag_Item {
    return _drag_items(_names(self))
}

@(private = "file")
_carries_files :: proc(self: ^Drop_Target) -> bool {
    return len(self.paths) > 0 || len(self.virtual) > 0
}

@(private = "file")
_names :: proc(self: ^Drop_Target) -> []string {
    if len(self.paths) == 0 {
        names := make([]string, len(self.virtual), context.temp_allocator)
        for f, i in self.virtual do names[i] = f.name
        return names
    }
    names := make([]string, len(self.paths), context.temp_allocator)
    for path, i in self.paths do names[i] = filepath.base(path)
    return names
}

@(private = "file")
_source_allowed :: proc(allowed: win32.DWORD) -> events.Effect_Allowed {
    return _effect_allowed(allowed & DROPEFFECT_COPY != 0, allowed & DROPEFFECT_MOVE != 0, allowed & DROPEFFECT_LINK != 0)
}

@(private = "file")
_dropeffect :: proc(chosen: events.Drop_Effect) -> win32.DWORD {
    switch chosen {
    case .None: return DROPEFFECT_NONE
    case .Copy: return DROPEFFECT_COPY
    case .Move: return DROPEFFECT_MOVE
    case .Link: return DROPEFFECT_LINK
    }
    return DROPEFFECT_NONE
}

// OLE give screen pixels, nodes use logical client pixels
@(private = "file")
_client_point :: proc(self: ^Drop_Target, point: POINTL) -> (x, y: f32) {
    client := win32.POINT{point.x, point.y}
    win32.ScreenToClient(self.hwnd, &client)
    scale := self.window.scale if self.window.scale > 0 else 1
    return f32(client.x) / scale, f32(client.y) / scale
}

@(private = "file")
_read_paths :: proc(data: ^Data_Object, allocator: runtime.Allocator) -> []string {
    if data == nil do return nil
    format := FORMATETC {
        cfFormat = win32.CF_HDROP,
        dwAspect = DVASPECT_CONTENT,
        lindex   = -1,
        tymed    = TYMED_HGLOBAL,
    }
    medium: STGMEDIUM
    if win32.FAILED(data->GetData(&format, &medium)) do return nil
    defer ReleaseStgMedium(&medium)

    drop := win32.HDROP(medium.hGlobal)
    count := win32.DragQueryFileW(drop, 0xFFFFFFFF, nil, 0)
    paths := make([dynamic]string, 0, int(count), allocator)
    for i in 0 ..< count {
        length := win32.DragQueryFileW(drop, i, nil, 0)
        if length == 0 do continue
        wide := make([]u16, int(length) + 1, context.temp_allocator)
        win32.DragQueryFileW(drop, i, raw_data(wide), length + 1)
        path, err := win32.utf16_to_utf8(wide[:length], allocator)
        if err != nil do continue
        append(&paths, path)
    }
    return paths[:]
}

@(private = "file")
_forget_paths :: proc(self: ^Drop_Target) {
    allocator := self.window.allocator
    for path in self.paths do delete(path, allocator)
    delete(self.paths, allocator)
    self.paths = nil
    for f in self.virtual do delete(f.name, allocator)
    delete(self.virtual, allocator)
    self.virtual = nil
}

@(private = "file")
_read_virtual :: proc(data: ^Data_Object, allocator: runtime.Allocator) -> []Virtual_File {
    if data == nil do return nil
    format := FORMATETC {
        cfFormat = win32.WORD(win32.RegisterClipboardFormatW(win32.L("FileGroupDescriptorW"))),
        dwAspect = DVASPECT_CONTENT,
        lindex   = -1,
        tymed    = TYMED_HGLOBAL,
    }
    medium: STGMEDIUM
    if win32.FAILED(data->GetData(&format, &medium)) do return nil
    defer ReleaseStgMedium(&medium)

    base := cast([^]u8)win32.GlobalLock(medium.hGlobal)
    if base == nil do return nil
    defer win32.GlobalUnlock(medium.hGlobal)

    limit := int(win32.GlobalSize(medium.hGlobal))
    if limit < 4 do return nil
    count := min(int((cast(^u32le)base)^), (limit - 4) / FILE_DESCRIPTOR_SIZE)
    out := make([dynamic]Virtual_File, 0, count, allocator)
    for i in 0 ..< count {
        entry := base[4 + i * FILE_DESCRIPTOR_SIZE:]
        flags := u32((cast(^u32le)&entry[0])^)
        size: int
        if flags & FD_FILESIZE != 0 {
            size = int(u64((cast(^u32le)&entry[64])^) << 32 | u64((cast(^u32le)&entry[68])^))
        }
        wide := cast([^]u16)&entry[72]
        length := 0
        for length < 260 && wide[length] != 0 do length += 1
        name, err := win32.utf16_to_utf8(wide[:length], allocator)
        if err != nil do continue
        append(&out, Virtual_File{name = name, size = size})
    }
    return out[:]
}

// Writes each virtual file to the temp folder and returns the paths of those that were saved,
// in the temp allocator.
@(private = "file")
_save_virtual :: proc(data: ^Data_Object, files: []Virtual_File) -> []string {
    if data == nil do return nil
    dir := os.get_env("TEMP", context.temp_allocator)
    if dir == "" do dir = "."
    contents := win32.WORD(win32.RegisterClipboardFormatW(win32.L("FileContents")))
    paths := make([dynamic]string, context.temp_allocator)
    for f, i in files {
        format := FORMATETC {
            cfFormat = contents,
            dwAspect = DVASPECT_CONTENT,
            lindex   = win32.LONG(i),
            tymed    = TYMED_HGLOBAL,
        }
        medium: STGMEDIUM
        if win32.FAILED(data->GetData(&format, &medium)) do continue
        defer ReleaseStgMedium(&medium)

        base := cast([^]u8)win32.GlobalLock(medium.hGlobal)
        if base == nil do continue
        defer win32.GlobalUnlock(medium.hGlobal)

        size := int(win32.GlobalSize(medium.hGlobal))
        // GlobalSize rounds up, so the descriptor's size wins when it has one.
        if f.size > 0 && f.size <= size do size = f.size
        if size == 0 do continue
        bytes := base[:size]

        name := _safe_name(f.name)
        if filepath.ext(name) == "" do name = strings.concatenate({name, _sniff_extension(bytes)}, context.temp_allocator)
        _drop_counter += 1
        path := fmt.tprintf("%s\\banana-drop-%d-%d-%s", dir, win32.GetCurrentProcessId(), _drop_counter, name)
        if os.write_entire_file(path, bytes) != nil do continue
        append(&paths, path)
    }
    return paths[:]
}

@(private = "file", thread_local)
_drop_counter: int

// The name comes from the source, so it may carry a path or characters a file cannot have.
@(private = "file")
_safe_name :: proc(name: string) -> string {
    base := filepath.base(name)
    out := make([]u8, len(base), context.temp_allocator)
    for i in 0 ..< len(base) {
        c := base[i]
        out[i] = '_' if c < 0x20 || strings.contains_rune(`<>:"/\|?*`, rune(c)) else c
    }
    if len(out) == 0 do return "image"
    return string(out)
}

// A dragged image may arrive without an extension, so its bytes say what it is.
@(private = "file")
_sniff_extension :: proc(b: []u8) -> string {
    switch {
    case len(b) >= 4 && b[0] == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G': return ".png"
    case len(b) >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF: return ".jpg"
    case len(b) >= 4 && string(b[:4]) == "GIF8": return ".gif"
    case len(b) >= 12 && string(b[:4]) == "RIFF" && string(b[8:12]) == "WEBP": return ".webp"
    }
    return ""
}

DROP :: Drop_Interface {
    enable  = _enable,
    disable = _disable,
}
