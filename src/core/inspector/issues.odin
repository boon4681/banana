package inspector

import "core:fmt"
import "core:hash"
import "core:slice"
import "src:core/common"
import "src:core/painter"
import "src:core/telemetry"

C_PILL        :: Color{61, 49, 28, 255}
C_PILL_HOVER  :: Color{76, 61, 34, 255}
C_PILL_EDGE   :: Color{201, 142, 53, 255}
C_PILL_TEXT   :: Color{253, 214, 140, 255}
C_BAD_TAG     :: Color{78, 38, 36, 255}

Issue_Kind :: enum u8 {
    Bad_Free,
    Still_Held,
}

Issue_Filter :: enum u8 {
    All,
    Bad_Frees,
    Still_Held,
}

ISSUE_TAG := [Issue_Kind]string{
    .Bad_Free   = "Bad free",
    .Still_Held = "Still held",
}

Issue :: struct {
    kind:      Issue_Kind,
    key:       u64,
    bad:       int,
    owner:     u32,
    problem:   string,
    src:       string,
    procedure: string,
    blocks:    i64,
    bytes:     i64,
    frame:     int,
}

Issue_Col :: enum u8 {
    Kind,
    Problem,
    Source,
    Procedure,
    Blocks,
    Bytes,
    Frame,
}

Issue_Column :: struct {
    col:     Issue_Col,
    caption: string,
    w:       f32,
    right:   bool,
}

issues_show :: proc(v: ^Memory_View, shown: bool) {
    v.issues_open = shown
    v.issue_filter = .All
    if shown && len(v.issues) > 0 {
        v.issue_sel = v.issues[0].key
    }
    _mem_changed(v)
}

@(private)
_issues_refresh :: proc(v: ^Memory_View, held: map[u32]telemetry.Held) {
    clear(&v.issues)
    telemetry.bad_frees_read(&v.bad_frees)
    for bad, i in v.bad_frees {
        if _hidden_sub(v, bad.subsystem) {
            continue
        }
        src := _loc_label(bad.location)
        append(&v.issues, Issue{
            kind      = .Bad_Free,
            key       = hash.fnv64a(transmute([]byte)fmt.tprintf("%s:%d:%v", src, bad.location.column, bad.twice)),
            bad       = i,
            problem   = "Freed the same allocation twice" if bad.twice else "Freed a pointer that is not a live allocation",
            src       = src,
            procedure = bad.location.procedure,
            blocks    = i64(bad.count),
            frame     = min(bad.last, _latest(v)),
        })
    }

    Largest :: struct {
        site:  u32,
        bytes: i64,
    }
    largest := make(map[u32]Largest, 16, context.temp_allocator)
    for leak in v.leaks {
        largest[leak.owner] = {}
    }
    for key, block in v.census {
        best, wanted := largest[key.owner]
        if !wanted || int(key.site) >= len(v.sites) || _hidden_sub(v, v.sites[key.site].subsystem) {
            continue
        }
        if block.bytes > best.bytes {
            largest[key.owner] = {key.site, block.bytes}
        }
    }
    for leak in v.leaks {
        issue := Issue{
            kind    = .Still_Held,
            key     = u64(leak.owner),
            owner   = leak.owner,
            problem = fmt.tprintf("%s was freed but holds memory", _node_name(v, leak.owner)),
            blocks  = held[leak.owner].blocks,
            bytes   = held[leak.owner].bytes,
            frame   = leak.frame,
        }
        if best := largest[leak.owner]; best.bytes > 0 {
            issue.src = _site_label(v, int(best.site))
            issue.procedure = _site_proc(v, int(best.site))
        }
        append(&v.issues, issue)
    }
    slice.stable_sort_by(v.issues[:], proc(a, b: Issue) -> bool {
        if a.kind != b.kind {
            return a.kind < b.kind
        }
        return a.bytes > b.bytes
    })
}

@(private)
_issues_listed :: proc(v: ^Memory_View) -> []Issue {
    listed := make([dynamic]Issue, 0, len(v.issues), context.temp_allocator)
    for issue in v.issues {
        if v.issue_filter == .Bad_Frees && issue.kind != .Bad_Free {
            continue
        }
        if v.issue_filter == .Still_Held && issue.kind != .Still_Held {
            continue
        }
        append(&listed, issue)
    }
    return listed[:]
}

@(private)
_issue_selected :: proc(v: ^Memory_View) -> (Issue, bool) {
    for issue in _issues_listed(v) {
        if issue.key == v.issue_sel {
            return issue, true
        }
    }
    return {}, false
}

@(private)
_issue_step :: proc(v: ^Memory_View, step: int) {
    listed := _issues_listed(v)
    if len(listed) == 0 {
        return
    }
    at := -1
    for issue, i in listed {
        if issue.key == v.issue_sel {
            at = i
        }
    }
    v.issue_sel = listed[0 if at < 0 else clamp(at + step, 0, len(listed) - 1)].key
    _mem_changed(v)
}

