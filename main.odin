package test

import "core:fmt"
import "core:strings"
import "core:time"
import "src:core/common"
import "src:core/inspector"
import "src:core/layout"
import "src:core/events"
import "src:core/node"
import "src:core/paint"
import "src:core/painter"
import "src:core/platform"
import "src:core/redraw"
import "src:core/text"
import "src:ui/box"
import "src:ui/button"
import "src:ui/img"
import "src:ui/input"
import "src:ui/scroll_area"
import "src:ui/svg_node"
import "src:ui/text_node"
import "src:ui/textarea"

TIGER_SVG :: #load("tiger.svg")

ui_font: ^text.Font_Set
devtools: ^inspector.Inspector
fps_label: ^text_node.Text_Node
stress_text: ^text_node.Text_Node
scroll_panel: ^scroll_area.Scroll_Area
photo: ^img.Img_Node
action_btn: ^button.Button
action_label: ^text_node.Text_Node
click_count: int
painted_before: u64

build_ui :: proc(root: ^node.Node) {
    root->style()->set_box_sizing(.BorderBox)->set_flex_direction(.Row)->set_padding(16)->set_gap(16)

    sidebar := box.New({background = {35, 39, 50, 255}, radius = 8}, "sidebar")
    sidebar->style()->set_width(220)->set_padding(12)->set_gap(8)
    for i in 0 ..< 5 {
        item := box.New({background = {52, 58, 74, 255}, radius = 6}, "item")
        item->style()->set_height(36)
        if i == 0 do item->style().background = {88, 101, 242, 255}
        sidebar->add(item)
    }

    main_col := node.New("main")
    main_col->style()->set_flex_grow(1)->set_flex_shrink(1)->set_flex_basis(0, node.percent)->set_flex_direction(.Column)->set_gap(16)

    header := box.New({background = {35, 39, 50, 255}, radius = 8}, "header")
    header->style()->
        set_height(56)->
        set_flex_direction(.Row)->
        set_align_items(.Center)->
        set_justify_content(.FlexEnd)->
        set_padding_inline(12)->
        set_gap(8)->
        set_font(ui_font)->
        set_font_size(13)

    action_btn = button.New(style = {radius = 6}, key = "action")
    action_label = text_node.New("Click me")
    action_btn->add(action_label)
    action_btn.onclick = proc(self: ^node.BaseNode, e: ^events.Mouse_Event) {
        click_count += 1
        action_label->set_text(fmt.tprintf("Clicked %d", click_count))
    }
    header->add(action_btn)

    cards := node.New("cards")
    cards->style()->set_flex_direction(.Row)->set_gap(16)->set_height(120)
    card_colors := [3]common.Color{
        {87, 242, 135, 255},
        {254, 231, 92, 255},
        {235, 69, 158, 255},
    }
    for color in card_colors {
        card := box.New({background = color, radius = 10}, "card")
        card->style()->set_flex_grow(1)
        cards->add(card)
    }

    content := box.New({background = {35, 39, 50, 255}, radius = 8}, "content")
    content->style()->set_flex_grow(1)->set_flex_direction(.Row)->set_gap(16)->set_padding(16)->set_overflow(.Hidden)->set_color({220, 224, 235, 255})->set_font_size(10)->set_line_height(1.35, node.percent)->set_font(ui_font)

    tiger, tiger_err := svg_node.New(string(TIGER_SVG), {}, "tiger")
    assert(tiger_err == .None, "failed to parse embedded tiger.svg")
    tiger->style()->set_flex_grow(1)->set_flex_basis(0, node.percent)->set_height(100, node.percent)
    content->add(tiger)

    photo = img.New("test-gif.gif", {fit = .Cover}, "photo")
    photo->style()->set_flex_grow(1)->set_flex_basis(0, node.percent)->set_height(100, node.percent)
    content->add(photo)

    text_panel := scroll_area.New({
        vertical   = .Auto,
        horizontal = .Hidden,
    }, "stress-text-panel")
    scroll_panel = text_panel
    text_panel->style()->
        set_flex_grow(1)->
        set_flex_shrink(0)->
        set_flex_basis(0, node.percent)->
        set_height(100, node.percent)->
        set_padding_top(12)->
        set_padding_right(18)->
        set_padding_bottom(12)->
        set_padding_left(12)
    stress_text = text_node.New(
        "Banana; GPU curve-rendered text via HarfBuzz. " +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "This paragraph wraps greedily at word boundaries when the box gets narrow.\n" +
            "Fallback: สวัสดีชาวโลก 你好世界，こんにちは。 مرحبا بالعالم mixed with Latin.\n" +
            "Explicit newlines work too.",
        "hello",
    )
    text_panel->add(stress_text)
    content->add(text_panel)

    form_demo := box.New({background = {30, 33, 42, 255}, radius = 8}, "form-demo")
    form_demo->style()->
        set_flex_grow(1)->
        set_flex_basis(0, node.percent)->
        set_flex_direction(.Column)->
        set_align_items(.Stretch)->
        set_padding(12)->
        set_gap(8)->
        set_font(ui_font)
    name_field := input.New("Your name...")
    bio_field := textarea.New("Tell us about yourself...")
    bio_field.rows = 4
    form_demo->add(name_field, bio_field)
    content->add(form_demo)

    weights := box.New({background = {30, 33, 42, 255}, radius = 8}, "weights")
    weights->style()->
        set_flex_grow(1)->
        set_flex_basis(0, node.percent)->
        set_flex_direction(.Column)->
        set_flex_wrap(.NoWrap)->
        set_align_items(.Stretch)->
        set_padding(12)->
        set_font_size(14)->
        set_overflow(.Hidden)
    for w in ([?]node.FontWeight{100, 200, 300, 400, 500, 600, 700, 800, 900} ) {
        row := box.New({}, "weight-row")
        row->style()->set_font_weight(w)->set_flex_shrink(0)->set_min_height(21)
        row->add(text_node.New(fmt.tprintf("%d Aa", w)))
        weights->add(row)
    }
    content->add(weights)

    main_col->add(header, cards, content)
    root->add(sidebar, main_col)

    fps_box := box.New({}, "fps")
    fps_box->style()->
        set_position(.Absolute)->
        set_top(4)->
        set_right(8)->
        set_font(ui_font)->
        set_font_size(14)->
        set_color({255, 255, 255, 180})
    fps_label = text_node.New("-- FPS")
    fps_box->add(fps_label)
    root->add(fps_box)
}

