package style

import "base:runtime"
import "core:strings"
import "core:math"

create :: proc(tree: Tree_API, allocator := context.allocator) -> ^Engine {
    e := new(Engine, allocator)
    e.tree = tree
    e.allocator = allocator
    e.node_lookup = make(map[Node_Id]int, allocator)
    e.custom_names = make(map[string]int, allocator)
    e.families = make([dynamic][]string, allocator)
    e.expressions = make([dynamic]Expression, allocator)
    e.transforms = make([dynamic]Transform_List, allocator)
    e.events = make([dynamic]Motion_Event, allocator)
    append(&e.families, nil)
    append(&e.expressions, Expression{})
    append(&e.transforms, Transform_List{})
    e.tracks = make([dynamic][]Track, allocator)
    append(&e.tracks, nil)
    e.shadows = make([dynamic][]Shadow, allocator)
    append(&e.shadows, nil)
    e.gradients = make([dynamic]Gradient, allocator)
    append(&e.gradients, Gradient{})
    e.areas = make([dynamic][]Area, allocator)
    append(&e.areas, nil)
    e.filters = make([dynamic]Filter, allocator)
    append(&e.filters, Filter{})
    e.next_sheet = 1
    e.dirty = true
    e.sheets_dirty = true
    e.tree_dirty = true
    e.environment.root_font_size = 16
    return e
}
@(private)
free_record :: proc(node: Record) {
    free_declarations(node.inline); delete(node.transitions); delete(node.tweens)
    free_motion(node.inline_motion)
    free_custom(node.inline_custom)
    delete(node.custom)
    delete(node.sheet_custom_winning)
    delete(node.sheet_custom_tiers)
    for pseudo in node.sheet_winning_pseudo { free(pseudo) }
    free(node.sheet_winners)
    for style in node.pseudo { free(style) }
    for playback in node.animations { free_playback(playback) }
    delete(node.animations)
}
destroy :: proc(e: ^Engine) {
    if e == nil { return }
    context.allocator = e.allocator
    for sheet in e.sheets { free_sheet(sheet.desc) }
    for node in e.nodes { free_record(node) }
    for names in e.families {
        for name in names { delete(name) }
        delete(names)
    }
    for slot in e.expressions { delete(slot.ops) }
    for slot in e.transforms { delete(slot.ops) }
    for name in e.custom_names { delete(name) }
    for list in e.tracks { delete(list) }
    delete(e.tracks)
    for list in e.shadows { delete(list) }
    delete(e.shadows)
    for gradient in e.gradients { delete(gradient.stops) }
    delete(e.gradients)
    for list in e.areas { delete(list) }
    delete(e.areas)
    for filter in e.filters { delete(filter.shadows) }
    delete(e.filters)
    free_rule_index(e)
    delete(e.idx_id); delete(e.idx_class); delete(e.idx_tag); delete(e.idx_universal)
    clear_events(e)
    delete(e.sheets); delete(e.nodes); delete(e.changes); delete(e.families)
    delete(e.expressions); delete(e.transforms); delete(e.custom_names); delete(e.events)
    delete(e.node_lookup)
    delete(e.order)
    free(e)
}
@(private)
intern_family :: proc(e: ^Engine, names: []string) -> f32 {
    search: for known, i in e.families {
        if len(known) != len(names) { continue }
        for name, j in names { if known[j] != name { continue search } }
        return f32(i)
    }
    owned := make([]string, len(names))
    for name, i in names { owned[i] = strings.clone(name) }
    append(&e.families, owned)
    return f32(len(e.families)-1)
}
@(private)
intern_tracks :: proc(e: ^Engine, list: []Track) -> f32 {
    search: for known, i in e.tracks {
        if len(known) != len(list) { continue }
        for track, j in list { if known[j] != track { continue search } }
        return f32(i)
    }
    owned := make([]Track, len(list))
    copy(owned, list)
    append(&e.tracks, owned)
    return f32(len(e.tracks)-1)
}
@(private)
intern_shadows :: proc(e: ^Engine, list: []Shadow) -> f32 {
    search: for known, i in e.shadows {
        if len(known) != len(list) { continue }
        for shadow, j in list { if known[j] != shadow { continue search } }
        return f32(i)
    }
    owned := make([]Shadow, len(list))
    copy(owned, list)
    append(&e.shadows, owned)
    return f32(len(e.shadows)-1)
}
shadows :: proc(e: ^Engine, v: Value) -> []Shadow {
    i := int(v.number)
    return e.shadows[i] if e != nil && v.kind == .Shadows && i >= 0 && i < len(e.shadows) else nil
}
@(private)
intern_gradient :: proc(e: ^Engine, g: Gradient) -> f32 {
    search: for known, i in e.gradients {
        if known.kind != g.kind || known.shape != g.shape || known.extent != g.extent || known.corner != g.corner || known.angle != g.angle {
            continue
        }
        if known.size_px != g.size_px || known.size_percent != g.size_percent {
            continue
        }
        if known.center_px != g.center_px || known.center_percent != g.center_percent || len(known.stops) != len(g.stops) {
            continue
        }
        for stop, j in g.stops { if known.stops[j] != stop { continue search } }
        return f32(i)
    }
    owned := g
    owned.stops = make([]Gradient_Stop, len(g.stops))
    copy(owned.stops, g.stops)
    append(&e.gradients, owned)
    return f32(len(e.gradients)-1)
}
gradient :: proc(e: ^Engine, v: Value) -> (Gradient, bool) {
    i := int(v.number)
    if e == nil || v.kind != .Gradient || i <= 0 || i >= len(e.gradients) { return {}, false }
    return e.gradients[i], true
}
@(private)
intern_filter :: proc(e: ^Engine, f: Filter) -> f32 {
    search: for known, i in e.filters {
        if i == 0 || known.blur != f.blur || known.color != f.color || known.offset != f.offset || len(known.shadows) != len(f.shadows) { continue }
        for shadow, j in f.shadows { if known.shadows[j] != shadow { continue search } }
        return f32(i)
    }
    owned := f
    owned.shadows = make([]Shadow, len(f.shadows))
    copy(owned.shadows, f.shadows)
    append(&e.filters, owned)
    return f32(len(e.filters)-1)
}
// get the filter of a computed value
// the shadows belong to the engine, dont free them. they live until destroy
filter :: proc(e: ^Engine, v: Value) -> (Filter, bool) {
    i := int(v.number)
    if e == nil || v.kind != .Filter || i <= 0 || i >= len(e.filters) { return {}, false }
    return e.filters[i], true
}
@(private)
intern_areas :: proc(e: ^Engine, list: []Area) -> f32 {
    search: for known, i in e.areas {
        if len(known) != len(list) { continue }
        for area, j in list { if known[j] != area { continue search } }
        return f32(i)
    }
    owned := make([]Area, len(list))
    copy(owned, list)
    append(&e.areas, owned)
    return f32(len(e.areas)-1)
}
// get the named areas of a computed grid-template-areas
// they belong to the engine, dont free them. they live until destroy
areas :: proc(e: ^Engine, v: Value) -> []Area {
    i := int(v.number)
    return e.areas[i] if e != nil && v.kind == .Areas && i >= 0 && i < len(e.areas) else nil
}
// get the track list of a computed grid value
// it belong to the engine, dont free it. it live until destroy
tracks :: proc(e: ^Engine, v: Value) -> []Track {
    i := int(v.number)
    return e.tracks[i] if e != nil && v.kind == .Tracks && i >= 0 && i < len(e.tracks) else nil
}
// get the font-family names of a computed value
// they belong to the engine, dont free them. they live until destroy
family :: proc(e: ^Engine, v: Value) -> []string {
    i := int(v.number)
    return e.families[i] if v.kind == .Family && i >= 0 && i < len(e.families) else nil
}
@(private)
validate :: proc(desc: Stylesheet_Desc, options: Sheet_Options) -> Error {
    if desc.version != IR_VERSION { return .Invalid_Version }
    if options.origin != .Defaults && options.origin != .Author { return .Invalid_Declaration }
    defaults := options.origin == .Defaults
    for rule in desc.rules {
        for condition in rule.conditions {
            if int(condition.feature) < 0 || int(condition.feature) > 7 || !finite(condition.value) || condition.value < 0 { return .Invalid_Declaration }
        }
        if len(rule.selectors) == 0 { return .Invalid_Selector }
        for selector in rule.selectors { if !valid_selector(selector) { return .Invalid_Selector } }
        if !valid_declarations(rule.declarations, defaults) || !valid_custom(rule.custom, defaults) { return .Invalid_Declaration }
        if !valid_motion(rule.motion, defaults) { return .Invalid_Motion }
    }
    for k in desc.keyframes {
        if k.name == "" || !valid_frames(k.frames, false) { return .Invalid_Motion }
    }
    for face in desc.font_faces { if face.family == "" || face.source == "" { return .Invalid_Declaration } }
    return .None
}
@(private)
clone_sheet :: proc(e: ^Engine, input: Stylesheet_Desc) -> Stylesheet_Desc {
    output := Stylesheet_Desc{version = input.version, rules = make([]Rule, len(input.rules))}
    for rule, i in input.rules {
        output.rules[i].conditions = make([]Media_Test, len(rule.conditions))
        copy(output.rules[i].conditions, rule.conditions)
        output.rules[i].declarations = clone_declarations(e, rule.declarations)
        output.rules[i].custom = clone_custom(e, rule.custom)
        output.rules[i].motion = clone_motion(rule.motion)
        output.rules[i].selectors = clone_selectors(rule.selectors)
    }
    output.keyframes = make([]Keyframes_Desc, len(input.keyframes))
    for k, i in input.keyframes { output.keyframes[i] = {strings.clone(k.name), clone_frames(e, k.frames)} }
    output.font_faces = make([]Font_Face, len(input.font_faces))
    for face, i in input.font_faces { output.font_faces[i] = {strings.clone(face.family), strings.clone(face.source)} }
    if len(input.font_faces) > 0 { e.font_face_generation += 1 }
    return output
}
@(private)
free_sheet :: proc(desc: Stylesheet_Desc) {
    for rule in desc.rules {
        delete(rule.conditions)
        free_declarations(rule.declarations)
        free_custom(rule.custom)
        free_motion(rule.motion)
        free_selectors(rule.selectors)
    }
    for k in desc.keyframes { delete(k.name); free_frames(k.frames) }
    for face in desc.font_faces { delete(face.family); delete(face.source) }
    delete(desc.rules); delete(desc.keyframes); delete(desc.font_faces)
}
// list every @font-face of the registered sheets
// the strings die after any sheet change, watch font_face_generation to know when new ones come in
font_faces :: proc(e: ^Engine, allocator := context.temp_allocator) -> []Font_Face {
    faces := make([dynamic]Font_Face, allocator)
    for sheet in e.sheets { append(&faces, ..sheet.desc.font_faces) }
    return faces[:]
}
@(private)
free_rule_index :: proc(e: ^Engine) {
    context.allocator = e.allocator
    for _, list in e.idx_id { delete(list) }
    clear(&e.idx_id)
    for _, list in e.idx_class { delete(list) }
    clear(&e.idx_class)
    for _, list in e.idx_tag { delete(list) }
    clear(&e.idx_tag)
    clear(&e.idx_universal)
}
@(private)
index_bucket_add :: proc(m: ^map[string][dynamic]Indexed_Selector, key: string, entry: Indexed_Selector) {
    if list, ok := &m^[key]; ok {
        append(list, entry)
    } else {
        list := make([dynamic]Indexed_Selector, 0, 4)
        append(&list, entry)
        m^[key] = list
    }
}
@(private)
scan_ancestor_tests :: proc(tests: []Selector_Test, has_state, has_class, has_attr: ^bool) {
    for test in tests {
        #partial switch test.kind {
        case .State: has_state^ = true
        case .Class: has_class^ = true
        case .Attribute_Exists, .Attribute_Equals, .Attribute_Includes, .Attribute_Dash,
             .Attribute_Prefix, .Attribute_Suffix, .Attribute_Substring:
            has_attr^ = true
        case .Is, .Where, .Has:
            for nested in test.selectors {
                for step in nested.steps {
                    scan_ancestor_tests(step.tests, has_state, has_class, has_attr)
                }
            }
        }
    }
}
@(private)
scan_selector_flags :: proc(sel: Selector, has_empty, has_rel, has_has_or_sib, has_anc_state, has_anc_class, has_anc_attr: ^bool) {
    for step, si in sel.steps {
        if step.next == .Adjacent_Sibling || step.next == .General_Sibling {
            has_rel^ = true
            has_has_or_sib^ = true
        }
        if si > 0 {
            scan_ancestor_tests(step.tests, has_anc_state, has_anc_class, has_anc_attr)
        }
        for test in step.tests {
            #partial switch test.kind {
            case .Empty:
                has_empty^ = true
                has_rel^ = true
            case .Has:
                has_rel^ = true
                has_has_or_sib^ = true
                for nested in test.selectors {
                    scan_selector_flags(nested, has_empty, has_rel, has_has_or_sib, has_anc_state, has_anc_class, has_anc_attr)
                }
            case .First_Child, .Last_Child, .Only_Child,
                 .First_Of_Type, .Last_Of_Type, .Only_Of_Type,
                 .Nth_Child, .Nth_Last_Child, .Nth_Of_Type, .Nth_Last_Of_Type:
                has_rel^ = true
            case .Is, .Where:
                for nested in test.selectors {
                    scan_selector_flags(nested, has_empty, has_rel, has_has_or_sib, has_anc_state, has_anc_class, has_anc_attr)
                }
            }
        }
    }
}
@(private)
refresh_selector_flags :: proc(e: ^Engine) {
    context.allocator = e.allocator
    free_rule_index(e)
    has_empty, has_rel, has_has_or_sib := false, false, false
    has_anc_state, has_anc_class, has_anc_attr := false, false, false
    for sheet, si in e.sheets {
        for rule, ri in sheet.desc.rules {
            for sel, sel_i in rule.selectors {
                scan_selector_flags(sel, &has_empty, &has_rel, &has_has_or_sib, &has_anc_state, &has_anc_class, &has_anc_attr)
                entry := Indexed_Selector{sheet_idx = i32(si), rule_idx = i32(ri), sel_idx = i32(sel_i), spec = specificity(sel)}
                if len(sel.steps) == 0 {
                    append(&e.idx_universal, entry)
                    continue
                }
                id_key, class_key, tag_key: string
                for test in sel.steps[0].tests {
                    if test.negate { continue }
                    #partial switch test.kind {
                    case .Id:    if id_key == ""    { id_key = test.name }
                    case .Class: if class_key == "" { class_key = test.name }
                    case .Tag:   if tag_key == ""   { tag_key = test.name }
                    }
                }
                if id_key != "" {
                    index_bucket_add(&e.idx_id, id_key, entry)
                } else if class_key != "" {
                    index_bucket_add(&e.idx_class, class_key, entry)
                } else if tag_key != "" {
                    index_bucket_add(&e.idx_tag, tag_key, entry)
                } else {
                    append(&e.idx_universal, entry)
                }
            }
        }
    }
    e.has_empty_selector = has_empty
    e.has_relational_selector = has_rel
    e.has_has_or_sibling = has_has_or_sib
    e.has_ancestor_state_selector = has_anc_state
    e.has_ancestor_class_selector = has_anc_class
    e.has_ancestor_attr_selector = has_anc_attr
}
add_stylesheet :: proc(e: ^Engine, desc: Stylesheet_Desc, options := Sheet_Options{origin = .Author}) -> (Sheet_Id, Error) {
    if err := validate(desc, options); err != .None { return 0, err }
    if err := validate_callbacks(e, desc); err != .None { return 0, err }
    context.allocator = e.allocator
    id := Sheet_Id(e.next_sheet); e.next_sheet += 1
    append(&e.sheets, Sheet{id, clone_sheet(e, desc), options})
    refresh_selector_flags(e)
    e.dirty = true; e.sheets_dirty = true
    return id, .None
}
replace_stylesheet :: proc(e: ^Engine, id: Sheet_Id, desc: Stylesheet_Desc) -> Error {
    context.allocator = e.allocator
    for &sheet in e.sheets {
        if sheet.id != id { continue }
        if err := validate(desc, sheet.options); err != .None { return err }
        if err := validate_callbacks(e, desc); err != .None { return err }
        replacement := clone_sheet(e, desc)
        free_sheet(sheet.desc)
        sheet.desc = replacement
        refresh_selector_flags(e)
        e.dirty = true; e.sheets_dirty = true
        return .None
    }
    return .Unknown_Sheet
}
remove_stylesheet :: proc(e: ^Engine, id: Sheet_Id) -> Error {
    context.allocator = e.allocator
    for sheet, i in e.sheets {
        if sheet.id != id { continue }
        free_sheet(sheet.desc)
        ordered_remove(&e.sheets, i)
        refresh_selector_flags(e)
        e.dirty = true; e.sheets_dirty = true
        return .None
    }
    return .Unknown_Sheet
}
@(private)
node_index :: proc(e: ^Engine, id: Node_Id) -> int {
    i, ok := e.node_lookup[id]
    return i if ok else -1
}
attach_node :: proc(e: ^Engine, id: Node_Id) -> Error {
    if id == 0 { return .Unknown_Node }
    if node_index(e, id) >= 0 { return .None }
    context.allocator = e.allocator
    e.node_lookup[id] = len(e.nodes)
    append(&e.nodes, Record{id = id})
    e.dirty = true; e.tree_dirty = true
    if e.has_relational_selector { e.sheets_dirty = true }
    return .None
}
detach_node :: proc(e: ^Engine, id: Node_Id) -> Error {
    i := node_index(e, id)
    if i < 0 { return .Unknown_Node }
    context.allocator = e.allocator
    free_record(e.nodes[i])
    ordered_remove(&e.nodes, i)
    e.dirty = true; e.tree_dirty = true
    if e.has_relational_selector { e.sheets_dirty = true }
    delete_key(&e.node_lookup, id)
    for j in i..<len(e.nodes) { e.node_lookup[e.nodes[j].id] = j }
    return .None
}
set_inline :: proc(e: ^Engine, id: Node_Id, declarations: []Declaration) -> Error {
    i := node_index(e, id)
    if i < 0 { return .Unknown_Node }
    if !valid_declarations(declarations) { return .Invalid_Declaration }
    context.allocator = e.allocator
    replacement := clone_declarations(e, declarations)
    free_declarations(e.nodes[i].inline)
    e.nodes[i].inline = replacement; e.nodes[i].inline_dirty = true; e.dirty = true
    return .None
}
clear_inline :: proc(e: ^Engine, id: Node_Id) -> Error { return set_inline(e, id, nil) }
// tell the engine this node changed, next update restyle it
@(private = "file")
invalidate_node :: proc(e: ^Engine, id: Node_Id, propagate_descendants: bool) {
    if e.has_has_or_sibling {
        e.dirty = true; e.sheets_dirty = true; e.tree_dirty = true
        return
    }
    if i := node_index(e, id); i >= 0 {
        e.nodes[i].sheet_cached = false
        if propagate_descendants { e.nodes[i].reparented = true }
        e.dirty = true
        return
    }
    e.dirty = true; e.sheets_dirty = true; e.tree_dirty = true
}
changed :: proc(e: ^Engine, id: Node_Id) { invalidate_node(e, id, true) }
classes_changed :: proc(e: ^Engine, id: Node_Id) { invalidate_node(e, id, e.has_ancestor_class_selector) }
attribute_changed :: proc(e: ^Engine, id: Node_Id) { invalidate_node(e, id, e.has_ancestor_attr_selector) }
states_changed :: proc(e: ^Engine, id: Node_Id) { invalidate_node(e, id, e.has_ancestor_state_selector) }
children_changed :: proc(e: ^Engine, id: Node_Id) {
    if e.has_relational_selector {
        e.dirty = true; e.sheets_dirty = true; e.tree_dirty = true
        return
    }
    if i := node_index(e, id); i >= 0 {
        e.nodes[i].sheet_cached = false
        e.nodes[i].reparented = true
    }
    e.dirty = true
    e.tree_dirty = true
}
text_changed :: proc(e: ^Engine, id: Node_Id) {
    if !e.has_empty_selector { return }
    changed(e, id)
}

