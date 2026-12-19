package render

import "src:core/common"
import "base:runtime"

@(private = "file")
_get_active_state :: proc() -> rawptr {
    return nil
}

@(private = "file")
_create_state :: proc(allocator: runtime.Allocator) -> rawptr {
    return nil
}

@(private = "file")
_free_state :: proc(state: rawptr, allocator: runtime.Allocator) {
    if state != nil do runtime.mem_free(state, allocator)
}

@(private="file")
_init :: proc(
	state:     rawptr,
	render:    Render_Interface,
	width:     int,
	height:    int,
	options:   Init_Options,
	allocator: runtime.Allocator,
) {
    panic("banana render backend 'nil': init() called — set banana_RENDER_BACKEND to a real backend")
}

@(private="file")
_shutdown :: proc() {
    panic("banana render backend 'nil': shutdown()")
}

@(private="file")
_set_active_state :: proc(state: rawptr) {
    panic("banana render backend 'nil': set_internal_state()")
}

@(private="file")
_make_current :: proc() {
    panic("banana render backend 'nil': make_current()")
}

@(private="file")
_clear :: proc(target: Render_Target, color: common.Color, scissor: Maybe(common.Rect) = nil) {
    panic("banana render backend 'nil': clear()")
}

@(private="file")
_retained :: proc() -> bool {
    return false
}

@(private="file")
_present :: proc() {
    panic("banana render backend 'nil': present()")
}

@(private="file")
_draw :: proc(
	target:   Render_Target,
	vertices: []Vertex,
	indices:  []u32,
	texture:  Texture,
	scissor:  Maybe(common.Rect),
	blend:    Blend_Mode,
) {
    panic("banana render backend 'nil': draw()")
}

@(private="file")
_draw_mesh :: proc(
    target:           Render_Target,
    mesh:             ^Mesh,
    vertices:         []Vertex,
    indices:          []u32,
    geometry_version: u64,
    transform:        common.Mat3x3,
    texture:          Texture,
    scissor:          Maybe(common.Rect),
    blend:            Blend_Mode
) {
    panic("banana render backend 'nil': draw_mesh()")
}

@(private="file")
_draw_glyphs :: proc(
	target:         Render_Target,
	vertices:       []Glyph_Vertex,
	indices:        []u32,
	curves:         [][2]f32,
	curves_version: u64,
	transform:      common.Mat3x3,
	scissor:        Maybe(common.Rect),
) {
    _ = target; _ = vertices; _ = indices; _ = curves; _ = curves_version; _ = scissor
    panic("banana render backend 'nil': draw_glyphs()")
}

@(private="file")
_draw_glyph_mesh :: proc(
    target:           Render_Target,
    mesh:             ^Glyph_Mesh,
    vertices:         []Glyph_Vertex,
    indices:          []u32,
    geometry_version: u64,
    transform:        common.Mat3x3,
    curves:           [][2]f32,
    curves_version:   u64,
    scissor:          Maybe(common.Rect),
) {
    panic("banana render backend 'nil': draw_glyph_mesh()")
}

@(private="file")
_draw_robin :: proc(
    target:       Render_Target,
    vertices:     []Glyph_Vertex,
    indices:      []u32,
    transform:    common.Mat3x3,
    data:         [][2]f32,
    data_version: u64,
    scissor:      Maybe(common.Rect),
) {
    panic("banana render backend 'nil': draw_robin()")
}

@(private="file")
_draw_robin_mesh :: proc(
    target:           Render_Target,
    mesh:             ^Glyph_Mesh,
    vertices:         []Glyph_Vertex,
    indices:          []u32,
    geometry_version: u64,
    transform:        common.Mat3x3,
    data:             [][2]f32,
    data_version:     u64,
    scissor:          Maybe(common.Rect),
) {
    panic("banana render backend 'nil': draw_robin_mesh()")
}

@(private="file")
_draw_msdf_mesh :: proc(
    target:           Render_Target,
    mesh:             ^Glyph_Mesh,
    vertices:         []Glyph_Vertex,
    indices:          []u32,
    geometry_version: u64,
    transform:        common.Mat3x3,
    atlas:            Texture,
    pixel_range:      f32,
    scissor:          Maybe(common.Rect),
) {
    panic("banana render backend 'nil': draw_msdf_mesh()")
}

@(private="file")
_create_texture :: proc(data: []u8, width: int, height: int, format: Pixel_Format) -> Texture {
    panic("banana render backend 'nil': create_texture()")
}

@(private="file")
_destroy_texture :: proc(handle: Texture) {
    panic("banana render backend 'nil': destroy_texture()")
}

@(private="file")
_update_texture :: proc(handle: Texture, data: []u8, rect: common.Rect) -> bool {
    panic("banana render backend 'nil': update_texture()")
}

