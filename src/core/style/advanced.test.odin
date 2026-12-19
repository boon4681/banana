#+build !wasm32
package style

import "core:testing"

class_test :: proc(name: string) -> Selector_Test { return {kind = .Class, name = name} }
one :: proc(tests: []Selector_Test, next := Combinator.None) -> Selector {
    steps := make([]Selector_Step, 1, context.temp_allocator)
    steps[0] = {tests = tests, next = next}
    return {steps = steps}
}

@(test)
is_where_not_list_and_has :: proc(t: ^testing.T) {
    scene: Scene
    scene[1] = {classes = []string{"card"}}
    scene[2] = {parent = 1, classes = []string{"title"}}
    scene[3] = {parent = 1, previous = 2, classes = []string{"body"}}
    scene[4] = {parent = 3, classes = []string{"icon"}}
    e := make_engine(&scene); defer destroy(e)
    for id in 1..<5 { attach_node(e, Node_Id(id)) }
    update(e)
    is_test := Selector_Test{kind = .Is, selectors = []Selector{one({class_test("title")}), one({{kind = .Id, name = "x"}})}}
    testing.expect(t, matches_test(e, 2, is_test))
    testing.expect(t, !matches_test(e, 3, is_test))
    not_list := is_test
    not_list.negate = true
    testing.expect(t, matches_test(e, 3, not_list))
    testing.expect_value(t, specificity(one({is_test})), Specificity{1, 0, 0})
    where_test := is_test
    where_test.kind = .Where
    testing.expect_value(t, specificity(one({where_test})), Specificity{0, 0, 0})
    child_icon := Selector_Test{kind = .Has, selectors = []Selector{one({class_test("icon")}, .Child)}}
    any_icon := Selector_Test{kind = .Has, selectors = []Selector{one({class_test("icon")}, .Descendant)}}
    next_body := Selector_Test{kind = .Has, selectors = []Selector{one({class_test("body")}, .Adjacent_Sibling)}}
    testing.expect(t, !matches_test(e, 1, child_icon))
    testing.expect(t, matches_test(e, 3, child_icon))
    testing.expect(t, matches_test(e, 1, any_icon))
    testing.expect(t, !matches_test(e, 4, any_icon))
    testing.expect(t, matches_test(e, 2, next_body))
    testing.expect(t, !matches_test(e, 3, next_body))
    testing.expect(t, matches_test(e, 1, {kind = .First_Child}) && matches_test(e, 1, {kind = .Only_Child}))
    _, err := add_rule(e, []Selector_Test{class_test("card"), any_icon}, []Declaration{{property = .Color, value = RED}})
    testing.expect_value(t, err, Error.None)
    update(e); expect_color(t, e, 1, RED)
    scene[4].classes = nil; classes_changed(e, 4)
    update(e); expect_color(t, e, 1, BLACK)
    _, err = add_rule(e, []Selector_Test{{kind = .Has}}, nil)
    testing.expect_value(t, err, Error.Invalid_Selector)
    _, err = add_rule(e, []Selector_Test{{kind = .Has, selectors = []Selector{one({class_test("a")})}}}, nil)
    testing.expect_value(t, err, Error.Invalid_Selector)
    scene[1].states = {.Focus_Within}; states_changed(e, 1)
    add_rule(e, []Selector_Test{{kind = .State, state = .Focus_Within}}, []Declaration{{property = .Color, value = BLUE}})
    update(e); expect_color(t, e, 1, BLUE)
}

