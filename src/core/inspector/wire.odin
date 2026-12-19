package inspector

import "base:intrinsics"
import "core:mem"
import "core:sync"

WIRE_MAGIC   :: u32(0x4E414E42)
WIRE_VERSION :: u16(2)

Wire_Kind :: enum u8 {
    State,
    Want_Snapshot,
    Snapshot,
    Command,
    Font_Fallback,
    Telemetry_Reset,
    Telemetry_Frame,
    Telemetry_Tables,
}

Wire_Header :: struct {
    magic:   u32,
    version: u16,
    kind:    Wire_Kind,
}

Wire_Field :: enum u8 {
    Pick_Mode,
    Hover,
    Selected,
    Select_Epoch,
    Fps,
    Node_Count,
}

Wire_Fields :: bit_set[Wire_Field; u8]

Wire_State :: struct {
    fields:       Wire_Fields,
    pick_mode:    u32,
    hover_id:     Node_Id,
    selected_id:  Node_Id,
    select_epoch: u64,
    fps_bits:     u32,
    node_count:   i32,
}

Wire_Snapshot :: struct {
    version:    u64,
    viewport:   [2]f32,
    scale:      f32,
    node_size:  u32,
    node_count: u32,
    blob_len:   u32,
}

Wire_Command :: struct {
    id:        Node_Id,
    kind:      Command_Kind,
    prop:      u16,
    value_len: u32,
}

Wire_Message :: union {
    Wire_State,
    Wire_Want_Snapshot,
    Wire_Snapshot_Bytes,
    Command,
    Wire_Font_Fallback,
    Wire_Telemetry,
}

Wire_Want_Snapshot :: struct {}

Wire_Font_Fallback :: struct {
    enabled: bool,
}

Wire_Snapshot_Bytes :: struct {
    info:  Wire_Snapshot,
    nodes: []byte,
    blob:  []byte,
}

Mirror :: struct {
    last:     Wire_State,
    send_all: bool,
}

@(private)
_put :: proc(out: ^[dynamic]byte, value: $T) {
    value := value
    append(out, ..mem.ptr_to_bytes(&value))
}

@(private)
_take :: proc(bytes: ^[]byte, $T: typeid) -> (value: T, ok: bool) {
    if len(bytes) < size_of(T) do return
    mem.copy(&value, raw_data(bytes^), size_of(T))
    bytes^ = bytes[size_of(T):]
    return value, true
}

@(private)
_begin :: proc(out: ^[dynamic]byte, kind: Wire_Kind) {
    clear(out)
    _put(out, Wire_Header{magic = WIRE_MAGIC, version = WIRE_VERSION, kind = kind})
}

wire_encode_state :: proc(out: ^[dynamic]byte, state: Wire_State) {
    _begin(out, .State)
    _put(out, state)
}

wire_encode_want_snapshot :: proc(out: ^[dynamic]byte) {
    _begin(out, .Want_Snapshot)
}

wire_encode_font_fallback :: proc(out: ^[dynamic]byte, enabled: bool) {
    _begin(out, .Font_Fallback)
    _put(out, Wire_Font_Fallback{enabled = enabled})
}

wire_encode_snapshot :: proc(out: ^[dynamic]byte, snap: ^Snapshot) {
    _begin(out, .Snapshot)
    _put(out, Wire_Snapshot {
        version    = snap.version,
        viewport   = snap.viewport,
        scale      = snap.scale,
        node_size  = size_of(Snap_Node),
        node_count = u32(len(snap.nodes)),
        blob_len   = u32(len(snap.blob)),
    })
    append(out, ..mem.slice_to_bytes(snap.nodes[:]))
    append(out, ..snap.blob[:])
}

wire_encode_command :: proc(out: ^[dynamic]byte, command: Command) {
    _begin(out, .Command)
    _put(out, Wire_Command {
        id        = command.id,
        kind      = command.kind,
        prop      = u16(command.prop),
        value_len = u32(len(command.value)),
    })
    append(out, command.value)
}

