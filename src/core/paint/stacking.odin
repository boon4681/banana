package paint

import "base:runtime"
import "core:slice"
import "src:core/node"
import "src:core/common"

Node :: node.BaseNode

Stacking_Context :: struct {
    node: ^Node,
    // the transforms from the root down to this context, for this frame
    local:      common.Mat3x3,
    world:      common.Mat3x3,
    inverse:    common.Mat3x3,
    invertible: bool,

    clip_inverse:    common.Mat3x3,
    clip_invertible: bool,
    clips: []^Node,
    neg:   []Stacking_Context,
    pos:   []Stacking_Context,
    bars:  []Pending,
}

@(private)
Pending :: struct {
    node:  ^Node,
    clips: []^Node,
    // an absolute node with z-index auto: painted in the parent's positive layers in tree order,
    // but not a stacking context, so its own positioned descendants were collected into the parent
    layer: bool,
    bars:  []Pending,
}

is_stacking_context :: proc(n: ^Node) -> bool {
    if n.parent == nil do return true
    if n.creates_stacking_context || n.z_index != 0 do return true
    if n._internal_style == nil do return false
    s := cast(^node.Style)n._internal_style
    return s.filter != nil || (s.has_opacity && s.opacity < 1) || s.sticky != nil || s.fixed || s.transform != common.IDENTITY_TRANSFORM
}

// painted in a stacking context's layers instead of its flow pass
paints_as_layer :: proc(n: ^Node) -> bool {
    return is_stacking_context(n) || node.Resolve_Absolute(n)
}

// CSS containing block for position: fixed (root, or any element with transform or filter)
@(private)
is_fixed_containing_block :: proc(n: ^Node) -> bool {
    if n.parent == nil do return true
    if n._internal_style == nil do return false
    s := cast(^node.Style)n._internal_style
    return s.filter != nil || s.transform != common.IDENTITY_TRANSFORM
}

build :: proc(root: ^Node, allocator := context.temp_allocator, need_inverse := true) -> Stacking_Context {
    return build_ctx(root, nil, common.Mat3X3_IDENTITY, common.Mat3X3_IDENTITY, true, allocator, need_inverse = need_inverse)
}

@(private, optimization_mode="favor_size")
build_ctx :: proc(
    n: ^Node,
    clips: []^Node,
    parent_world: common.Mat3x3,
    parent_inverse: common.Mat3x3,
    parent_invertible: bool,
    allocator: runtime.Allocator,
    layer: ^Pending = nil,
    fixed_neg: ^[dynamic]Pending = nil,
    fixed_pos: ^[dynamic]Pending = nil,
    need_inverse := true,
) -> Stacking_Context {
    t := node.Resolve_Transform(n)
    local, world, inverse: common.Mat3x3
    invertible: bool
    if t == common.IDENTITY_TRANSFORM {
        local = common.Mat3X3_IDENTITY
        world = parent_world
        inverse = parent_inverse
        invertible = parent_invertible
    } else {
        local = common.transform_at_matrix(t, {n.rect.x, n.rect.y})
        world = parent_world * local
        if need_inverse {
            inverse, invertible = common.affine_inverse(world)
        }
    }
    ctx := Stacking_Context{
        node = n,
        local = local,
        world = world,
        inverse = inverse,
        invertible = invertible,
        clip_inverse = parent_inverse,
        clip_invertible = parent_invertible,
        clips = clips,
    }
    if layer != nil {
        ctx.bars = layer.bars
        return ctx
    }
    if len(n.children) == 0 {
        return ctx
    }

    neg := make([dynamic]Pending, context.temp_allocator)
    pos := make([dynamic]Pending, context.temp_allocator)
    clip_stack := make([dynamic]^Node, context.temp_allocator)
    bars := make([dynamic]Pending, allocator)

    owns_fixed := fixed_neg == nil || is_fixed_containing_block(n)
    hoisted_neg, hoisted_pos: [dynamic]Pending
    if owns_fixed {
        hoisted_neg = make([dynamic]Pending, context.temp_allocator)
        hoisted_pos = make([dynamic]Pending, context.temp_allocator)
    }
    f_neg := &hoisted_neg if owns_fixed else fixed_neg
    f_pos := &hoisted_pos if owns_fixed else fixed_pos

    collect(n, &clip_stack, &neg, &pos, &bars, f_neg, f_pos, allocator)
    ctx.bars = bars[:]

    // stable sort cuz css keep tree order for equal z-index
    if len(neg) > 1 do slice.stable_sort_by(neg[:], less_z)
    if len(pos) > 1 do slice.stable_sort_by(pos[:], less_z)
    if len(pos) > 1 do lift_overlays(&pos, n)

    neg_out: [dynamic]Stacking_Context
    if len(neg) > 0 {
        neg_out = make([dynamic]Stacking_Context, 0, len(neg), allocator)
        for p in neg do append(&neg_out, build_ctx(p.node, p.clips, world, inverse, invertible, allocator, nil, f_neg, f_pos, need_inverse))
    }
    pos_out: [dynamic]Stacking_Context
    if len(pos) > 0 {
        pos_out = make([dynamic]Stacking_Context, 0, len(pos), allocator)
        for &p in pos do append(&pos_out, build_ctx(p.node, p.clips, world, inverse, invertible, allocator, &p if p.layer else nil, f_neg, f_pos, need_inverse))
    }

    if owns_fixed {
        if len(hoisted_neg) > 0 {
            if len(neg_out) == 0 do neg_out = make([dynamic]Stacking_Context, 0, len(hoisted_neg), allocator)
            for i := 0; i < len(hoisted_neg); i += 1 {
                p := hoisted_neg[i]
                append(&neg_out, build_ctx(p.node, nil, world, inverse, invertible, allocator, nil, f_neg, f_pos, need_inverse))
            }
            slice.stable_sort_by(neg_out[:], less_ctx_z)
        }
        if len(hoisted_pos) > 0 {
            if len(pos_out) == 0 do pos_out = make([dynamic]Stacking_Context, 0, len(hoisted_pos), allocator)
            for i := 0; i < len(hoisted_pos); i += 1 {
                p := hoisted_pos[i]
                append(&pos_out, build_ctx(p.node, nil, world, inverse, invertible, allocator, nil, f_neg, f_pos, need_inverse))
            }
            slice.stable_sort_by(pos_out[:], less_ctx_z)
        }
    }

    ctx.neg = neg_out[:]
    ctx.pos = pos_out[:]
    return ctx
}