@(private)
Rank :: struct { tier: int, spec: Specificity, order: i64, sheet: Sheet_Id, rule, declaration: int }

@(private)
wins :: proc(a, b: Rank) -> bool {
    if a.tier != b.tier { return a.tier > b.tier }
    if n := compare_specificity(a.spec, b.spec); n != 0 { return n > 0 }
    if a.order != b.order { return a.order > b.order }
    if a.sheet != b.sheet { return a.sheet > b.sheet }
    if a.rule != b.rule { return a.rule > b.rule }
    return a.declaration >= b.declaration
}

@(private)
used_wrap :: proc(target: ^Record) {
    if target.pending[.Flex_Wrap].keyword != .Auto { return }
    target.pending[.Flex_Wrap] = keyword(.No_Wrap if .Display in target.active_props else .Wrap)
}

// compute target.pending from the winning declarations
// for a pseudo-element, target is a temporary record and parent is the element it belong to
@(private = "file")
_prop_order: [len(Property)]Property

@(init, private = "file")
_init_prop_order :: proc "contextless" () {
    _prop_order[0], _prop_order[1], _prop_order[2] = .Font_Family, .Font_Weight, .Font_Size
    count := 3
    for p in Property {
        if p == .Font_Family || p == .Font_Weight || p == .Font_Size { continue }
        _prop_order[count] = p
        count += 1
    }
}