@(private="file")
_set_texture_filter :: proc(handle: Texture, min, mag, mip: Texture_Filter) {
    panic("banana render backend 'nil': set_texture_filter()")
}

@(private="file")
_upload_image :: proc(image: ^Image) -> Texture {
    panic("banana render backend 'nil': upload_image()")
}

@(private="file")
_unload_image :: proc(image: ^Image) {
    panic("banana render backend 'nil': unload_image()")
}

@(private="file")
_create_render_texture :: proc(width: int, height: int) -> (Texture, Render_Target) {
    panic("banana render backend 'nil': create_render_texture()")
}

@(private="file")
_destroy_render_target :: proc(handle: Render_Target) {
    panic("banana render backend 'nil': destroy_render_target()")
}

@(private="file")
_resize :: proc(width, height: int) {
    panic("banana render backend 'nil': resize()")
}

@(private="file")
_swapchain_size :: proc() -> (int, int) {
    panic("banana render backend 'nil': swapchain_size()")
}

@(private="file")
_read_pixels :: proc(target: Render_Target, allocator: runtime.Allocator) -> ([]u8, int, int) {
    panic("banana render backend 'nil': read_pixels()")
}

@(private="file")
_read_pixels_rect :: proc(target: Render_Target, rect: common.Rect, dst: []u8) -> bool {
    panic("banana render backend 'nil': read_pixels_rect()")
}

@(private="file")
_stencil_clear :: proc() {
    panic("banana render backend 'nil': stencil_clear()")
}

@(private="file")
_stencil_push_clip :: proc() {
    panic("banana render backend 'nil': stencil_push_clip()")
}

@(private="file")
_stencil_use_clip :: proc() {
    panic("banana render backend 'nil': stencil_use_clip()")
}

@(private="file")
_stencil_pop_clip :: proc(bounds: Maybe(common.Rect) = nil) {
    panic("banana render backend 'nil': stencil_pop_clip()")
}

@(private="file")
_layer_begin :: proc(target: Render_Target) -> int {
    panic("banana render backend 'nil': layer_begin()")
}

@(private="file")
_layer_end :: proc(parent: Render_Target, token: int) {
    panic("banana render backend 'nil': layer_end()")
}

@(private="file")
_draw_effect :: proc(target: Render_Target, source: Texture, vertices: [4]Vertex, effect: Effect, scissor: Maybe(common.Rect), blend: Blend_Mode) {
    panic("banana render backend 'nil': draw_effect()")
}

@(private="file")
_destroy_mesh :: proc(mesh: ^Mesh) {
    if mesh != nil do mesh^ = {}
}

@(private="file")
_destroy_glyph_mesh :: proc(mesh: ^Glyph_Mesh) {
    if mesh != nil do mesh^ = {}
}

RENDERER_NIL :: Renderer {
    layer_begin           = _layer_begin,
    layer_end             = _layer_end,
    draw_effect           = _draw_effect,
    supports_format       = _supports_format,
    bind_aux_texture      = _bind_aux_texture,
    create_state          = _create_state,
    free_state            = _free_state,
    init                  = _init,
    shutdown              = _shutdown,
    get_active_state      = _get_active_state,
    set_active_state      = _set_active_state,
    make_current          = _make_current,
    clear                 = _clear,
    retained              = _retained,
    present               = _present,
    draw                  = _draw,
    draw_mesh             = _draw_mesh,
    destroy_mesh          = _destroy_mesh,
    draw_glyphs           = _draw_glyphs,
    draw_glyph_mesh       = _draw_glyph_mesh,
    draw_robin            = _draw_robin,
    draw_robin_mesh       = _draw_robin_mesh,
    draw_msdf_mesh        = _draw_msdf_mesh,
    destroy_glyph_mesh    = _destroy_glyph_mesh,
    create_texture        = _create_texture,
    destroy_texture       = _destroy_texture,
    update_texture        = _update_texture,
    set_texture_filter    = _set_texture_filter,
    upload_image          = _upload_image,
    unload_image          = _unload_image,
    create_render_texture = _create_render_texture,
    destroy_render_target = _destroy_render_target,
    resize                = _resize,
    swapchain_size        = _swapchain_size,
    read_pixels           = _read_pixels,
    read_pixels_rect      = _read_pixels_rect,
    stencil_clear         = _stencil_clear,
    stencil_push_clip     = _stencil_push_clip,
    stencil_use_clip      = _stencil_use_clip,
    stencil_pop_clip      = _stencil_pop_clip,
}

@(private="file")
_supports_format :: proc(format: Pixel_Format) -> bool {
    return format != .RG8
}

@(private="file")
_bind_aux_texture :: proc(texture: Texture) {
}
