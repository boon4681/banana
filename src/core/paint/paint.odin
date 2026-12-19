package paint

import "src:core/common"
import "src:core/telemetry"
import "src:core/node"
import "src:core/painter"
import "src:core/redraw"
import "src:core/render"
import "src:core/text"

// the part of the window this frame repaint, nil when it's the whole window
@(private="file", thread_local)
_part: Maybe(redraw.Box)

@(private="file", thread_local)
_ghost: struct {
    node: ^Node,
    x:    f32,
    y:    f32,
}

GHOST_OPACITY :: 0.6

// paints a node tree in stacking order, back to front.
// hit_test walk the same order front to back, change both together.
draw :: proc(p: painter.Painter, root: ^Node) {
    prev := painter.set_active(p)
    defer painter.set_active(prev)
    box, whole := redraw.painted()
    // new glyph atlas rows only reach the GPU when text is drawn,
    // so a frame with new rows repaint everything or a skipped text node lose its glyphs
    lo, hi := text.msdf_atlas_dirty_rows()
    if whole || hi > lo {
        if root.rect.w > 0 && root.rect.h > 0 {
            _part = redraw.Box{root.rect.x, root.rect.y, root.rect.x + root.rect.w, root.rect.y + root.rect.h}
        } else {
            _part = nil
        }
    } else {
        _part = box
    }
    build_start := common.profile_begin(.Build_Ctx)
    ctx := build(root, need_inverse = false)
    common.profile_end(.Build_Ctx, build_start)
    walk_start := common.profile_begin(.Paint_Walk)
    draw_ctx(p, &ctx)
    common.profile_end(.Paint_Walk, walk_start)
    if root.parent == nil do _draw_ghost(p)
    // clear only after the whole walk, text drawn later in this frame still need to see the new rows as dirty
    text.msdf_atlas_clear_dirty()
}

// paint node faded with its corner at x, y over everything, nil node stop it
set_drag_ghost :: proc(n: ^Node, x, y: f32) {
    _ghost = {node = n, x = x, y = y}
}

@(private="file")
_draw_ghost :: proc(p: painter.Painter) {
    n := _ghost.node
    if n == nil || n.freed do return
    _part = nil
    fade := common.EffectFilter{}
    for i in 0 ..< 4 do fade.color[i][i] = 1
    fade.color[3][3] = GHOST_OPACITY
    painter.push_transform(p, common.Transform{translate = {_ghost.x - n.rect.x, _ghost.y - n.rect.y}, scale = {1, 1}}, {0, 0})
    painter.push_layer(p, extent(n, n.rect), fade)
    ctx := build(n, need_inverse = false)
    draw_ctx(p, &ctx)
    painter.pop_layer(p)
    painter.pop_transform(p)
}

// true when something drawn in r can touch the part being repainted
@(private="file", optimization_mode="favor_size")
_reaches :: proc(world: common.Mat3x3, r: common.Rect) -> bool {
    part, partial := _part.?
    if !partial do return true
    if r.w <= 0 || r.h <= 0 do return false
    if world == common.Mat3X3_IDENTITY {
        return r.x < part[2] && r.x + r.w > part[0] && r.y < part[3] && r.y + r.h > part[1]
    }
    // the painter clip every draw anyway, this only skip the ones that would be cut away whole
    lo, hi := [2]f32{max(f32), max(f32)}, [2]f32{min(f32), min(f32)}
    for corner in ([4][2]f32{{r.x, r.y}, {r.x + r.w, r.y}, {r.x + r.w, r.y + r.h}, {r.x, r.y + r.h}}) {
        at := world * [3]f32{corner.x, corner.y, 1}
        lo = {min(lo.x, at.x), min(lo.y, at.y)}
        hi = {max(hi.x, at.x), max(hi.y, at.y)}
    }
    return lo.x < part[2] && hi.x > part[0] && lo.y < part[3] && hi.y > part[1]
}

@(private="file")
_filter_reach :: proc(f: common.EffectFilter) -> f32 {
    reach := f.blur * 3
    for s in f.shadows {
        sr := max(abs(s.x), abs(s.y)) + s.blur * 3
        if sr > reach do reach = sr
    }
    return reach
}