@(private, optimization_mode="favor_size")
compute_values :: proc(e: ^Engine, target, parent: ^Record, winning: ^[Property]^Declaration) {
    target.inherited_properties = {}
    target.relative = {}
    target.current_color = {}
    target.active_props = {}
    c := Context{e = e, node = target, parent = parent, scope = target}
    for p in _prop_order {
        v := keyword(.Unset)
        if d := winning[p]; d != nil {
            target.active_props += {p}
            if resolved, ok := resolve(c, p, d^); ok && (!substituted(d^) && len(d.vars) == 0 || valid_value(p, resolved)) {
                v = resolved
                if v.kind == .Length && (substituted(d^) || d.value.unit != .Px) { target.relative += {p} }
            }
        }
        if v.kind == .Keyword && (v.keyword == .Initial || v.keyword == .Inherit || v.keyword == .Unset) {
            inherit := v.keyword == .Inherit || (v.keyword == .Unset && inherited(p))
            v = parent.pending[p] if inherit && parent != nil else initial(p)
            if inherit && parent != nil { target.inherited_properties += {p} }
            else if p == .Font_Size { v = length(e.environment.root_font_size) }
        }
        if p == .Opacity { v.number = clamp(v.number, 0, 1) }
        target.pending[p] = v
    }
    if target.pending[.Color].kind == .Keyword {
        target.pending[.Color] = parent.pending[.Color] if parent != nil else initial(.Color)
        if parent != nil { target.inherited_properties += {.Color} }
    }
    for p in Property {
        if p == .Color || !is_color(p) || target.pending[p].kind != .Keyword { continue }
        target.current_color += {p}
        target.pending[p] = target.pending[.Color]
    }
    used_borders(&target.pending)
    used_wrap(target)
    // css spec say visible become auto when the other axis isnt visible
    if target.pending[.Overflow_X].keyword == .Visible && target.pending[.Overflow_Y].keyword != .Visible { target.pending[.Overflow_X] = keyword(.Auto) }
    if target.pending[.Overflow_Y].keyword == .Visible && target.pending[.Overflow_X].keyword != .Visible { target.pending[.Overflow_Y] = keyword(.Auto) }
}

