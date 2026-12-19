package style

import "core:math"
import "core:strings"

MAX_TOKENS :: 64
MAX_DEPTH  :: 16

// one value of a shorthand after its var() are swapped for what they hold, made by substitute
@(private)
Flat :: struct {
    declaration: ^Declaration,
    scope:       ^Record,
    slash:       bool,
    comma:       bool,
    // true means the var is missing so its fallback value is used
    fallback:    bool,
}

@(private)
Flats :: struct {
    items: [MAX_TOKENS]Flat,
    count: int,
}

// what pick_part choose for a part, one of the tokens or the default css use when you leave the part out
@(private)
Pick :: struct {
    flat:  int,
    value: Value,
}

@(private)
omitted :: proc(v: Value) -> (Pick, bool) {
    return {flat = -1, value = v}, true
}

@(private)
token :: proc(i: int) -> (Pick, bool) {
    return {flat = i}, true
}

@(private)
shorthand_slots :: proc(kind: Shorthand_Kind) -> int {
    for s in SHORTHANDS {
        if s.kind == kind {
            return len(s.parts)
        }
    }
    return 0
}

@(private)
push_flat :: proc(out: ^Flats, f: Flat) -> bool {
    if out.count == MAX_TOKENS {
        return false
    }
    out.items[out.count] = f
    out.count += 1
    return true
}

@(private)
substitute_tokens :: proc(c: Context, tokens: []Token, out: ^Flats, depth: int) -> bool {
    if depth > MAX_DEPTH {
        return false
    }
    for &t in tokens {
        if t.slash || t.comma {
            push_flat(out, {slash = t.slash, comma = t.comma}) or_return
        } else {
            substitute(c, &t.declaration, t.fallback, t.empty_fallback, out, depth) or_return
        }
    }
    return true
}

// replace each var() with the tokens it hold, so one var can fill several parts
@(private)
substitute :: proc(c: Context, d: ^Declaration, fallback: []Token, empty_fallback: bool, out: ^Flats, depth: int) -> bool {
    if depth > MAX_DEPTH {
        return false
    }
    if d.variable == "" {
        // a color-mix() is one value even though its two colors are tokens
        if len(d.tokens) > 0 && d.mix.space == .None {
            return substitute_tokens(c, d.tokens, out, depth + 1)
        }
        return push_flat(out, {declaration = d, scope = c.scope})
    }
    if ref, found := custom_lookup(c, d.variable); found {
        inner := c
        // a var resolve where it was declared, so its own var() look up from there
        inner.scope = &c.e.nodes[ref.scope]
        mark := out.count
        if substitute(inner, ref.declaration, nil, false, out, depth + 1) {
            return true
        }
        out.count = mark
    }
    if len(fallback) > 0 {
        return substitute_tokens(c, fallback, out, depth + 1)
    }
    if empty_fallback {
        return true
    }
    if d.has_fallback {
        return push_flat(out, {declaration = d, scope = c.scope, fallback = true})
    }
    return false
}

@(private)
resolve_flat :: proc(c: Context, p: Property, f: Flat, depth: int) -> (Value, bool) {
    inner := c
    inner.scope = f.scope
    d := f.declaration^
    if f.fallback {
        d.variable = ""
    }
    return resolve(inner, p, d, depth + 1)
}

@(private)
resolve_shorthand :: proc(c: Context, p: Property, d: Declaration, depth: int) -> (v: Value, ok: bool) {
    flats: Flats
    substitute_tokens(c, d.tokens, &flats, depth + 1) or_return
    pick: Pick
    #partial switch d.shorthand {
    case .Shadow_List:
        return resolve_shadow_list(c, p, flats.items[:flats.count], depth)
    case .Origin:
        pick = pick_origin(c.e, int(d.slot), flats.items[:flats.count]) or_return
    case .Grid_Lines, .Grid_Area:
        pick = pick_grid(c.e, d.shorthand, int(d.slot), flats.items[:flats.count]) or_return
    case:
        pick = pick_part(d.shorthand, int(d.slot), flats.items[:flats.count]) or_return
    }
    if pick.flat < 0 {
        return pick.value, true
    }
    return resolve_flat(c, p, flats.items[pick.flat], depth)
}

// read a custom property where one value is wanted, fail when it hold more than one
@(private)
resolve_single_token :: proc(c: Context, p: Property, d: Declaration, depth: int) -> (v: Value, ok: bool) {
    flats: Flats
    substitute_tokens(c, d.tokens, &flats, depth + 1) or_return
    if flats.count != 1 || flats.items[0].slash || flats.items[0].comma {
        return {}, false
    }
    return resolve_flat(c, p, flats.items[0], depth)
}

