package layout

import YG "src:yoga"

import "src:core/common"
import "src:core/scroll"
import "src:core/node"
import "src:core/platform"
import "src:core/redraw"
import "src:core/signal"

Node :: node.BaseNode

Deferred :: struct {
    callback: proc(state: rawptr),
    state:    rawptr
}

// where a style system plug into update
// flush run before layout, settle run after and return true when layout must run again
Style_Hooks :: struct {
    flush:  proc(root: ^Node, avail_w, avail_h: f32),
    settle: proc(root: ^Node) -> bool,
}

@(private, thread_local)
_deferred: [dynamic]Deferred

@(private, thread_local)
_pending_free: [dynamic]^Node

@(private, thread_local)
_nodes: [dynamic]^Node

@(private, thread_local)
_last_avail: map[^Node][2]f32

@(thread_local)
style_hooks: Style_Hooks

@(private, thread_local)
_point_scale: f32

SETTLE_PASSES :: 6

Defer :: proc(callback: proc(state: rawptr), state: rawptr = nil) {
    append(&_deferred, Deferred{callback = callback, state = state})
}

scheduler_setup :: proc() {
    _deferred = make([dynamic]Deferred)
    _pending_free = make([dynamic]^Node)
    _last_avail = make(map[^Node][2]f32)
}

scheduler_shutdown :: proc() {
    signal.free_graph()
    delete(_deferred)
    delete(_pending_free)
    delete(_nodes)
    _nodes = nil
    node.free_fast_abs_queue()
    delete(_last_avail)
    // a root freed after this still run _forget_avail, so leave the map nil not dangling
    _last_avail = nil
}

// forget the last size of a freed root
// a new root can get the same address and must not inherit the old size
@(private)
_forget_avail :: proc(root: ^Node, _: rawptr) {
    delete_key(&_last_avail, root)
}

