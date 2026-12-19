package video

import "base:runtime"
import css "src:core/style"
import style_native "src:core/style/native"

CSS_TAG :: "video"

css_defaults: css.Stylesheet_Desc

@(private="file")
PART_PSEUDO := [Controls_Part]css.Pseudo_Element{
    .Root           = .Media_Controls,
    .Panel          = .Media_Controls_Panel,
    .Overlay_Play   = .Media_Controls_Overlay_Play_Button,
    .Play           = .Media_Controls_Play_Button,
    .Current_Time   = .Media_Controls_Current_Time_Display,
    .Remaining_Time = .Media_Controls_Time_Remaining_Display,
    .Timeline       = .Media_Controls_Timeline,
    .Mute           = .Media_Controls_Mute_Button,
    .Volume         = .Media_Controls_Volume_Slider,
    .Fullscreen     = .Media_Controls_Fullscreen_Button,
}

@(init)
_init_default :: proc "contextless" () {
    context = runtime.default_context()
    css_defaults = css.sheet()

    css.rule(&css_defaults, CSS_TAG)->set_max_width(100, .Percent)
    defaults := CONTROLS_DEFAULTS
    for part in ([?]Controls_Part{.Current_Time, .Remaining_Time}) {
        d := defaults[part]
        css.rule(&css_defaults, CSS_TAG, pseudo = PART_PSEUDO[part])->set_color(d.color)->set_font_size(d.font_size)
    }
    overlay := CONTROLS_DEFAULTS[.Overlay_Play]
    css.rule(&css_defaults, CSS_TAG, pseudo = .Media_Controls_Overlay_Play_Button)->set_color(overlay.color)->set_background_color(overlay.background)
}

apply_style :: proc(n: ^Node, c: css.Computed_Style, alpha: f32, pseudo: style_native.Pseudo_Styles) {
    s := cast(^Video_Style)n._internal_style
    s.tint.a = u8(clamp(alpha * 255 + 0.5, 0, 255))
    defaults := CONTROLS_DEFAULTS
    for part in Controls_Part {
        out := defaults[part]
        if p := pseudo[PART_PSEUDO[part]]; p != nil {
            out.hidden = p[.Display].keyword == .None
            out.opacity = clamp(p[.Opacity].number, 0, 1)
            out.color = style_native.color(p[.Color])
            out.background = style_native.color(p[.Background_Color])
            out.font_size = p[.Font_Size].number
        }
        s.controls[part] = out
    }
    if enclosure := pseudo[.Media_Controls_Enclosure]; enclosure != nil {
        s.controls[.Root].hidden |= enclosure[.Display].keyword == .None
        s.controls[.Root].opacity *= clamp(enclosure[.Opacity].number, 0, 1)
    }
    n->damage()
}