@(test)
pseudo_elements_have_their_own_style :: proc(t: ^testing.T) {
    scene: Scene
    scene[1] = {tag = "input"}
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1)
    set_inline(e, 1, []Declaration{{property = .Color, value = RED}, {property = .Font_Size, value = length(20)}})
    update(e)
    testing.expect(t, pseudo_style(e, 1, .Placeholder) == nil)
    sheet, err := add_stylesheet(e, {version = IR_VERSION, rules = []Rule{{
        selectors = []Selector{{steps = []Selector_Step{{tests = []Selector_Test{{kind = .Tag, name = "input"}}}}, pseudo = .Placeholder}},
        declarations = []Declaration{{property = .Background_Color, value = BLUE}, {property = .Width, value = length(2, .Em)}},
    }}})
    testing.expect_value(t, err, Error.None)
    changes, _ := update(e)
    testing.expect(t, len(changes) == 1 && changes[0].pseudo && changes[0].properties == {})
    placeholder := pseudo_style(e, 1, .Placeholder)
    testing.expect(t, placeholder != nil)
    testing.expect_value(t, placeholder[.Background_Color], BLUE)
    testing.expect_value(t, placeholder[.Color], RED)
    testing.expect_value(t, placeholder[.Width], length(40))
    own, _ := computed_style(e, 1)
    testing.expect_value(t, own[.Background_Color], rgba(0, 0, 0, 0))
    remove_stylesheet(e, sheet)
    changes, _ = update(e)
    testing.expect(t, len(changes) == 1 && pseudo_style(e, 1, .Placeholder) == nil)
}

@(test)
custom_properties_inherit_substitute_and_fail_safely :: proc(t: ^testing.T) {
    scene: Scene
    scene[2].parent = 1
    scene[3].parent = 2
    e := make_engine(&scene); defer destroy(e)
    for id in 1..<4 { attach_node(e, Node_Id(id)) }
    testing.expect_value(t, set_inline_custom(e, 1, []Custom_Declaration{
        {name = "--gap", declaration = {value = length(2, .Em)}},
        {name = "--accent", declaration = {value = RED}},
        {name = "--double", declaration = calc(.Width, {}, false)},
        {name = "--n", declaration = {value = number(3)}},
        {name = "--loop-a", declaration = {variable = "--loop-b"}},
        {name = "--loop-b", declaration = {variable = "--loop-a"}},
    }), Error.None)
    set_inline_custom(e, 2, []Custom_Declaration{{name = "--gap", declaration = {value = length(10)}}})
    set_inline(e, 1, []Declaration{{property = .Font_Size, value = length(10)}})
    doubled := calc(.Padding_Left, {})
    doubled.vars = []Calc_Var{{name = "--gap", factor = 2}, {name = "--n", factor = 1, unit = .Px, numeric = true}}
    set_inline(e, 3, []Declaration{
        {property = .Font_Size, value = length(30)},
        {property = .Color, variable = "--accent"},
        {property = .Width, variable = "--gap"},
        {property = .Height, variable = "--missing", has_fallback = true, value = length(7)},
        {property = .Min_Width, variable = "--missing"},
        {property = .Max_Width, variable = "--accent"},
        {property = .Margin_Left, variable = "--loop-a", has_fallback = true, value = length(4)},
        doubled,
    })
    update(e)
    c, _ := computed_style(e, 3)
    testing.expect_value(t, c[.Color], RED)
    testing.expect_value(t, c[.Width], length(10))
    testing.expect_value(t, c[.Height], length(7))
    testing.expect_value(t, c[.Min_Width], keyword(.Auto))
    testing.expect_value(t, c[.Max_Width], keyword(.None))
    testing.expect_value(t, c[.Margin_Left], length(4))
    testing.expect_value(t, c[.Padding_Left], length(23))
    set_inline(e, 2, []Declaration{{property = .Font_Size, value = length(5)}, {property = .Width, variable = "--gap"}})
    clear_inline(e, 3)
    set_inline_custom(e, 2, nil)
    set_inline(e, 3, []Declaration{{property = .Font_Size, value = length(30)}, {property = .Width, variable = "--gap"}})
    update(e)
    c, _ = computed_style(e, 2); testing.expect_value(t, c[.Width], length(10))
    c, _ = computed_style(e, 3); testing.expect_value(t, c[.Width], length(60))
    v, ok := custom_value(e, 3, "--n")
    testing.expect(t, ok && v == number(3))
    _, ok = custom_value(e, 3, "--loop-a")
    testing.expect(t, !ok)
    testing.expect_value(t, set_inline_custom(e, 1, []Custom_Declaration{{name = "gap"}}), Error.Invalid_Declaration)
}

