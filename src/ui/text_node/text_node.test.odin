#+build !wasm32
package text_node

import "core:testing"
import "src:core/node"

@(test)
computed_zero_text_is_not_replaced_by_native_defaults :: proc(t: ^testing.T) {
    st := node.Text_Style{computed = true, font_size = 16, line_height_specified = true, line_height = 0, line_height_unit = .Point}
    testing.expect_value(t, _line_height_em(st), f32(0))
    st.line_height = 24
    testing.expect_value(t, _line_height_em(st), f32(1.5))
    st.font_size = 0
    testing.expect_value(t, _line_height_em(st), f32(0))
}

@(test)
test_layout_width_preserves_fractional_measurement :: proc(t: ^testing.T) {
    // Yoga measured at 59.5 px but rounded the final rectangle to 60 px.
    // Drawing must keep the measured wrapping width so its line count still
    // agrees with the height returned to layout.
    testing.expect_value(t, _resolve_layout_width_em(5.95, true, 60, 10), f32(5.95))

    // A real resize is not pixel rounding and must use the new rectangle.
    testing.expect_value(t, _resolve_layout_width_em(5.95, true, 80, 10), (80 + WRAP_SLACK) / 10)
}

@(test)
a_line_measured_a_hair_over_its_snapped_rect_still_fits :: proc(t: ^testing.T) {
    widest_em := f32(12.000001)
    testing.expect(t, _resolve_layout_width_em(1055.3333 / 14, true, 168, 14) >= widest_em)
    testing.expect(t, _resolve_layout_width_em(1055.3333 / 14, true, 167, 14) < widest_em)
}

@(test)
measured_text_width_rounds_up_to_the_layout_unit :: proc(t: ^testing.T) {
    testing.expect_value(t, _ceil_layout_unit(168.00002), f32(168 + 1.0 / 64))
    testing.expect_value(t, _ceil_layout_unit(168), f32(168))
    testing.expect(t, _ceil_layout_unit(12.000001 * 14) >= 12.000001 * 14)
}

@(test)
line_feeds_collapse_only_where_white_space_collapses_them :: proc(t: ^testing.T) {
    testing.expect_value(t, _line_feeds("a\nb", .Normal), "a b")
    testing.expect_value(t, _line_feeds("a\nb", .No_Wrap), "a b")
    testing.expect_value(t, _line_feeds("a\nb", .Pre_Line), "a\nb")
    testing.expect_value(t, _line_feeds("a\nb", .Pre), "a\nb")
    testing.expect_value(t, _line_feeds("a\nb", .Pre_Wrap), "a\nb")
    testing.expect_value(t, _line_feeds("a\nb", .Break_Spaces), "a\nb")
}