// box-shadow once its var() hold values: shadows split by commas, each two to four lengths and a color
@(private)
resolve_shadow_list :: proc(c: Context, p: Property, flats: []Flat, depth: int) -> (v: Value, ok: bool) {
    if len(flats) == 1 && !flats[0].comma && !flats[0].slash {
        only := resolve_flat(c, p, flats[0], depth) or_return
        if is_keyword(only, .None) {
            return {kind = .Shadows}, true
        }
    }
    list: [MAX_TOKENS]Shadow
    count := 0
    start := 0
    for i in 0 ..= len(flats) {
        if i < len(flats) && !flats[i].comma {
            continue
        }
        shadow := read_shadow(c, p, flats[start:i], depth) or_return
        // a see-through shadow paint nothing, and tailwind stack several that wait for a class to fill them
        if shadow.color.a > 0 {
            list[count] = shadow
            count += 1
        }
        start = i + 1
    }
    return {kind = .Shadows, number = intern_shadows(c.e, list[:count])}, true
}

@(private)
read_shadow :: proc(c: Context, p: Property, flats: []Flat, depth: int) -> (shadow: Shadow, ok: bool) {
    lengths: [4]f32
    count := 0
    has_color := false
    shadow.color = {0, 0, 0, 1}
    for f in flats {
        if f.slash {
            return {}, false
        }
        v := resolve_flat(c, p, f, depth) or_return
        switch {
        case (v.kind == .Length && v.unit == .Px) || is_zero(v):
            if count == 4 {
                return {}, false
            }
            lengths[count] = v.number
            count += 1
        case v.kind == .Color && !has_color:
            shadow.color = v.color
            has_color = true
        case is_keyword(v, .Current_Color) && !has_color:
            shadow.color = current_color(c, p) or_return
            has_color = true
        case:
            return {}, false
        }
    }
    if count < 2 || lengths[2] < 0 {
        return {}, false
    }
    shadow.x, shadow.y, shadow.blur, shadow.spread = lengths[0], lengths[1], lengths[2], lengths[3]
    return shadow, true
}

@(private)
box_index :: proc(count, slot: int) -> int {
    switch count {
    case 1: return 0
    case 2: return slot % 2
    case 3: return 1 if slot == 3 else slot
    }
    return slot
}

@(private)
is_keyword :: proc(v: Value, keywords: ..Keyword) -> bool {
    if v.kind != .Keyword {
        return false
    }
    for k in keywords {
        if v.keyword == k {
            return true
        }
    }
    return false
}

// a unitless 0 is a length wherever a shorthand take one
@(private)
is_zero :: proc(v: Value) -> bool {
    return v.kind == .Number && v.number == 0
}

@(private)
is_border_width :: proc(v: Value) -> bool {
    return v.kind == .Length || is_zero(v) || is_keyword(v, .Thin)
}

@(private)
is_border_style :: proc(v: Value) -> bool {
    return is_keyword(v, .None, .Hidden, .Solid)
}

@(private)
is_color_value :: proc(v: Value) -> bool {
    return v.kind == .Color || is_keyword(v, .Current_Color)
}

@(private)
is_flex_direction :: proc(v: Value) -> bool {
    return is_keyword(v, .Row, .Row_Reverse, .Column, .Column_Reverse)
}

@(private)
is_flex_wrap :: proc(v: Value) -> bool {
    return is_keyword(v, .No_Wrap, .Wrap, .Wrap_Reverse)
}