update :: proc(root: ^Node, avail_w, avail_h: f32) {
    layout_start := common.profile_begin(.Layout)
    defer common.profile_end(.Layout, layout_start)
    redraw.tick_begin()
    defer redraw.tick_end()
    if w := get_window(root); w != nil && w.loop != nil {
        // do event loop if window contain one
        loop_start := common.profile_begin(.Event_Loop)
        w.loop->update()
        common.profile_end(.Event_Loop, loop_start)
    }
    signal_start := common.profile_begin(.Signal_Flush)
    signal.flush()
    common.profile_end(.Signal_Flush, signal_start)

    deferred_start := common.profile_begin(.Deferred)
    run_deferred()
    flush_pending_free()
    common.profile_end(.Deferred, deferred_start)

    if style_hooks.flush != nil {
        style_start := common.profile_begin(.Style_Flush)
        style_hooks.flush(root, avail_w, avail_h)
        common.profile_end(.Style_Flush, style_start)
    }

    cfg := cast(YG.ConfigRef)YG.ConfigGetDefault()
    scale: f32 = 1
    if w := get_window(root); w != nil && w.scale > 0 do scale = w.scale
    scale_changed := scale != _point_scale
    if scale_changed {
        _point_scale = scale
        YG.ConfigSetPointScaleFactor(cfg, scale)
    }

    prev, seen := _last_avail[root]
    size_changed := !seen || prev != [2]f32{avail_w, avail_h}
    root_dirty := YG.NodeIsDirty(root.raw)
    changed := size_changed || scale_changed || root_dirty
    if size_changed do common.profile_count(.Layout_Size_Changed)
    if scale_changed do common.profile_count(.Layout_Scale_Changed)
    if root_dirty do common.profile_count(.Layout_Root_Dirty)
    if !seen do root->add_hook(.Before_Free, _forget_avail, nil)
    _last_avail[root] = {avail_w, avail_h}

    clear(&_nodes)
    nodes := &_nodes
    // Bug fix unsettled squeezed-flex pass can
    // push subtrees to huge coordinates where f32 pixel rounding collapses or just blows up sizes
    // and Yoga cache won't re-round clean subtrees after pins land.
    fast_moved := node.take_fast_abs_moved()
    unrounded := false
    if changed {
        if size_changed || scale_changed {
            node.flush_fast_abs()
        }
        pins_start := common.profile_begin(.Release_Pins)
        release_pins(root, size_changed || scale_changed)
        common.profile_end(.Release_Pins, pins_start)
        _calculate(root, avail_w, avail_h)
        for pass in 0 ..< SETTLE_PASSES {
            again := _settle(root)
            absurd := false
            if changed || again {
                pinned_any, hit_absurd := _auto_min(root, pass == 0)
                if pinned_any do again = true
                if hit_absurd do absurd = true
            }
            if !again do break
            common.profile_count(.Layout_Settle_Again)
            if absurd && !unrounded {
                YG.ConfigSetPointScaleFactor(cfg, 0)
                unrounded = true
            }
            changed = true
            _calculate(root, avail_w, avail_h)
        }
    }
    if unrounded {
        YG.ConfigSetPointScaleFactor(cfg, scale)
        _calculate(root, avail_w, avail_h)
        if _settle(root) {
            common.profile_count(.Layout_Settle_Again)
            _calculate(root, avail_w, avail_h)
        }
    }
    rects_start := common.profile_begin(.Cache_Rects)
    cache_rects(nodes, root, 0)
    common.profile_end(.Cache_Rects, rects_start)
    common.profile_count(.Layout_Nodes, len(nodes^))

    if changed {
        notify_start := common.profile_begin(.Notify_Layout)
        for n in nodes^ do notify_layout(n)
        common.profile_end(.Notify_Layout, notify_start)
    }

    process_start := common.profile_begin(.Node_Process)
    for n in nodes^ do process(n)
    common.profile_end(.Node_Process, process_start)

    scroll_start := common.profile_begin(.Scroll_Update)
    scrolled := false
    clamped_holders := make([dynamic]^Node, 0, 4, context.temp_allocator)
    for n in nodes^ {
        port := n.scroll
        if port == nil || n.freed do continue
        holder := port.inner if port.inner != nil else n
        hport := holder.scroll if holder.scroll != nil else port
        before := hport.offset
        if port.update != nil do port.update(n, changed)
        if hport.offset != before do append(&clamped_holders, holder)
        if port.offset != port.applied do scrolled = true
    }
    if scrolled {
        clear(nodes)
        cache_rects(nodes, root, 0)
        for n in nodes^ {
            if port := n.scroll; port != nil && port.update != nil && !n.freed do port.update(n, false)
        }
        common.profile_count(.Layout_Scrolled)
    }
    common.profile_end(.Scroll_Update, scroll_start)

    sticky_start := common.profile_begin(.Sticky)
    for n in nodes^ {
        if !n.freed do stick(n)
    }
    common.profile_end(.Sticky, sticky_start)

    // rects are final here, so damage can be recorded now
    // a node that moved repaint its old and new spot, and damage asked for before layout use the final spot
    damage_start := common.profile_begin(.Settle_Damage)
    waiting := redraw.take_pending()
    // a window that always repaint whole only need to know something moved, not where
    if (changed || scrolled || fast_moved) && redraw.whole() do redraw.mark()
    if changed || scrolled || fast_moved || waiting do root->settle_damage()
    redraw.end_epoch()
    common.profile_end(.Settle_Damage, damage_start)

    for holder in clamped_holders {
        if !holder.freed && holder.scroll != nil {
            scroll.notify_moved(holder)
        }
    }
}

@(private = "file")
_calculate :: proc(root: ^Node, avail_w, avail_h: f32) {
    start := common.profile_begin(.Yoga_Calculate)
    YG.NodeCalculateLayout(root.raw, avail_w, avail_h, .LTR)
    common.profile_end(.Yoga_Calculate, start)
}

@(private = "file")
_settle :: proc(root: ^Node) -> bool {
    if style_hooks.settle == nil do return false
    start := common.profile_begin(.Style_Settle)
    defer common.profile_end(.Style_Settle, start)
    return style_hooks.settle(root)
}

@(private = "file")
_auto_min :: proc(root: ^Node, allow_unpin := true) -> (bool, bool) {
    start := common.profile_begin(.Auto_Min_Size)
    defer common.profile_end(.Auto_Min_Size, start)
    return apply_auto_min_checked(root, allow_unpin)
}

@(private)
stick :: proc(n: ^Node) {
    parent := n.parent
    if _, sticky := node.Resolve_Sticky(n); !sticky || parent == nil do return
    port: ^node.Scroll_Port
    for at := parent; at != nil && port == nil; at = at.parent do port = at.scroll
    if port == nil do return
    border, content := parent->get_rect(.Border), parent->get_rect(.Content)
    box := common.Rect{parent.rect.x + content.x - border.x, parent.rect.y + content.y - border.y, content.w, content.h}
    shift := node.Resolve_Sticky_Shift(n, box, port^)
    if shift != 0 do shift_rects(n, shift)
}