// Fast partial compute_values when only a known subset of properties (winning + previously active) could have changed.
@(private = "file", optimization_mode="favor_size")
compute_values_subset :: proc(e: ^Engine, target, parent: ^Record, winning: ^[Property]^Declaration, subset: Property_Set) -> Property_Set {
    c := Context{e = e, node = target, parent = parent, scope = target}
    changed: Property_Set
    font_changed := false
    color_changed := false
    border_touched := false
    overflow_touched := false

    eval_prop :: proc(e: ^Engine, c: Context, target, parent: ^Record, winning: ^[Property]^Declaration, p: Property) -> bool {
        prev := target.pending[p]
        v := keyword(.Unset)
        target.relative -= {p}
        target.inherited_properties -= {p}
        target.current_color -= {p}
        if d := winning[p]; d != nil {
            target.active_props += {p}
            if resolved, ok := resolve(c, p, d^); ok && (!substituted(d^) && len(d.vars) == 0 || valid_value(p, resolved)) {
                v = resolved
                if v.kind == .Length && (substituted(d^) || d.value.unit != .Px) { target.relative += {p} }
            }
        } else {
            target.active_props -= {p}
        }
        if v.kind == .Keyword && (v.keyword == .Initial || v.keyword == .Inherit || v.keyword == .Unset) {
            inherit := v.keyword == .Inherit || (v.keyword == .Unset && inherited(p))
            v = parent.pending[p] if inherit && parent != nil else initial(p)
            if inherit && parent != nil { target.inherited_properties += {p} }
            else if p == .Font_Size { v = length(e.environment.root_font_size) }
        }
        if p == .Opacity { v.number = clamp(v.number, 0, 1) }
        if p == .Color && v.kind == .Keyword {
            v = parent.pending[.Color] if parent != nil else initial(.Color)
            if parent != nil { target.inherited_properties += {.Color} }
        } else if p != .Color && is_color(p) && v.kind == .Keyword {
            target.current_color += {p}
            v = target.pending[.Color]
        }
        target.pending[p] = v
        return prev != v
    }

    for p in ([3]Property{.Font_Family, .Font_Weight, .Font_Size}) {
        if p in subset {
            if eval_prop(e, c, target, parent, winning, p) {
                changed += {p}
                font_changed = true
            }
        }
    }
    if .Color in subset {
        if eval_prop(e, c, target, parent, winning, .Color) {
            changed += {.Color}
            color_changed = true
        }
    }
    work := subset - {.Font_Family, .Font_Weight, .Font_Size, .Color}
    if font_changed { work += target.relative }
    if (work & {.Border_Top_Style, .Border_Right_Style, .Border_Bottom_Style, .Border_Left_Style}) != {} {
        work += {.Border_Top_Width, .Border_Right_Width, .Border_Bottom_Width, .Border_Left_Width}
    }
    if .Overflow_X in work || .Overflow_Y in work {
        work += {.Overflow_X, .Overflow_Y}
    }
    if .Display in work { work += {.Flex_Wrap} }
    wrap_prev := target.pending[.Flex_Wrap]
    for p in work {
        if eval_prop(e, c, target, parent, winning, p) {
            changed += {p}
        }
        if (p >= .Border_Top_Width && p <= .Border_Left_Width) || (p >= .Border_Top_Style && p <= .Border_Left_Style) {
            border_touched = true
        }
        if p == .Overflow_X || p == .Overflow_Y {
            overflow_touched = true
        }
    }
    if color_changed {
        for p in target.current_color {
            if target.pending[p] != target.pending[.Color] {
                target.pending[p] = target.pending[.Color]
                changed += {p}
            }
        }
    }
    if border_touched {
        b_prev := [4]Value{target.pending[.Border_Top_Width], target.pending[.Border_Right_Width], target.pending[.Border_Bottom_Width], target.pending[.Border_Left_Width]}
        used_borders(&target.pending)
        b_props := [4]Property{.Border_Top_Width, .Border_Right_Width, .Border_Bottom_Width, .Border_Left_Width}
        for bp, bi in b_props {
            if target.pending[bp] != b_prev[bi] { changed += {bp} }
        }
    }
    if .Flex_Wrap in work {
        used_wrap(target)
        if target.pending[.Flex_Wrap] == wrap_prev { changed -= {.Flex_Wrap} } else { changed += {.Flex_Wrap} }
    }
    if overflow_touched {
        ox_prev, oy_prev := target.pending[.Overflow_X], target.pending[.Overflow_Y]
        if target.pending[.Overflow_X].keyword == .Visible && target.pending[.Overflow_Y].keyword != .Visible { target.pending[.Overflow_X] = keyword(.Auto) }
        if target.pending[.Overflow_Y].keyword == .Visible && target.pending[.Overflow_X].keyword != .Visible { target.pending[.Overflow_Y] = keyword(.Auto) }
        if target.pending[.Overflow_X] != ox_prev { changed += {.Overflow_X} }
        if target.pending[.Overflow_Y] != oy_prev { changed += {.Overflow_Y} }
    }
    return changed
}
@(private = "file", optimization_mode="favor_size")
apply_indexed_bucket :: proc(
    e: ^Engine,
    node: ^Record,
    bucket: []Indexed_Selector,
    ranks: ^[Pseudo_Element][Property]Rank,
    winning: ^[Pseudo_Element][Property]^Declaration,
    ready: ^[Pseudo_Element]bool,
    styled: ^[Pseudo_Element]bool,
    motion_ranks: ^[Motion_Property]Rank,
    custom_ranks: []Rank,
    custom_winning: []^Declaration,
) {
    for entry in bucket {
        sheet := &e.sheets[entry.sheet_idx]
        ri := int(entry.rule_idx)
        rule := &sheet.desc.rules[ri]
        if len(rule.conditions) > 0 && !media_matches(e.environment, rule.conditions) { continue }
        selector := rule.selectors[entry.sel_idx]
        if !matches(e, node.id, selector.steps) { continue }
        pseudo := selector.pseudo
        spec := entry.spec
        if !ready[pseudo] {
            for p in Property { ranks[pseudo][p].tier = -1 }
            winning[pseudo] = {}
            ready[pseudo] = true
        }
        for d, di in rule.declarations {
            tier := 0 if sheet.options.origin == .Defaults else (3 if d.important else 1)
            rank := Rank{tier, spec, sheet.options.order, sheet.id, ri, di}
            if wins(rank, ranks[pseudo][d.property]) {
                ranks[pseudo][d.property] = rank; winning[pseudo][d.property] = &rule.declarations[di]
                styled[pseudo] = true
                if pseudo == .None { node.winners[d.property] = {sheet.id, i32(ri), i32(di), spec, true, d.important, false} }
            }
        }
        if pseudo != .None { continue }
        for d, di in rule.custom {
            tier := 0 if sheet.options.origin == .Defaults else (3 if d.declaration.important else 1)
            rank := Rank{tier, spec, sheet.options.order, sheet.id, ri, di}
            index := e.custom_names[d.name]
            if wins(rank, custom_ranks[index]) { custom_ranks[index] = rank; custom_winning[index] = &rule.custom[di].declaration }
        }
        for d, di in rule.motion {
            tier := 0 if sheet.options.origin == .Defaults else (3 if d.important else 1)
            rank := Rank{tier, spec, sheet.options.order, sheet.id, ri, di}
            if wins(rank, motion_ranks[d.property]) {
                motion_ranks[d.property] = rank
                node.motion_winners[d.property] = {sheet.id, i32(ri), i32(di), spec, true, d.important, false}
            }
        }
    }
}
@(private, optimization_mode="favor_size")
compute :: proc(e: ^Engine, i: int) -> Error {
    node := &e.nodes[i]
    if node.visit == 2 { return .None }
    if node.visit == 1 { return .Invalid_Tree }
    node.visit = 1
    parent_id := e.tree.parent(e.tree.data, node.id)
    parent: ^Record
    if parent_id != 0 {
        pi := node_index(e, parent_id)
        if pi < 0 { return .Invalid_Tree }
        if err := compute(e, pi); err != .None { return err }
        parent = &e.nodes[pi]
    }
    if parent_id != node.last_parent {
        node.last_parent = parent_id
        node.sheet_cached = false
        node.reparented = true
    }
    if parent != nil && parent.reparented {
        node.sheet_cached = false
        node.reparented = true
    }
    if !e.sheets_dirty && node.sheet_cached {
        parent_inherited := parent != nil && (parent.changed & node.inherited_properties) != {}
        parent_custom := parent != nil && parent.custom_changed
        if !node.inline_dirty && node.initialized && !parent_inherited {
            if !parent_custom {
                node.changed = {}
                node.pseudo_changed = false
                node.custom_changed = false
                node.visit = 2
                return .None
            }
            if !node.uses_vars && len(node.inline) == 0 && len(node.inline_custom) == 0 {
                names := len(e.custom_names)
                if len(node.custom) != names {
                    delete(node.custom)
                    node.custom = make([]Custom_Ref, names)
                }
                for &ref, index in node.custom { ref = parent.custom[index] if index < len(parent.custom) else Custom_Ref{} }
                node.changed = {}
                node.pseudo_changed = false
                node.custom_changed = true
                node.visit = 2
                return .None
            }
        }
        names := len(e.custom_names)
        if len(node.custom) != names {
            delete(node.custom)
            node.custom = make([]Custom_Ref, names)
        }
        for &ref, index in node.custom { ref = parent.custom[index] if parent != nil && index < len(parent.custom) else Custom_Ref{} }

        styled := node.sheet_styled
        node.motion_winners = node.sheet_motion_winners
        motion_tiers := node.sheet_motion_tiers

        for d, di in node.inline_motion {
            tier := u8(4 if d.important else 2)
            if motion_tiers[d.property] == 0xff || tier >= motion_tiers[d.property] {
                motion_tiers[d.property] = tier
                node.motion_winners[d.property] = {found = true, declaration = i32(di), important = d.important, inline_style = true}
            }
        }
        if names > 0 {
            custom_winning := make([]^Declaration, names, context.temp_allocator)
            custom_tiers := make([]u8, names, context.temp_allocator)
            for idx in 0 ..< names {
                if idx < len(node.sheet_custom_winning) {
                    custom_winning[idx] = node.sheet_custom_winning[idx]
                    custom_tiers[idx] = node.sheet_custom_tiers[idx]
                } else {
                    custom_tiers[idx] = 0xff
                }
            }
            for d, di in node.inline_custom {
                tier := u8(4 if d.declaration.important else 2)
                index := e.custom_names[d.name]
                if custom_tiers[index] == 0xff || tier >= custom_tiers[index] {
                    custom_tiers[index] = tier
                    custom_winning[index] = &node.inline_custom[di].declaration
                }
            }
            for d, index in custom_winning {
                if d == nil { continue }
                wide := d.variable == "" && d.value.kind == .Keyword
                if wide && d.value.keyword == .Initial { node.custom[index] = {} }
                else if !(wide && (d.value.keyword == .Inherit || d.value.keyword == .Unset)) { node.custom[index] = {d, i32(i)} }
            }
        }
        inline_props: Property_Set
        winning_buf: [Property]^Declaration
        winning_ptr: ^[Property]^Declaration
        if len(node.inline) > 0 {
            if node.sheet_winners == nil {
                node.sheet_winners = new_clone(node.winners)
            } else {
                node.winners = node.sheet_winners^
            }
            winning_buf = node.sheet_winning
            tiers := node.sheet_tiers
            for d, di in node.inline {
                tier := u8(4 if d.important else 2)
                if tiers[d.property] == 0xff || tier >= tiers[d.property] {
                    tiers[d.property] = tier
                    winning_buf[d.property] = &node.inline[di]
                    node.winners[d.property] = {found = true, declaration = i32(di), important = d.important, inline_style = true}
                    inline_props += {d.property}
                }
            }
            winning_ptr = &winning_buf
        } else {
            if node.sheet_winners != nil {
                node.winners = node.sheet_winners^
                free(node.sheet_winners)
                node.sheet_winners = nil
            }
            winning_ptr = &node.sheet_winning
        }
        node.custom_changed = len(node.inline_custom) > 0 || (parent != nil && parent.custom_changed)
        node.inline_dirty = false

        if node.initialized && (parent == nil || parent.changed == {}) {
            subset := node.active_props | node.sheet_props | inline_props
            node.changed = compute_values_subset(e, node, parent, winning_ptr, subset)
        } else {
            previous := node.pending
            compute_values(e, node, parent, winning_ptr)
            node.changed = {}
            for p in Property { if previous[p] != node.pending[p] { node.changed += {p} } }
        }

        node.pseudo_changed = false
        for pseudo in Pseudo_Element {
            if pseudo == .None { continue }
            if !styled[pseudo] || node.sheet_winning_pseudo[pseudo] == nil {
                if node.pseudo[pseudo] != nil { free(node.pseudo[pseudo]); node.pseudo[pseudo] = nil; node.pseudo_changed = true }
                continue
            }
            scratch := Record{id = node.id, custom = node.custom}
            compute_values(e, &scratch, node, node.sheet_winning_pseudo[pseudo])
            if node.pseudo[pseudo] == nil {
                node.pseudo[pseudo] = new(Computed_Style)
                node.pseudo_changed = true
            } else if node.pseudo[pseudo]^ != scratch.pending { node.pseudo_changed = true }
            node.pseudo[pseudo]^ = scratch.pending
        }
        node.visit = 2
        return .None
    }

    ranks: [Pseudo_Element][Property]Rank = ---
    winning: [Pseudo_Element][Property]^Declaration = ---
    ready: [Pseudo_Element]bool
    styled: [Pseudo_Element]bool
    motion_ranks: [Motion_Property]Rank
    node.winners = {}
    node.motion_winners = {}
    for p in Property { ranks[.None][p].tier = -1 }
    winning[.None] = {}
    ready[.None] = true
    for p in Motion_Property { motion_ranks[p].tier = -1 }

    names := len(e.custom_names)
    if len(node.custom) != names {
        delete(node.custom)
        node.custom = make([]Custom_Ref, names)
    }
    if len(node.sheet_custom_winning) != names {
        delete(node.sheet_custom_winning)
        delete(node.sheet_custom_tiers)
        node.sheet_custom_winning = make([]^Declaration, names)
        node.sheet_custom_tiers = make([]u8, names)
    }
    custom_ranks := make([]Rank, names, context.temp_allocator)
    custom_winning := make([]^Declaration, names, context.temp_allocator)
    for &rank in custom_ranks { rank.tier = -1 }
    for &ref, index in node.custom { ref = parent.custom[index] if parent != nil && index < len(parent.custom) else Custom_Ref{} }

    if len(e.idx_universal) > 0 {
        apply_indexed_bucket(e, node, e.idx_universal[:], &ranks, &winning, &ready, &styled, &motion_ranks, custom_ranks, custom_winning)
    }
    if len(e.idx_tag) > 0 && e.tree.tag != nil {
        if bucket, ok := e.idx_tag[e.tree.tag(e.tree.data, node.id)]; ok {
            apply_indexed_bucket(e, node, bucket[:], &ranks, &winning, &ready, &styled, &motion_ranks, custom_ranks, custom_winning)
        }
    }
    if len(e.idx_id) > 0 && e.tree.id != nil {
        if bucket, ok := e.idx_id[e.tree.id(e.tree.data, node.id)]; ok {
            apply_indexed_bucket(e, node, bucket[:], &ranks, &winning, &ready, &styled, &motion_ranks, custom_ranks, custom_winning)
        }
    }
    if len(e.idx_class) > 0 && e.tree.classes != nil {
        for cls in e.tree.classes(e.tree.data, node.id) {
            if bucket, ok := e.idx_class[cls]; ok {
                apply_indexed_bucket(e, node, bucket[:], &ranks, &winning, &ready, &styled, &motion_ranks, custom_ranks, custom_winning)
            }
        }
    }
    // Cache stylesheet-only winners so subsequent inline/custom updates skip selector matching.
    node.sheet_winning = winning[.None]
    for pseudo in Pseudo_Element {
        if pseudo == .None { continue }
        if styled[pseudo] {
            if node.sheet_winning_pseudo[pseudo] == nil {
                node.sheet_winning_pseudo[pseudo] = new([Property]^Declaration)
            }
            node.sheet_winning_pseudo[pseudo]^ = winning[pseudo]
        } else if node.sheet_winning_pseudo[pseudo] != nil {
            free(node.sheet_winning_pseudo[pseudo])
            node.sheet_winning_pseudo[pseudo] = nil
        }
    }
    node.sheet_styled = styled
    if len(node.inline) > 0 {
        if node.sheet_winners == nil { node.sheet_winners = new([Property]Winner_Ref) }
        node.sheet_winners^ = node.winners
    } else if node.sheet_winners != nil {
        free(node.sheet_winners)
        node.sheet_winners = nil
    }
    node.sheet_motion_winners = node.motion_winners
    node.sheet_props = {}
    node.uses_vars = false
    for p in Property {
        if ranks[.None][p].tier >= 0 {
            node.sheet_tiers[p] = u8(ranks[.None][p].tier)
            node.sheet_props += {p}
            if d := winning[.None][p]; d != nil {
                if d.variable != "" || len(d.vars) > 0 || len(d.tokens) > 0 || d.shorthand != .None || d.mix.space != .None || d.value.unit == .Math {
                    node.uses_vars = true
                }
            }
        } else {
            node.sheet_tiers[p] = 0xff
        }
    }
    for pseudo in Pseudo_Element {
        if pseudo == .None || !styled[pseudo] { continue }
        for d in winning[pseudo] {
            if d != nil && (d.variable != "" || len(d.vars) > 0 || len(d.tokens) > 0 || d.shorthand != .None || d.mix.space != .None || d.value.unit == .Math) {
                node.uses_vars = true
                break
            }
        }
    }
    for p in Motion_Property { node.sheet_motion_tiers[p] = u8(motion_ranks[p].tier) if motion_ranks[p].tier >= 0 else 0xff }
    for idx in 0 ..< names {
        node.sheet_custom_winning[idx] = custom_winning[idx]
        node.sheet_custom_tiers[idx] = u8(custom_ranks[idx].tier) if custom_ranks[idx].tier >= 0 else 0xff
    }
    node.sheet_cached = true
    node.inline_dirty = false
    node.custom_changed = true
    for d, di in node.inline_motion {
        rank := Rank{tier = 4 if d.important else 2, declaration = di}
        if wins(rank, motion_ranks[d.property]) {
            motion_ranks[d.property] = rank
            node.motion_winners[d.property] = {found = true, declaration = i32(di), important = d.important, inline_style = true}
        }
    }
    for d, di in node.inline_custom {
        rank := Rank{tier = 4 if d.declaration.important else 2, declaration = di}
        index := e.custom_names[d.name]
        if wins(rank, custom_ranks[index]) { custom_ranks[index] = rank; custom_winning[index] = &node.inline_custom[di].declaration }
    }
    for d, di in node.inline {
        rank := Rank{tier = 4 if d.important else 2, declaration = di}
        if wins(rank, ranks[.None][d.property]) {
            ranks[.None][d.property] = rank; winning[.None][d.property] = &node.inline[di]
            node.winners[d.property] = {found = true, declaration = i32(di), important = d.important, inline_style = true}
        }
    }
    for d, index in custom_winning {
        if d == nil { continue }
        wide := d.variable == "" && d.value.kind == .Keyword
        if wide && d.value.keyword == .Initial { node.custom[index] = {} }
        else if !(wide && (d.value.keyword == .Inherit || d.value.keyword == .Unset)) { node.custom[index] = {d, i32(i)} }
    }

    previous := node.pending
    compute_values(e, node, parent, &winning[.None])
    node.changed = {}
    for p in Property { if previous[p] != node.pending[p] { node.changed += {p} } }

    node.pseudo_changed = false
    for pseudo in Pseudo_Element {
        if pseudo == .None { continue }
        if !styled[pseudo] {
            if node.pseudo[pseudo] != nil { free(node.pseudo[pseudo]); node.pseudo[pseudo] = nil; node.pseudo_changed = true }
            continue
        }
        scratch := Record{id = node.id, custom = node.custom}
        compute_values(e, &scratch, node, &winning[pseudo])
        if node.pseudo[pseudo] == nil {
            node.pseudo[pseudo] = new(Computed_Style)
            node.pseudo_changed = true
        } else if node.pseudo[pseudo]^ != scratch.pending { node.pseudo_changed = true }
        node.pseudo[pseudo]^ = scratch.pending
    }
    node.visit = 2
    return .None
}
@(private)
winning_declaration :: proc(e: ^Engine, node: ^Record, w: Winner_Ref) -> (Declaration, bool) {
    if !w.found { return {}, false }
    if w.inline_style { return node.inline[w.declaration], true }
    for sheet in e.sheets {
        if sheet.id == w.sheet { return sheet.desc.rules[w.rule].declarations[w.declaration], true }
    }
    return {}, false
}
// restyle what changed and advance motion to now, return the nodes whose style changed
// the slice belong to the engine and die on the next update or destroy, so dont hold on to it
@(optimization_mode="favor_size")
update :: proc(e: ^Engine, now: f64 = 0, populate_style := true) -> ([]Change, Error) {
    context.allocator = e.allocator
    clear(&e.changes)
    clear_events(e)
    if math.is_nan(now) || math.is_inf(now) || now < e.last_time { return nil, .Invalid_Time }
    if !e.dirty && !is_animating(e) { e.last_time = now; return e.changes[:], .None }
    if e.tree.parent == nil { return nil, .Invalid_Tree }
    if e.tree_dirty || len(e.order) != len(e.nodes) {
        clear(&e.order)
        if err := tree_order(e, &e.order); err != .None { return nil, err }
        if err := tree_order(e, &e.order, true); err != .None { return nil, err }
        e.tree_dirty = false
    }
    if e.dirty {
        for &node in e.nodes { node.visit = 0 }
        for i in e.order { if err := compute(e, i); err != .None { return nil, err } }
        if e.sheets_dirty {
            for &node in e.nodes {
                before := len(node.animations)
                sync_animations(e, &node, now)
                if len(node.animations) != before { node.present_dirty = true }
            }
        } else {
            for &node in e.nodes {
                if node.changed != {} || node.present_dirty || node.custom_changed || !node.initialized {
                    before := len(node.animations)
                    sync_animations(e, &node, now)
                    if len(node.animations) != before { node.present_dirty = true }
                }
            }
        }
    }
    for &node in e.nodes { node.visit = 0 }
    e.font_size_animated = false
    resolve_playback_times(e, now)
    for i in e.order { present_frame(e, i, now) }
    for &node in e.nodes {
        if node.restyled != {} || node.pseudo_changed {
            change := Change{node = node.id, properties = node.restyled, affects_paint = true, pseudo = node.pseudo_changed}
            if populate_style { change.style = node.presented }
            for p in node.restyled { if affects_layout(p) { change.affects_layout = true; break } }
            append(&e.changes, change)
        }
        node.initialized = true
        node.changed = {}
        node.reparented = false
        node.pseudo_changed = false
        if len(node.animations) > 0 {
            animation_events(e, &node, now)
            prune_animations(&node, now)
        }
    }
    e.collect_tick += 1
    if e.dirty || (e.collect_tick & 63) == 0 {
        collect(e)
    }
    e.dirty = false
    e.sheets_dirty = false
    e.last_time = now
    return e.changes[:], .None
}
computed_style :: proc(e: ^Engine, id: Node_Id) -> (Computed_Style, bool) {
    i := node_index(e, id)
    if i < 0 || !e.nodes[i].initialized { return {}, false }
    return e.nodes[i].pending, true
}
// get the style of a pseudo-element, nil when no rule target it
// it has no motion and die on the next update
pseudo_style :: proc(e: ^Engine, id: Node_Id, pseudo: Pseudo_Element) -> ^Computed_Style {
    i := node_index(e, id)
    if i < 0 || !e.nodes[i].initialized || pseudo == .None { return nil }
    return e.nodes[i].pseudo[pseudo]
}
// find which declaration won this property and where it was written
// source strings are borrowed, they die on any sheet or inline change or destroy
explain :: proc(e: ^Engine, id: Node_Id, property: Property) -> (Winner, bool) {
    i := node_index(e, id)
    if e.dirty || i < 0 || !e.nodes[i].initialized { return {}, false }
    w := e.nodes[i].winners[property]
    winner := Winner{found = w.found, sheet = w.sheet, rule_index = int(w.rule), declaration_index = int(w.declaration), specificity = w.specificity, important = w.important, inline_style = w.inline_style}
    if d, ok := winning_declaration(e, &e.nodes[i], w); ok { winner.source = d.source }
    return winner, true
}