@(test)
custom_property_dependencies_use_the_declaring_scope :: proc(t: ^testing.T) {
    scene: Scene
    scene[2].parent = 1
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1); attach_node(e, 2)
    set_inline_custom(e, 1, []Custom_Declaration{
        {name = "--base", declaration = {value = length(10)}},
        {name = "--size", declaration = {variable = "--base"}},
    })
    set_inline_custom(e, 2, []Custom_Declaration{{name = "--base", declaration = {value = length(99)}}})
    set_inline(e, 2, []Declaration{{property = .Width, variable = "--size"}, {property = .Height, variable = "--base"}})
    update(e)
    c, _ := computed_style(e, 2)
    testing.expect_value(t, c[.Width], length(10))
    testing.expect_value(t, c[.Height], length(99))
}

@(test)
shorthands_of_one_kind_have_the_same_parts :: proc(t: ^testing.T) {
    for s in SHORTHANDS {
        testing.expectf(t, len(s.parts) == shorthand_slots(s.kind), "%s has %d parts, other %v have %d", s.name, len(s.parts), s.kind, shorthand_slots(s.kind))
    }
}

@(test)
shorthands_parse_after_var_substitution :: proc(t: ^testing.T) {
    scene: Scene
    scene[2].parent = 1
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1); attach_node(e, 2)
    var :: proc(name: string, fallback: []Token = nil) -> Token { return {declaration = {variable = name}, fallback = fallback} }
    literal :: proc(v: Value) -> Token { return {declaration = {value = v}} }
    set_inline_custom(e, 1, []Custom_Declaration{
        {name = "--color", declaration = {value = RED}},
        {name = "--width", declaration = {value = length(2, .Em)}},
        {name = "--edge", declaration = {tokens = []Token{literal(length(4)), literal(keyword(.Solid)), literal(BLUE)}}},
        {name = "--pad", declaration = {tokens = []Token{literal(length(1)), literal(length(2))}}},
        {name = "--grow", declaration = {value = number(2)}},
    })
    // border: var(--color) solid var(--width), where only the values tell which part each var is
    border := []Token{var("--color"), literal(keyword(.Solid)), var("--width")}
    edge := []Token{var("--edge")}
    pad := []Token{var("--pad")}
    flex := []Token{var("--grow")}
    broken := []Token{var("--missing"), literal(keyword(.Solid))}
    fallback := []Token{var("--missing", []Token{literal(length(6)), literal(length(7))})}
    set_inline(e, 2, []Declaration{
        {property = .Font_Size, value = length(10)},
        {property = .Border_Top_Width, shorthand = .Border, slot = 0, tokens = border},
        {property = .Border_Top_Style, shorthand = .Border, slot = 1, tokens = border},
        {property = .Border_Top_Color, shorthand = .Border, slot = 2, tokens = border},
        {property = .Border_Left_Width, shorthand = .Border, slot = 0, tokens = edge},
        {property = .Border_Left_Style, shorthand = .Border, slot = 1, tokens = edge},
        {property = .Border_Left_Color, shorthand = .Border, slot = 2, tokens = edge},
        {property = .Padding_Top, shorthand = .Box, slot = 0, tokens = pad},
        {property = .Padding_Right, shorthand = .Box, slot = 1, tokens = pad},
        {property = .Padding_Bottom, shorthand = .Box, slot = 2, tokens = pad},
        {property = .Flex_Grow, shorthand = .Flex, slot = 0, tokens = flex},
        {property = .Flex_Basis, shorthand = .Flex, slot = 2, tokens = flex},
        {property = .Outline_Style, shorthand = .Outline, slot = 1, tokens = broken},
        {property = .Padding_Left, shorthand = .Box, slot = 3, tokens = fallback},
    })
    update(e)
    c, _ := computed_style(e, 2)
    testing.expect_value(t, c[.Border_Top_Width], length(20))
    testing.expect_value(t, c[.Border_Top_Color], RED)
    testing.expect_value(t, c[.Border_Left_Width], length(4))
    testing.expect_value(t, c[.Border_Left_Color], BLUE)
    testing.expect_value(t, c[.Padding_Top], length(1))
    testing.expect_value(t, c[.Padding_Right], length(2))
    testing.expect_value(t, c[.Padding_Bottom], length(1))
    testing.expect_value(t, c[.Flex_Grow], number(2))
    testing.expect_value(t, c[.Flex_Basis], length(0))
    // a missing var with no fallback make the shorthand invalid, so the part is unset
    testing.expect_value(t, c[.Outline_Style], keyword(.None))
    testing.expect_value(t, c[.Padding_Left], length(7))
}