wire_decode :: proc(bytes: []byte) -> (message: Wire_Message, ok: bool) {
    rest := bytes
    header := _take(&rest, Wire_Header) or_return
    if header.magic != WIRE_MAGIC || header.version != WIRE_VERSION do return

    switch header.kind {
    case .State:
        return _take(&rest, Wire_State)
    case .Want_Snapshot:
        return Wire_Want_Snapshot{}, true
    case .Font_Fallback:
        return _take(&rest, Wire_Font_Fallback)
    case .Telemetry_Reset, .Telemetry_Frame, .Telemetry_Tables:
        return Wire_Telemetry{kind = header.kind, body = rest}, true
    case .Snapshot:
        info := _take(&rest, Wire_Snapshot) or_return
        if info.node_size != size_of(Snap_Node) do return
        nodes_len := int(info.node_count) * size_of(Snap_Node)
        if len(rest) != nodes_len + int(info.blob_len) do return
        return Wire_Snapshot_Bytes{info = info, nodes = rest[:nodes_len], blob = rest[nodes_len:]}, true
    case .Command:
        wire := _take(&rest, Wire_Command) or_return
        if int(wire.prop) >= len(Prop_Key) || len(rest) != int(wire.value_len) do return
        return Command{kind = wire.kind, id = wire.id, prop = Prop_Key(wire.prop), value = string(rest)}, true
    }
    return
}

wire_snapshot_load :: proc(snap: ^Snapshot, bytes: Wire_Snapshot_Bytes) {
    resize(&snap.nodes, int(bytes.info.node_count))
    if len(bytes.nodes) > 0 do mem.copy(raw_data(snap.nodes), raw_data(bytes.nodes), len(bytes.nodes))
    resize(&snap.blob, len(bytes.blob))
    copy(snap.blob[:], bytes.blob)
    snap.version = bytes.info.version
    snap.viewport = bytes.info.viewport
    snap.scale = bytes.info.scale
}

mirror_collect :: proc(insp: ^Inspector, m: ^Mirror) -> (state: Wire_State, changed: bool) {
    state = {
        pick_mode    = intrinsics.atomic_load(&insp.pick_mode),
        hover_id     = intrinsics.atomic_load(&insp.hover_id),
        selected_id  = intrinsics.atomic_load(&insp.selected_id),
        select_epoch = intrinsics.atomic_load(&insp.select_epoch),
        fps_bits     = intrinsics.atomic_load(&insp.fps_bits),
        node_count   = intrinsics.atomic_load(&insp.node_count),
    }
    all := m.send_all
    m.send_all = false
    if all || state.pick_mode != m.last.pick_mode do state.fields += {.Pick_Mode}
    if all || state.hover_id != m.last.hover_id do state.fields += {.Hover}
    if all || state.selected_id != m.last.selected_id do state.fields += {.Selected}
    if all || state.select_epoch != m.last.select_epoch do state.fields += {.Select_Epoch}
    if all || state.fps_bits != m.last.fps_bits do state.fields += {.Fps}
    if all || state.node_count != m.last.node_count do state.fields += {.Node_Count}
    m.last = state
    m.last.fields = {}
    return state, state.fields != {}
}

mirror_apply :: proc(insp: ^Inspector, m: ^Mirror, state: Wire_State) {
    if .Pick_Mode in state.fields {
        intrinsics.atomic_store(&insp.pick_mode, state.pick_mode)
        m.last.pick_mode = state.pick_mode
    }
    if .Hover in state.fields {
        intrinsics.atomic_store(&insp.hover_id, state.hover_id)
        m.last.hover_id = state.hover_id
    }
    if .Selected in state.fields {
        intrinsics.atomic_store(&insp.selected_id, state.selected_id)
        m.last.selected_id = state.selected_id
    }
    if .Select_Epoch in state.fields {
        intrinsics.atomic_store(&insp.select_epoch, state.select_epoch)
        m.last.select_epoch = state.select_epoch
    }
    if .Fps in state.fields {
        intrinsics.atomic_store(&insp.fps_bits, state.fps_bits)
        m.last.fps_bits = state.fps_bits
    }
    if .Node_Count in state.fields {
        intrinsics.atomic_store(&insp.node_count, state.node_count)
        m.last.node_count = state.node_count
    }
}

publish_snapshot :: proc(insp: ^Inspector, bytes: Wire_Snapshot_Bytes) {
    wire_snapshot_load(insp.write, bytes)
    intrinsics.atomic_store(&insp.node_count, i32(len(insp.write.nodes)))
    sync.mutex_lock(&insp.mu)
    insp.write, insp.ready = insp.ready, insp.write
    insp.has_ready = true
    sync.mutex_unlock(&insp.mu)
}

take_commands :: proc(insp: ^Inspector) -> [dynamic]Command {
    sync.lock(&insp.mu)
    defer sync.unlock(&insp.mu)
    pending := insp.commands
    insp.commands = nil
    return pending
}