@(private)
_issue_pill_paint :: proc(v: ^Memory_View, p: painter.Painter, right, cy: f32) -> f32 {
    b := &v.body_text
    n := len(v.issues)
    caption := fmt.tprintf("%s %s", _fmt_n(n), "issue" if n == 1 else "issues")
    w := text_width(b, caption) + 38
    r := common.Rect{right - w, cy - 12, w, 24}
    painter.rect(p, r, C_PILL_HOVER if _hot(v, r) else C_PILL, RADIUS_MD)
    if v.issues_open {
        painter.border(p, r, C_PILL_EDGE, 1, RADIUS_MD)
    }
    icon_paint(&v.tools, p, .Warning, {r.x + 9, cy - 7, 14, 14}, C_PILL_TEXT)
    text_draw(b, r.x + 29, _text_y(b, cy), caption, C_PILL_TEXT, v.scale)
    append(&v.strip_hits, Mem_Hit{rect = r, kind = .Issues})
    return r.x
}

@(private)
_issues_head_paint :: proc(v: ^Memory_View, p: painter.Painter, r: common.Rect) {
    b := &v.body_text
    cy := r.y + r.h * 0.5
    bad := 0
    for issue in v.issues {
        if issue.kind == .Bad_Free {
            bad += 1
        }
    }
    captions := [3]string{
        fmt.tprintf("All %s", _fmt_n(len(v.issues))),
        fmt.tprintf("Bad frees %s", _fmt_n(bad)),
        fmt.tprintf("Still held %s", _fmt_n(len(v.issues) - bad)),
    }
    x := r.x + 12
    text_strong(b, x, _text_y(b, cy), "Issues", TEXT, v.scale)
    x += text_width(b, "Issues") + 9
    right := r.x + r.w - 12 - _segments_w(v, captions[:])
    note := fmt.tprintf("%s found in this recording", _fmt_n(len(v.issues)))
    if x + text_width(b, note) < right - 10 {
        text_draw(b, x, _text_y(b, cy), note, TEXT_DIM, v.scale)
    }
    _segments_paint(v, p, right, cy, captions[:], int(v.issue_filter), .Issue_Filter)
    text_flush(b, p)
}

@(private = "file")
_issue_columns :: proc(w: f32) -> []Issue_Column {
    out := make([dynamic]Issue_Column, 0, len(Issue_Col), context.temp_allocator)
    append(&out, Issue_Column{.Kind, "Kind", 88, false})
    append(&out, Issue_Column{.Problem, "Problem", 0, false})
    append(&out, Issue_Column{.Source, "Source", 200, false})
    append(&out, Issue_Column{.Procedure, "Procedure", 130, false})
    append(&out, Issue_Column{.Blocks, "Blocks", 60, true})
    append(&out, Issue_Column{.Bytes, "Bytes", 74, true})
    append(&out, Issue_Column{.Frame, "Frame", 64, true})
    for drop in ([3]Issue_Col{.Procedure, .Blocks, .Source}) {
        fixed := f32(0)
        for c in out {
            fixed += c.w
        }
        if fixed + 240 <= w {
            break
        }
        for c, i in out {
            if c.col == drop {
                ordered_remove(&out, i)
                break
            }
        }
    }
    fixed := f32(0)
    for c in out {
        fixed += c.w
    }
    for &c in out {
        if c.col == .Problem {
            c.w = max(w - fixed, 120)
        }
    }
    return out[:]
}

@(private)
_issues_columns_paint :: proc(v: ^Memory_View, p: painter.Painter, r: common.Rect) {
    b := &v.body_text
    ty := _text_y(b, r.y + r.h * 0.5)
    x := r.x
    for c in _issue_columns(r.w) {
        if c.right {
            _put_right(v, b, x + c.w - 10, ty, c.caption, TEXT_DIM)
        } else {
            text_draw(b, x + 12, ty, c.caption, TEXT_DIM, v.scale)
        }
        x += c.w
    }
    text_flush(b, p)
}