@(test)
min_max_clamp_and_font_relative_units :: proc(t: ^testing.T) {
    scene: Scene
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1)
    set_environment(e, {width = 1000, height = 500, root_font_size = 16})
    clamped := Declaration{property = .Font_Size, value = MATH, math = []Math_Op{
        {kind = .Term, calc = #partial {.Px = 12}}, {kind = .Term, calc = #partial {.Vw = 5}}, {kind = .Term, calc = #partial {.Px = 40}}, {kind = .Clamp},
    }}
    fluid := Declaration{property = .Width, value = MATH, math = []Math_Op{
        {kind = .Term, calc = #partial {.Percent = 100}}, {kind = .Term, calc = #partial {.Px = 500}}, {kind = .Min, count = 2},
        {kind = .Term, calc = #partial {.Px = 20}}, {kind = .Sub},
    }}
    testing.expect_value(t, set_inline(e, 1, []Declaration{
        clamped, fluid,
        {property = .Height, value = length(2, .Ch)},
        {property = .Padding_Top, value = length(2, .Ex)},
    }), Error.None)
    update(e)
    c, _ := computed_style(e, 1)
    testing.expect_value(t, c[.Font_Size], length(40))
    testing.expect_value(t, c[.Width].unit, Unit.Math)
    testing.expect_value(t, evaluate(e, c[.Width], 300), f32(280))
    testing.expect_value(t, evaluate(e, c[.Width], 900), f32(480))
    testing.expect_value(t, c[.Height], length(40))
    set_font_metrics(e, proc(_: rawptr, _: Node_Id, _: []string, weight: f32) -> (ex, ch: f32) { return 0.25, weight/1000 })
    update(e)
    c, _ = computed_style(e, 1)
    testing.expect_value(t, c[.Height], length(32))
    testing.expect_value(t, c[.Padding_Top], length(20))
    first := c[.Width]
    update(e)
    c, _ = computed_style(e, 1)
    testing.expect_value(t, c[.Width], first)
    clear_inline(e, 1); update(e)
    testing.expect(t, !e.expressions[int(first.number)].used)
    broken := fluid
    broken.math = fluid.math[:3]
    testing.expect_value(t, set_inline(e, 1, []Declaration{broken}), Error.None)
    broken.math = fluid.math[2:]
    testing.expect_value(t, set_inline(e, 1, []Declaration{broken}), Error.Invalid_Declaration)
}

@(test)
transform_lists_resolve_and_interpolate :: proc(t: ^testing.T) {
    scene: Scene
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1)
    list := proc(x: f32, degrees: f32) -> Declaration {
        @(static) ops: [2]Transform_Op
        ops = {{kind = .Translate, x = length(x, .Em), y = length(50, .Percent)}, {kind = .Rotate, numbers = {0 = degrees}}}
        return {property = .Transform, value = TRANSFORM, transform = ops[:]}
    }
    set_inline(e, 1, []Declaration{{property = .Font_Size, value = length(10)}, list(1, 0)})
    set_transitions(e, 1, []Transition{{property = .Transform, duration = 1, easing = {kind = .Linear}}})
    update(e, 0)
    c, _ := computed_style(e, 1)
    ops := transform_ops(e, c[.Transform])
    testing.expect_value(t, len(ops), 2)
    testing.expect_value(t, ops[0].x, length(10))
    testing.expect_value(t, ops[0].y, length(50, .Percent))
    set_inline(e, 1, []Declaration{{property = .Font_Size, value = length(10)}, list(3, 90)})
    update(e, 0); update(e, 0.5)
    c, _ = presented_style(e, 1)
    ops = transform_ops(e, c[.Transform])
    testing.expect_value(t, ops[0].x, length(20))
    testing.expect_value(t, ops[1].numbers[0], f32(45))
    update(e, 1)
    set_inline(e, 1, nil)
    update(e, 1); update(e, 1.5)
    c, _ = presented_style(e, 1)
    ops = transform_ops(e, c[.Transform])
    testing.expect_value(t, ops[1].numbers[0], f32(45))
    update(e, 2)
    c, _ = presented_style(e, 1)
    testing.expect_value(t, c[.Transform], keyword(.None))
}

@(test)
motion_events_and_font_faces :: proc(t: ^testing.T) {
    scene: Scene
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1)
    kinds := proc(e: ^Engine) -> (set: bit_set[Motion_Event_Kind]) {
        for event in motion_events(e) { set += {event.kind} }
        return
    }
    set_inline(e, 1, []Declaration{{property = .Width, value = length(0)}})
    set_transitions(e, 1, []Transition{{property = .Width, duration = 1, delay = 1}})
    update(e, 0)
    set_inline(e, 1, []Declaration{{property = .Width, value = length(100)}})
    update(e, 0)
    testing.expect_value(t, kinds(e), bit_set[Motion_Event_Kind]{.Transition_Run})
    update(e, 1.5)
    testing.expect_value(t, kinds(e), bit_set[Motion_Event_Kind]{.Transition_Start})
    update(e, 1.6)
    testing.expect_value(t, len(motion_events(e)), 0)
    set_inline(e, 1, []Declaration{{property = .Width, value = length(0)}})
    update(e, 1.6)
    testing.expect_value(t, kinds(e), bit_set[Motion_Event_Kind]{.Transition_Cancel, .Transition_Run})
    update(e, 10)
    testing.expect(t, .Transition_End in kinds(e))
    sheet, err := add_stylesheet(e, {
        version = IR_VERSION,
        rules = []Rule{{
            selectors = []Selector{one({{kind = .Universal}})},
            motion = []Motion_Declaration{
                {property = .Animation_Name, items = []Motion_Item{{name = "pulse"}}},
                {property = .Animation_Duration, items = []Motion_Item{{seconds = 1}}},
                {property = .Animation_Iteration_Count, items = []Motion_Item{{count = 2}}},
            },
        }},
        keyframes = []Keyframes_Desc{{name = "pulse", frames = []Keyframe{
            {offset = 0, declarations = []Declaration{{property = .Opacity, value = number(0)}}},
            {offset = 1, declarations = []Declaration{{property = .Opacity, value = number(1)}}},
        }}},
        font_faces = []Font_Face{{family = "Inter", source = "fonts/inter.ttf"}},
    })
    testing.expect_value(t, err, Error.None)
    testing.expect_value(t, e.font_face_generation, u64(1))
    faces := font_faces(e)
    testing.expect(t, len(faces) == 1 && faces[0].family == "Inter")
    update(e, 10)
    testing.expect_value(t, kinds(e), bit_set[Motion_Event_Kind]{.Animation_Start})
    testing.expect_value(t, motion_events(e)[0].name, "pulse")
    update(e, 11.5)
    testing.expect_value(t, kinds(e), bit_set[Motion_Event_Kind]{.Animation_Iteration})
    update(e, 12.5)
    testing.expect_value(t, kinds(e), bit_set[Motion_Event_Kind]{.Animation_End})
    update(e, 13)
    testing.expect_value(t, len(motion_events(e)), 0)
    remove_stylesheet(e, sheet)
    update(e, 13)
}