@(private)
pick_part :: proc(kind: Shorthand_Kind, slot: int, flats: []Flat) -> (pick: Pick, ok: bool) {
    n := len(flats)
    if n == 0 {
        return {}, false
    }
    slash := -1
    for f, i in flats {
        if f.comma {
            return {}, false
        }
        if !f.slash {
            continue
        }
        if slash >= 0 {
            return {}, false
        }
        slash = i
    }
    if slash >= 0 && kind != .Radius {
        return {}, false
    }
    if flats[0].slash || flats[0].declaration == nil {
        return {}, false
    }
    first := flats[0].declaration.value

    switch kind {
    case .None, .Shadow_List, .Origin, .Grid_Lines, .Grid_Area:
        return {}, false

    case .Text_Decoration:
        if n != 1 {
            return {}, false
        }
        return token(0)

    case .Box:
        if n > 4 {
            return {}, false
        }
        return pick_length(flats, box_index(n, slot))

    case .Radius:
        across := slash if slash >= 0 else n
        if across < 1 || across > 4 {
            return {}, false
        }
        if slot < 4 {
            return pick_length(flats, box_index(across, slot))
        }
        if slash < 0 {
            return omitted(keyword(.Auto))
        }
        down := n - slash - 1
        if down < 1 || down > 4 {
            return {}, false
        }
        return pick_length(flats, slash + 1 + box_index(down, slot - 4))

    case .Corner:
        if n > 2 {
            return {}, false
        }
        if slot == 1 && n == 1 {
            return omitted(keyword(.Auto))
        }
        return pick_length(flats, slot)

    case .Pair:
        if n > 2 {
            return {}, false
        }
        return pick_length(flats, min(slot, n - 1))

    case .Translate:
        if n == 1 && is_keyword(first, .None) {
            return omitted(length(0))
        }
        if n > 2 {
            return {}, false
        }
        if slot == 1 && n == 1 {
            return omitted(length(0))
        }
        return pick_length(flats, slot)

    case .Scrollbar_Color:
        if n == 1 && is_keyword(first, .Auto) {
            return omitted(rgba(0, 0, 0, 0))
        }
        if n != 2 {
            return {}, false
        }
        return token(slot)

    case .Place_Items:
        if n > 2 {
            return {}, false
        }
        return token(0 if slot == 0 else n - 1)

    case .Background:
        none := is_keyword(first, .None)
        if n != 1 || !(none || is_color_value(first)) {
            return {}, false
        }
        if slot == 1 {
            return omitted(keyword(.None))
        }
        if none {
            return omitted(rgba(0, 0, 0, 0))
        }
        return token(0)

    case .Border, .Outline:
        found := any_order(flats, {is_border_width, is_border_style, is_color_value}, slot) or_return
        if found < 0 {
            switch slot {
            case 0: return omitted(length(3))
            case 1: return omitted(keyword(.None))
            }
            return omitted(keyword(.Current_Color))
        }
        v := flats[found].declaration.value
        if is_zero(v) {
            return omitted(length(0))
        }
        if is_keyword(v, .Thin) {
            return omitted(length(1))
        }
        return token(found)

    case .Flex_Flow:
        found := any_order(flats, {is_flex_direction, is_flex_wrap}, slot) or_return
        if found >= 0 {
            return token(found)
        }
        return omitted(keyword(.Row) if slot == 0 else keyword(.No_Wrap))

    case .Flex:
        return pick_flex(flats, slot)
    }
    return {}, false
}

@(private)
pick_length :: proc(flats: []Flat, i: int) -> (Pick, bool) {
    if is_zero(flats[i].declaration.value) {
        return omitted(length(0))
    }
    return token(i)
}

// find the token for slot when the parts can come in any order, -1 means it is left out
@(private)
any_order :: proc(flats: []Flat, parts: []proc(v: Value) -> bool, slot: int) -> (int, bool) {
    claimed: [4]int = -1
    outer: for f, i in flats {
        for part, k in parts {
            if claimed[k] < 0 && part(f.declaration.value) {
                claimed[k] = i
                continue outer
            }
        }
        return 0, false
    }
    return claimed[slot], true
}

// flex is none, auto, or grow and shrink side by side with the basis before or after
@(private)
pick_flex :: proc(flats: []Flat, slot: int) -> (Pick, bool) {
    n := len(flats)
    first := flats[0].declaration.value
    if n == 1 && is_keyword(first, .None) {
        return omitted(number(0) if slot < 2 else keyword(.Auto))
    }
    if n == 1 && is_keyword(first, .Auto) {
        return omitted(number(1) if slot < 2 else keyword(.Auto))
    }

    grow, shrink, basis := -1, -1, -1
    zero_basis := false
    for i := 0; i < n; i += 1 {
        v := flats[i].declaration.value
        switch {
        case v.kind == .Number && grow < 0:
            grow = i
            if i + 1 < n && flats[i + 1].declaration.value.kind == .Number {
                shrink = i + 1
                i += 1
            }
        case is_zero(v) && basis < 0:
            basis = i
            zero_basis = true
        case v.kind != .Number && basis < 0:
            basis = i
        case:
            return {}, false
        }
    }

    switch slot {
    case 0:
        if grow >= 0 {
            return token(grow)
        }
        return omitted(number(1))
    case 1:
        if shrink >= 0 {
            return token(shrink)
        }
        return omitted(number(1))
    }
    if basis < 0 || zero_basis {
        return omitted(length(0))
    }
    return token(basis)
}

// a bare word in a custom property, like top or an area name
// the compiler cant tell where the property is used, so it keep the word as a one name font family
@(private)
token_word :: proc(e: ^Engine, v: Value) -> (word: string, ok: bool) {
    if v.kind != .Family {
        return "", false
    }
    i := int(v.number)
    if i <= 0 || i >= len(e.families) || len(e.families[i]) != 1 {
        return "", false
    }
    return e.families[i][0], true
}

// one position written in transform-origin, a token or a word split out of one
@(private)
Origin_Item :: struct {
    value: Value,
    word:  string,
    flat:  int,
}