// A label rewritten every frame would itself be a reason to paint every frame, so it
// follows a timer and counts the frames that were painted.
watch_frames :: proc(window: ^platform.Window) {
    window.loop->set_interval(proc(ctx: rawptr) {
        window := cast(^platform.Window)ctx
        stats := platform.frame_stats(window)
        fps_label->set_text(fmt.tprintf(
            "%d painted/s  tick %.2f ms",
            stats.painted - painted_before,
            time.duration_milliseconds(stats.tick_cost),
        ))
        painted_before = stats.painted
    }, time.Second, window)
}

render_frame :: proc(window: ^platform.Window) {
    s := window.scale if window.scale > 0 else 1

    layout.update(window.root, f32(window.width) / s, f32(window.height) / s)
    inspector.update(devtools)

    // if redraw.dirty() do paint_frame(window)
    paint_frame(window)

    common.profile_frame_end()
    free_all(context.temp_allocator)
}

paint_frame :: proc(window: ^platform.Window) {
    s := window.scale if window.scale > 0 else 1
    painter.begin_frame(window.painter, common.Color{24, 27, 34, 255})
    dpi := common.IDENTITY_TRANSFORM
    dpi.scale = {s, s}
    painter.push_transform(window.painter, dpi, {0, 0})
    paint.draw(window.painter, window.root)
    painter.pop_transform(window.painter)
    painter.end_frame(window.painter)
}

dynamic_stress_text :: proc(variant: int) -> string {
    b := strings.builder_make(context.temp_allocator)
    for line in 0 ..< 80 {
        strings.write_string(&b, "Deterministic dynamic text: HarfBuzz shaping, layout, atlas insertion, and retained mesh replacement. ")
        // Eight previously unseen CJK glyphs per change; all are covered by the
        // registered Microsoft YaHei fallback font.
        for j in 0 ..< 8 do strings.write_rune(&b, rune(0x4E00 + variant * 8 + j))
        strings.write_string(&b, " mixed with Latin and wrapping text.\n")
        _ = line
    }
    return strings.to_string(b)
}