@(test)
color_mix_with_var_mixes_at_cascade :: proc(t: ^testing.T) {
    scene: Scene
    scene[2].parent = 1
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1); attach_node(e, 2)
    var :: proc(name: string) -> Token {
        return {declaration = {variable = name}}
    }
    literal :: proc(v: Value) -> Token {
        return {declaration = {value = v}}
    }
    near :: proc(t: ^testing.T, got: Value, want: [4]f32, loc := #caller_location) {
        for i in 0 ..< 4 {
            testing.expectf(t, abs(got.color[i] - want[i]) < 0.002, "channel %v is %v, want %v", i, got.color[i], want[i], loc = loc)
        }
    }
    set_inline_custom(e, 1, []Custom_Declaration{
        {name = "--brand", declaration = {value = RED}},
        // a custom property holding a mix, read later through var()
        {name = "--faded", declaration = {mix = {space = .Srgb, percents = {50, -1}}, tokens = []Token{var("--brand"), literal(rgba(0, 0, 0, 0))}}},
    })
    set_inline(e, 2, []Declaration{
        {property = .Color, value = BLUE},
        {property = .Background_Color, mix = {space = .Srgb, percents = {-1, -1}}, tokens = []Token{var("--brand"), literal(BLUE)}},
        {property = .Border_Top_Color, value = Value{kind = .Color}, variable = "--faded"},
        // currentColor here is this node's own blue
        {property = .Outline_Color, mix = {space = .Oklab, percents = {25, -1}}, tokens = []Token{literal(keyword(.Current_Color)), literal(RED)}},
        {property = .Border_Left_Color, mix = {space = .Srgb, percents = {-1, -1}}, tokens = []Token{var("--missing"), literal(BLUE)}},
    })
    update(e)
    c, _ := computed_style(e, 2)
    near(t, c[.Background_Color], {0.5, 0, 0.5, 1})
    // premultiplied, so transparent only fades red instead of darkening it
    near(t, c[.Border_Top_Color], {1, 0, 0, 0.5})
    // the same numbers src/ts/css/colors.ts give, so a folded and a runtime mix agree
    near(t, c[.Outline_Color], {0.776, 0.286, 0.427, 1})
    // a side that cant resolve make the whole mix invalid, so the property is unset
    testing.expect_value(t, c[.Border_Left_Color], BLUE)
}