// which axis a transform-origin keyword belong to, -1 for center and lengths, and where it put the origin
@(private)
origin_keyword :: proc(item: Origin_Item) -> (axis: int, percent: f32, ok: bool) {
    v, word := item.value, item.word
    switch {
    case is_keyword(v, .Left) || word == "left":     return 0, 0, true
    case is_keyword(v, .Right) || word == "right":   return 0, 100, true
    case is_keyword(v, .Top) || word == "top":       return 1, 0, true
    case is_keyword(v, .Bottom) || word == "bottom": return 1, 100, true
    case is_keyword(v, .Center) || word == "center": return -1, 50, true
    }
    return -1, 0, false
}

// transform-origin is one or two positions, a vertical keyword first swap them like css does
@(private)
pick_origin :: proc(e: ^Engine, slot: int, flats: []Flat) -> (pick: Pick, ok: bool) {
    items: [2]Origin_Item
    n := 0
    for f, i in flats {
        if f.slash || f.comma || n == 2 {
            return {}, false
        }
        v := f.declaration.value
        word, named := token_word(e, v)
        if !named {
            items[n] = {value = v, flat = i}
            n += 1
            continue
        }
        // a custom property holding top left arrive as one name, see token_word
        for part in strings.fields_iterator(&word) {
            if n == 2 {
                return {}, false
            }
            items[n] = {word = part, flat = -1}
            n += 1
        }
    }
    if n == 0 {
        return {}, false
    }
    order := [2]int{0, -1}
    first_axis, _, _ := origin_keyword(items[0])
    if n == 2 {
        order = {0, 1}
        second_axis, _, _ := origin_keyword(items[1])
        if first_axis == 1 || second_axis == 0 {
            order = {1, 0}
        }
    } else if first_axis == 1 {
        order = {-1, 0}
    }
    i := order[slot]
    if i < 0 {
        return omitted(length(50, .Percent))
    }
    axis, percent, keyword := origin_keyword(items[i])
    if keyword {
        if axis >= 0 && axis != slot {
            return {}, false
        }
        return omitted(length(percent, .Percent))
    }
    if items[i].flat < 0 {
        return {}, false
    }
    return token(items[i].flat)
}

// one grid line: auto, a line number, an area name, or span and a count in either order
@(private)
grid_line :: proc(e: ^Engine, flats: []Flat, start: int) -> (pick: Pick, named_area: bool, ok: bool) {
    is_span :: proc(e: ^Engine, v: Value) -> bool {
        word, _ := token_word(e, v)
        return is_keyword(v, .Span) || word == "span"
    }
    is_count :: proc(v: Value) -> bool {
        return v.kind == .Number && v.number >= 1 && math.floor(v.number) == v.number
    }
    switch len(flats) {
    case 1:
        v := flats[0].declaration.value
        if is_keyword(v, .Area) {
            return {flat = start}, true, true
        }
        if word, named := token_word(e, v); named && word != "span" && word != "auto" {
            return {flat = -1, value = area(word)}, true, true
        }
        if is_keyword(v, .Auto) || (v.kind == .Number && v.number != 0 && math.floor(v.number) == v.number) {
            return {flat = start}, false, true
        }
    case 2:
        a, b := flats[0].declaration.value, flats[1].declaration.value
        if is_span(e, a) && is_count(b) {
            return {flat = -1, value = span(int(b.number))}, false, true
        }
        if is_count(a) && is_span(e, b) {
            return {flat = -1, value = span(int(a.number))}, false, true
        }
    }
    return {}, false, false
}

// grid-row and grid-column are start / end, grid-area is row start / column start / row end / column end
// a line left out repeat an area name it pair with, else it is auto
@(private)
pick_grid :: proc(e: ^Engine, kind: Shorthand_Kind, slot: int, flats: []Flat) -> (pick: Pick, ok: bool) {
    PAIRED_LINES :: [4]int{0, 0, 0, 0}
    PAIRED_AREA :: [4]int{0, 0, 0, 1}
    most := 2 if kind == .Grid_Lines else 4
    starts: [5]int
    count := 1
    for f, i in flats {
        if f.comma {
            return {}, false
        }
        if !f.slash {
            continue
        }
        if count == most {
            return {}, false
        }
        starts[count] = i + 1
        count += 1
    }
    starts[count] = len(flats) + 1
    for i in 0 ..< count {
        if starts[i + 1] - 1 <= starts[i] {
            return {}, false
        }
    }
    line := slot
    paired := PAIRED_LINES if kind == .Grid_Lines else PAIRED_AREA
    for line >= count {
        source := paired[line]
        if source >= count {
            line = source
            continue
        }
        found, named_area, valid := grid_line(e, flats[starts[source]:starts[source + 1] - 1], starts[source])
        if !valid {
            return {}, false
        }
        if named_area {
            return found, true
        }
        return omitted(keyword(.Auto))
    }
    found, _, valid := grid_line(e, flats[starts[line]:starts[line + 1] - 1], starts[line])
    return found, valid
}