@(private)
_issues_table_paint :: proc(v: ^Memory_View, p: painter.Painter, r: common.Rect) {
    b := &v.body_text
    sm := &v.small_text
    listed := _issues_listed(v)
    if len(listed) == 0 {
        caption := "No issues found."
        text_draw(b, r.x + (r.w - text_width(b, caption)) * 0.5, r.y + 24, caption, TEXT_FAINT, v.scale)
        text_flush(b, p)
        return
    }
    view := v.table.rect
    over := common.rect_intersect(view, v.mouse.x, v.mouse.y)
    columns := _issue_columns(r.w)
    for issue, i in listed {
        row := common.Rect{r.x, r.y + f32(i) * MEM_ROW_H, r.w, MEM_ROW_H}
        if row.y + row.h < view.y || row.y > view.y + view.h {
            continue
        }
        if issue.key == v.issue_sel {
            painter.rect(p, row, ROW_SELECT)
        } else if over && _hot(v, row) {
            painter.rect(p, row, ROW_HOVER)
        }
        painter.rect(p, {row.x, row.y + row.h - 1, row.w, 1}, C_ROW_LINE)
        cy := row.y + row.h * 0.5
        ty := _text_y(b, cy)
        x := row.x
        for c in columns {
            room := c.w - 22
            right := x + c.w - 10
            switch c.col {
            case .Kind:
                caption := ISSUE_TAG[issue.kind]
                bad := issue.kind == .Bad_Free
                painter.rect(p, {x + 12, cy - 8, text_width(sm, caption) + 12, 16}, C_BAD_TAG if bad else C_PILL, RADIUS_SM)
                text_draw(sm, x + 18, _text_y(sm, cy), caption, DANGER if bad else C_PILL_TEXT, v.scale)
            case .Problem:
                text_draw(b, x + 12, ty, text_fit(b, issue.problem, room), TEXT, v.scale)
            case .Source:
                text_draw(b, x + 12, ty, text_fit(b, issue.src, room), ACCENT, v.scale)
            case .Procedure:
                text_draw(b, x + 12, ty, text_fit(b, issue.procedure, room), TEXT_DIM, v.scale)
            case .Blocks:
                _put_right(v, b, right, ty, _fmt_n(int(issue.blocks)), TEXT)
            case .Bytes:
                _put_right(v, b, right, ty, _fmt_b(f64(issue.bytes)) if issue.bytes > 0 else "-", TEXT)
            case .Frame:
                _put_right(v, b, right, ty, _fmt_n(issue.frame), TEXT_DIM)
            }
            x += c.w
        }
    }
    text_flush(b, p)
    text_flush(sm, p)
}

@(private)
_issue_down :: proc(v: ^Memory_View, y: f32) -> bool {
    at := int(y / MEM_ROW_H)
    listed := _issues_listed(v)
    if y < 0 || at >= len(listed) {
        return false
    }
    v.issue_sel = listed[at].key
    _mem_changed(v)
    return true
}

@(private)
_mb_paragraph :: proc(mb: ^Mem_Builder, s: string, color := TEXT_DIM) {
    for line in text_wrap(&mb.v.body_text, s, mb.right - mb.left) {
        _mb_text(mb, mb.left, mb.y, line, color)
        mb.y += 16
    }
}

@(private = "file")
_mb_place :: proc(mb: ^Mem_Builder, title, procedure, src: string) {
    _mb_section(mb, title, "")
    room := mb.right - mb.left
    if procedure != "" {
        _mb_text(mb, mb.left, mb.y, text_fit(&mb.v.body_text, procedure, room), TEXT)
        mb.y += 17
    }
    _mb_text(mb, mb.left, mb.y, text_fit(&mb.v.body_text, src, room), ACCENT)
    mb.y += 17
}

@(private)
_side_issue :: proc(v: ^Memory_View, mb: ^Mem_Builder, issue: Issue, end: int) {
    if issue.kind == .Still_Held {
        _side_node(v, mb, _node_row(v, issue.owner), end)
        _side_button(mb, "Show in the node table", .Node, int(issue.owner))
        return
    }
    bad := v.bad_frees[issue.bad]
    _mb_header(mb, "Bad free", fmt.tprintf("in frame %s", _fmt_n(issue.frame)))
    _mb_fact(mb, "Pointer", fmt.tprintf("0x%X", u64(bad.address)))
    _mb_fact(mb, "Times", _fmt_n(bad.count))
    if bad.count > 1 {
        _mb_fact(mb, "First seen", fmt.tprintf("frame %s", _fmt_n(min(bad.first, _latest(v)))))
    }
    _mb_fact(mb, "Thread", "main" if bad.main_thread else fmt.tprintf("%d", bad.thread))
    if bad.owner != 0 {
        _mb_fact(mb, "Component", _comp_name(v, bad.owner, .Nodes))
    }
    _mb_place(mb, "Freed at", bad.location.procedure, _loc_label(bad.location))
    if bad.twice {
        _mb_place(mb, "First freed at", bad.first_freed.procedure, _loc_label(bad.first_freed))
    }
    _mb_section(mb, "What this means", "")
    if bad.twice {
        _mb_paragraph(mb, "This allocation had already been freed. Without the tracker the second free can damage the heap.")
    } else {
        _mb_paragraph(mb, "The address came from a different allocator, or it was freed long before. The heap may be damaged after this point.")
    }
    _mb_section(mb, "Call stack", "")
    when telemetry.FORWARD_DOUBLE_FREES {
        _mb_paragraph(mb, "Printed in full when the app exits.")
    } else {
        _mb_paragraph(mb, "Not recorded. Build with BANANA_BACKTRACE to get the full stack when the app exits.")
    }
}