@(test)
box_shadow_reads_shadows_out_of_var :: proc(t: ^testing.T) {
    scene: Scene
    scene[2].parent = 1
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1); attach_node(e, 2)
    var :: proc(name: string, fallback: []Token = nil, empty := false) -> Token {
        return {declaration = {variable = name}, fallback = fallback, empty_fallback = empty}
    }
    literal :: proc(v: Value) -> Token {
        return {declaration = {value = v}}
    }
    COMMA :: Token{comma = true}
    clear := literal(rgba(0, 0, 0, 0))
    // what tailwind's shadow-md and ring-2 write, with @property starting values for the rest
    set_inline_custom(e, 1, []Custom_Declaration{
        {name = "--tw-inset-shadow", declaration = {tokens = []Token{literal(number(0)), literal(number(0)), clear}}},
        {name = "--tw-shadow", declaration = {tokens = []Token{
            literal(number(0)), literal(length(4)), literal(length(6)), literal(length(-1)), var("--tw-shadow-color", []Token{literal(rgba(0, 0, 0, 0.1))}), COMMA,
            literal(number(0)), literal(length(2)), literal(length(4)), literal(length(-2)), var("--tw-shadow-color", []Token{literal(rgba(0, 0, 0, 0.1))}),
        }}},
        {name = "--tw-ring-shadow", declaration = {tokens = []Token{
            var("--tw-ring-inset", empty = true), literal(number(0)), literal(number(0)), literal(number(0)), literal(length(2)), var("--tw-ring-color", []Token{literal(keyword(.Current_Color))}),
        }}},
    })
    list := []Token{var("--tw-inset-shadow"), COMMA, var("--tw-ring-shadow"), COMMA, var("--tw-shadow")}
    broken := []Token{var("--tw-shadow"), COMMA}
    set_inline(e, 2, []Declaration{
        {property = .Color, value = BLUE},
        {property = .Box_Shadow, shorthand = .Shadow_List, tokens = list},
    })
    update(e)
    c, _ := computed_style(e, 2)
    got := shadows(e, c[.Box_Shadow])
    testing.expect_value(t, len(got), 3)
    if len(got) == 3 {
        // the clear inset shadow is dropped, the ring take currentColor and the empty fallback put nothing
        testing.expect_value(t, got[0], Shadow{x = 0, y = 0, blur = 0, spread = 2, color = {0, 0, 1, 1}})
        testing.expect_value(t, got[1], Shadow{x = 0, y = 4, blur = 6, spread = -1, color = {0, 0, 0, 0.1}})
        testing.expect_value(t, got[2], Shadow{x = 0, y = 2, blur = 4, spread = -2, color = {0, 0, 0, 0.1}})
    }
    // a trailing comma leave an empty shadow, which make the whole list invalid
    set_inline(e, 2, []Declaration{{property = .Box_Shadow, shorthand = .Shadow_List, tokens = broken}})
    update(e)
    c, _ = computed_style(e, 2)
    testing.expect_value(t, len(shadows(e, c[.Box_Shadow])), 0)
}

