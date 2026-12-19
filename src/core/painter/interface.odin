package painter

import "base:runtime"
import "src:core/render"
import "src:core/common"

ClipMode :: enum {
	None,
	Scissor,
	Stencil,
}

// Instance handle: `state` points at a properly aligned State_Layout block
// owned by the window. Stateless painters use nil.
Painter :: struct {
    state: rawptr,
}

// One glyph quad: `rect` in absolute layout px, uv0/uv1 the em-space (y-up)
// outline coordinates at the rect's top-left/bottom-right corners.
Glyph_Quad :: struct {
    rect:        common.Rect,
    uv0, uv1:    [2]f32,
    curve_base:  u32,
    curve_count: u32,
}

MSDF_Quad :: struct {
    rect:     common.Rect,
    atlas:    [4]f32,
    tint:     common.Color,
    has_tint: bool,
}

Glyph_Cache :: struct {
    mesh:                      render.Glyph_Mesh,
    source_version:            u64,
    color:                     common.Color,
    atlas_width, atlas_height: int,
    valid:                     bool,
}

MSDF_Atlas :: struct {
    pixels:             []u8,
    width, height:      int,
    version:            u64,
    dirty_lo, dirty_hi: int,
    pixel_range:        f32,
}

Mesh_Cache :: struct {
    mesh:           render.Mesh,
    source_version: u64,
    valid:          bool,
}

Painter_Interface :: struct #all_or_none {
    create_state: proc(allocator: runtime.Allocator) -> rawptr,
    free_state:   proc(state: rawptr, allocator: runtime.Allocator),

    init:     proc(p: Painter, allocator: runtime.Allocator),
    shutdown: proc(p: Painter),

    begin_frame: proc(p: Painter, color: common.Color),
    end_frame:   proc(p: Painter),

    rect:          proc(p: Painter, r: common.Rect, color: common.Color, radius: common.Radii = 0),
    border:        proc(p: Painter, r: common.Rect, color: common.Color, width: f32, radius: common.Radii = 0),
    shadow:        proc(p: Painter, r: common.Rect, radius: common.Radii, s: common.EffectShadow, alpha: f32 = 1),
    gradient:      proc(p: Painter, r, origin: common.Rect, radius: common.Radii, g: common.Gradient, alpha: f32 = 1),
    image:         proc(p: Painter, image: ^render.Image, dst: common.Rect, tint := common.Color{255, 255, 255, 255}),
    video:         proc(p: Painter, luma, chroma: ^render.Image, dst: common.Rect, tint: common.Color, color_matrix: u32),
    line:          proc(p: Painter, a, b: [2]f32, color: common.Color, width: f32),
    triangles:     proc(p: Painter, points: [][2]f32, indices: []u32, color: common.Color),  // Draws an indexed, solid-color triangle mesh. This is the low-level path used by vector assets such as SVG; positions are in layout coordinates.
    mesh_cached:   proc(p: Painter, cache: ^Mesh_Cache, source_version: u64, vertices: []render.Vertex, indices: []u32),
    glyphs:        proc(p: Painter, curves: [][2]f32, version: u64, quads: []Glyph_Quad, color: common.Color),
    glyphs_cached: proc(p: Painter, cache: ^Glyph_Cache, source_version: u64, curves: [][2]f32, version: u64, quads: []Glyph_Quad, color: common.Color),
    robin_cached:  proc(p: Painter, cache: ^Glyph_Cache, source_version: u64, data: [][2]f32, version: u64, quads: []Glyph_Quad, color: common.Color),
    msdf_cached:   proc(p: Painter, cache: ^Glyph_Cache, source_version: u64, atlas: MSDF_Atlas, quads: []MSDF_Quad, color: common.Color),

	// Device px per local px under the current transform stack; lets text snap
	// baselines to physical pixels at fractional display scales.
    pixel_scale:    proc(p: Painter) -> [2]f32,
    push_clip:      proc(p: Painter, r: common.Rect, mode: ClipMode, radius: common.Radii = 0),
    pop_clip:       proc(p: Painter),
    push_transform: proc(p: Painter, t: common.Transform, at: [2]f32), 	// `at` is the node's absolute origin; t.origin pivots relative to it.
    pop_transform:  proc(p: Painter),
    push_layer:     proc(p: Painter, bounds: common.Rect, f: common.EffectFilter),
    pop_layer:      proc(p: Painter),
}