@(private, optimization_mode="favor_size")
collect :: proc(
    n: ^Node,
    clip_stack: ^[dynamic]^Node,
    neg, pos, bars: ^[dynamic]Pending,
    fixed_neg, fixed_pos: ^[dynamic]Pending,
    allocator: runtime.Allocator
) {
    clips_snap: []^Node
    for c in n.children {
        if c.freed || node.is_hidden(c) do continue
        if is_stacking_context(c) {
            if node.Resolve_Fixed(c) {
                // a fixed node escapes intermediate stacking-context clips up to its fixed containing block
                append(c.z_index < 0 ? fixed_neg : fixed_pos, Pending{node = c, clips = nil})
            } else {
                if len(clip_stack) > 0 && clips_snap == nil {
                    clips_snap = slice.clone(clip_stack[:], allocator)
                }
                p := Pending{node = c, clips = clips_snap}
                append(c.z_index < 0 ? neg : pos, p)
            }
        } else if node.Resolve_Absolute(c) {
            // css paint it with the positioned z-index 0 layers, so a later stacking context in flow can't cover it
            if len(clip_stack) > 0 && clips_snap == nil {
                clips_snap = slice.clone(clip_stack[:], allocator)
            }
            p := Pending{node = c, clips = clips_snap, layer = true}
            // the layer paint its own flow, so the scrollbars inside it go with it, not under it in the parent
            inner := make([dynamic]Pending, allocator)
            at := len(pos)
            append(pos, p)
            pushed := c.clip_mode != .None
            if pushed do append(clip_stack, c)
            collect(c, clip_stack, neg, pos, &inner, fixed_neg, fixed_pos, allocator)
            if pushed do pop(clip_stack)
            pos[at].bars = inner[:]
        } else {
            pushed := c.clip_mode != .None
            if pushed do append(clip_stack, c)
            if c.scroll != nil && c.scroll.draw != nil {
                append(bars, Pending{node = c, clips = slice.clone(clip_stack[:], allocator)})
            }
            collect(c, clip_stack, neg, pos, bars, fixed_neg, fixed_pos, allocator)
            if pushed do pop(clip_stack)
        }
    }
}

@(private)
less_z :: proc(a, b: Pending) -> bool {
    return a.node.z_index < b.node.z_index
}

@(private)
less_ctx_z :: proc(a, b: Stacking_Context) -> bool {
    return a.node.z_index < b.node.z_index
}

@(private)
lift_overlays :: proc(pos: ^[dynamic]Pending, root: ^Node) {
    for i := len(pos) - 1; i >= 0; i -= 1 {
        owner := pos[i].node.parent
        if owner == nil || owner.scroll == nil do continue
        inner := owner.scroll.inner
        if inner == nil || pos[i].node == inner do continue
        last := i
        for j in i + 1 ..< len(pos) {
            if inside(pos[j].node, inner, root) do last = j
        }
        if last == i do continue
        p := pos[i]
        ordered_remove(pos, i)
        inject_at(pos, last, p)
    }
}

@(private)
inside :: proc(n, ancestor, root: ^Node) -> bool {
    for at := n; at != nil && at != root; at = at.parent {
        if at == ancestor do return true
    }
    return false
}