@(test)
prefers_color_scheme_follows_the_environment :: proc(t: ^testing.T) {
    dark := []Media_Test{{feature = .Dark}}
    light := []Media_Test{{feature = .Dark, negate = true}}
    testing.expect(t, media_matches({width = 100, height = 100, root_font_size = 16, dark = true}, dark))
    testing.expect(t, !media_matches({width = 100, height = 100, root_font_size = 16, dark = true}, light))
    testing.expect(t, media_matches({width = 100, height = 100, root_font_size = 16}, light))
}

@(test)
origin_grid_and_text_decoration_parse_after_var_substitution :: proc(t: ^testing.T) {
    scene: Scene
    scene[2].parent = 1
    e := make_engine(&scene); defer destroy(e)
    attach_node(e, 1); attach_node(e, 2)
    var :: proc(name: string) -> Token {
        return {declaration = {variable = name}}
    }
    literal :: proc(v: Value) -> Token {
        return {declaration = {value = v}}
    }
    SLASH :: Token{slash = true}
    set_inline_custom(e, 1, []Custom_Declaration{
        // bare words reach the engine as one name font families, see token_word
        {name = "--origin", declaration = {value = FAMILY, families = []string{"top left"}}},
        {name = "--area", declaration = {value = FAMILY, families = []string{"header"}}},
        {name = "--row", declaration = {tokens = []Token{literal(keyword(.Span)), literal(number(2)), SLASH, literal(number(-1))}}},
        {name = "--line", declaration = {value = keyword(.Underline)}},
    })
    origin := []Token{var("--origin")}
    area_tokens := []Token{var("--area")}
    row := []Token{var("--row")}
    line := []Token{var("--line")}
    set_inline(e, 2, []Declaration{
        {property = .Transform_Origin_X, shorthand = .Origin, slot = 0, tokens = origin},
        {property = .Transform_Origin_Y, shorthand = .Origin, slot = 1, tokens = origin},
        {property = .Grid_Column_Start, shorthand = .Grid_Area, slot = 1, tokens = area_tokens},
        {property = .Grid_Column_End, shorthand = .Grid_Area, slot = 3, tokens = area_tokens},
        {property = .Grid_Row_Start, shorthand = .Grid_Lines, slot = 0, tokens = row},
        {property = .Grid_Row_End, shorthand = .Grid_Lines, slot = 1, tokens = row},
        {property = .Text_Decoration_Line, shorthand = .Text_Decoration, slot = 0, tokens = line},
    })
    update(e)
    c, _ := computed_style(e, 2)
    // top left swap into x left and y top
    testing.expect_value(t, c[.Transform_Origin_X], length(0, .Percent))
    testing.expect_value(t, c[.Transform_Origin_Y], length(0, .Percent))
    // one area name fill every line of grid-area
    testing.expect_value(t, c[.Grid_Column_Start], area("header"))
    testing.expect_value(t, c[.Grid_Column_End], area("header"))
    testing.expect_value(t, c[.Grid_Row_Start], span(2))
    testing.expect_value(t, c[.Grid_Row_End], number(-1))
    testing.expect_value(t, c[.Text_Decoration_Line], keyword(.Underline))
}