@(private="file")
_clip_part :: proc(world: common.Mat3x3, r: common.Rect) -> Maybe(redraw.Box) {
    part, partial := _part.?
    if !partial do return nil
    lo, hi := [2]f32{max(f32), max(f32)}, [2]f32{min(f32), min(f32)}
    for corner in ([4][2]f32{{r.x, r.y}, {r.x + r.w, r.y}, {r.x + r.w, r.y + r.h}, {r.x, r.y + r.h}}) {
        at := world * [3]f32{corner.x, corner.y, 1}
        lo = {min(lo.x, at.x), min(lo.y, at.y)}
        hi = {max(hi.x, at.x), max(hi.y, at.y)}
    }
    return redraw.Box{max(part[0], lo.x), max(part[1], lo.y), min(part[2], hi.x), min(part[3], hi.y)}
}

@(private="file")
_sync_clips :: proc(p: painter.Painter, cur: ^[]^Node, want: []^Node) {
    shared := 0
    limit := min(len(cur^), len(want))
    for shared < limit && cur^[shared] == want[shared] {
        shared += 1
    }
    for _ in shared ..< len(cur^) {
        painter.pop_clip(p)
    }
    for j in shared ..< len(want) {
        a := want[j]
        painter.push_clip(p, node.Clip_Rect(a), a.clip_mode, a.clip_radius)
    }
    cur^ = want
}

@(private="file", optimization_mode="favor_size")
draw_ctx :: proc(p: painter.Painter, ctx: ^Stacking_Context, clips_pushed := false) {
    n := ctx.node
    filter, layered := node.Resolve_Filter(n)
    layer_bounds: common.Rect
    if layered {
        layer_bounds = extent(n, n.rect)
        reach := _filter_reach(filter)
        expanded := common.Rect{layer_bounds.x - reach, layer_bounds.y - reach, layer_bounds.w + 2 * reach, layer_bounds.h + 2 * reach}
        if !_reaches(ctx.world, expanded) do return
    }
    if !clips_pushed {
        for a in ctx.clips do painter.push_clip(p, node.Clip_Rect(a), a.clip_mode, a.clip_radius)
    }
    transform := node.Resolve_Transform(n)
    transformed := transform != common.IDENTITY_TRANSFORM
    if transformed do painter.push_transform(p, transform, {n.rect.x, n.rect.y})
    saved_part := _part
    if layered {
        painter.push_layer(p, layer_bounds, filter)
        if part, partial := _part.?; partial {
            reach := _filter_reach(filter)
            if reach > 0 {
                _part = redraw.Box{part[0] - reach, part[1] - reach, part[2] + reach, part[3] + reach}
            }
        }
    }

    redraw.check_node(n)
    if n.draw != nil && _reaches(ctx.world, n->paint_box()) {
        previous := telemetry.owner_enter(n.telemetry_id)
        draw_start := common.profile_begin(.Node_Draw)
        n->draw()
        common.profile_end(.Node_Draw, draw_start)
        telemetry.owner_leave(previous)
    }
    clipped := n.clip_mode != .None
    clip_saved_part := _part
    skip_children := false
    if clipped {
        cr := node.Clip_Rect(n)
        if !_reaches(ctx.world, cr) {
            skip_children = true
        } else {
            painter.push_clip(p, cr, n.clip_mode, n.clip_radius)
            if n.clip_x && n.clip_y do _part = _clip_part(ctx.world, cr)
        }
    }
    if !skip_children {
        if len(ctx.neg) > 0 {
            active_clips: []^Node
            for &c in ctx.neg {
                _sync_clips(p, &active_clips, c.clips)
                draw_ctx(p, &c, clips_pushed = true)
            }
            _sync_clips(p, &active_clips, nil)
        }
        draw_flow(p, n, ctx.world)
        draw_bars(p, ctx, 0)
        if len(ctx.pos) > 0 {
            active_clips: []^Node
            has_bars := len(ctx.bars) > 0
            for &c, i in ctx.pos {
                _sync_clips(p, &active_clips, c.clips)
                draw_ctx(p, &c, clips_pushed = true)
                if has_bars {
                    draw_bars(p, ctx, i + 1, &active_clips)
                }
            }
            _sync_clips(p, &active_clips, nil)
        }
        if n.scroll != nil && n.scroll.draw != nil {
            scroll_start := common.profile_begin(.Scroll_Draw)
            n.scroll.draw(n)
            common.profile_end(.Scroll_Draw, scroll_start)
        }
    }
    if clipped && !skip_children {
        _part = clip_saved_part
        painter.pop_clip(p)
    }

    if layered {
        _part = saved_part
        painter.pop_layer(p)
    }
    if transformed do painter.pop_transform(p)
    if !clips_pushed {
        for _ in ctx.clips do painter.pop_clip(p)
    }
}