@(private)
shift_rects :: proc(n: ^Node, by: [2]f32) {
    n.rect.x += by.x
    n.rect.y += by.y
    for c in n.children do shift_rects(c, by)
}

@(private)
notify_layout :: proc(n: ^Node) {
    if n.freed do return
    if n.on_layout != nil do n.on_layout(n)
    if n.hooks != nil do n->run_hooks(.After_Layout)
}

@(private)
process :: proc(n: ^Node) {
    if n.freed do return
    if n.process != nil do n.process(n)
}

@(private)
run_deferred :: proc() {
    if len(_deferred) == 0 do return
    batch := _deferred
    _deferred = make([dynamic]Deferred)
    common.profile_count(.Deferred_Calls, len(batch))
    for d in batch do d.callback(d.state)
    delete(batch)
}

@(private)
flush_pending_free :: proc() {
    if len(_pending_free) == 0 do return
    batch := _pending_free
    _pending_free = make([dynamic]^Node)
    queued := make(map[^Node]bool, len(batch), context.temp_allocator)
    for n in batch {
        if n != nil && !n.freed do queued[n] = true
    }
    for n in batch {
        if n == nil || !queued[n] do continue
        covered := false
        for p := n.parent; p != nil; p = p.parent {
            if queued[p] {
                covered = true
                break
            }
        }
        if !covered {
            for o := n.owner; o != nil; o = o.owner {
                if queued[o] {
                    covered = true
                    break
                }
            }
        }
        if covered do continue
        queued[n] = false
        common.profile_count(.Nodes_Freed)
        n->free()
    }
    delete(batch)
}

@(private, optimization_mode="favor_size")
cache_rects :: proc(nodes: ^[dynamic]^Node, n: ^Node, origin: [2]f32, scrolled: [2]f32 = 0) {
    if n.freed || node.is_hidden(n) do return
    shown := origin
    behind := scrolled
    if node.Resolve_Fixed(n) {
        shown += scrolled
        behind = 0
    }
    // read straight from yoga, this run for every node every tick and get_rect cost several times the reads
    raw := n.raw
    n.rect = {
        YG.NodeLayoutGetLeft(raw) + n.fast_abs.delta.x + shown.x,
        YG.NodeLayoutGetTop(raw) + n.fast_abs.delta.y + shown.y,
        YG.NodeLayoutGetWidth(raw), YG.NodeLayoutGetHeight(raw),
    }
    YG.NodeSetHasNewLayout(raw, false)
    append(nodes, n)
    at := [2]f32{n.rect.x, n.rect.y}
    if port := n.scroll; port != nil {
        at -= port.offset
        behind += port.offset
        port.applied = port.offset
    }
    for c in n.children do cache_rects(nodes, c, at, behind)
}

get_window :: proc(n: ^Node) -> ^platform.Window {
    return cast(^platform.Window)(n.window)
}

awake_window :: proc(w: ^platform.Window) {
    w.awaken = true
    w.root.window = w
    _awake_node(w.root)
}

// This get auto propagate when add child in node if node is setup properly
// This cannot be access outside engine cuz every node must have window ctx
@(private="file")
_awake_node :: proc(n: ^Node) {
    if n == nil do return
    if n.awaken do panic("Runtime error: cannot awake node more than one times")
    for c in n.children {
        if n.structural do break
        c._internal_propagate_awake = _awake_node
        c.window = n.window
        c->_internal_propagate_awake()
    }
    for c in n._internal_children {
        if !c.structural || c.awaken do continue
        c._internal_propagate_awake = _awake_node
        c.window = n.window
        c->_internal_propagate_awake()
    }
    n._internal_propagate_awake = _awake_node
    n.queue_free = _queue_free_node
    n.awaken = true
    if n.on_awake != nil {
        n->on_awake()
    }
    n->run_hooks(.After_Awake)
}

@(private="file")
_queue_free_node :: proc(self: ^Node) -> node.Node_Error {
    if self == nil || self.queued_free do return node.Node_Error.None
    self.queued_free = true
    append(&_pending_free, self)
    return node.Node_Error.None
}