// draw the scrollbars that sit between positive z-index layers, drawn is how many of those layers are already painted
@(private="file")
draw_bars :: proc(p: painter.Painter, ctx: ^Stacking_Context, drawn: int, active_clips: ^[]^Node = nil) {
    for bar in ctx.bars {
        // not simply last, a bar must cover its scroller's sticky children
        // but stay under later layers, like a sticky bar of the page
        after := 0
        for layer, i in ctx.pos {
            for at := layer.node.parent; at != nil && at != ctx.node; at = at.parent {
                if at == bar.node do after = i + 1
            }
        }
        if after != drawn do continue
        if active_clips != nil do _sync_clips(p, active_clips, nil)
        for a in bar.clips do painter.push_clip(p, node.Clip_Rect(a), a.clip_mode, a.clip_radius)
        scroll_start := common.profile_begin(.Scroll_Draw)
        bar.node.scroll.draw(bar.node)
        common.profile_end(.Scroll_Draw, scroll_start)
        for _ in bar.clips do painter.pop_clip(p)
    }
}


@(private="file")
extent :: proc(n: ^Node, around: common.Rect, local: common.Mat3x3 = common.Mat3X3_IDENTITY) -> common.Rect {
    out := around
    box := n->paint_box()
    if box.w > 0 || box.h > 0 {
        lo := [2]f32{out.x, out.y}
        hi := [2]f32{out.x + out.w, out.y + out.h}
        for corner in ([4][2]f32{{box.x, box.y}, {box.x + box.w, box.y}, {box.x + box.w, box.y + box.h}, {box.x, box.y + box.h}}) {
            at := local * [3]f32{corner.x, corner.y, 1}
            lo = {min(lo.x, at.x), min(lo.y, at.y)}
            hi = {max(hi.x, at.x), max(hi.y, at.y)}
        }
        out = {lo.x, lo.y, hi.x - lo.x, hi.y - lo.y}
    }
    if n.clip_mode != .None && n.clip_x && n.clip_y do return out
    for c in n.children {
        if c.freed || node.is_hidden(c) do continue
        child_local := local
        if t := node.Resolve_Transform(c); t != common.IDENTITY_TRANSFORM {
            child_local = local * common.transform_at_matrix(t, {c.rect.x, c.rect.y})
        }
        out = extent(c, out, child_local)
    }
    return out
}

@(private="file", optimization_mode="favor_size")
draw_flow :: proc(p: painter.Painter, n: ^Node, world: common.Mat3x3) {
    for c in n.children {
        if c.freed || node.is_hidden(c) || paints_as_layer(c) do continue
        redraw.check_node(c)
        if c.draw != nil && _reaches(world, c->paint_box()) {
            previous := telemetry.owner_enter(c.telemetry_id)
            draw_start := common.profile_begin(.Node_Draw)
            c->draw()
            common.profile_end(.Node_Draw, draw_start)
            telemetry.owner_leave(previous)
        }
        if c.clip_mode != .None {
            // nothing under a clip draw outside it, so skip the subtree when the clip miss the repaint
            // fixed position children are their own stacking context, so they still get drawn elsewhere
            cr := node.Clip_Rect(c)
            if !_reaches(world, cr) do continue
            saved := _part
            painter.push_clip(p, cr, c.clip_mode, c.clip_radius)
            if c.clip_x && c.clip_y do _part = _clip_part(world, cr)
            draw_flow(p, c, world)
            _part = saved
            painter.pop_clip(p)
        } else {
            draw_flow(p, c, world)
        }
    }
}
