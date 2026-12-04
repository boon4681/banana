package style

// every shorthand the engine can read once its var() have values
// the compiler read this table too, so a shorthand added here work in both
@(rodata)
SHORTHANDS := [?]Shorthand{
    {"margin", .Box, {{.Margin_Top}, {.Margin_Right}, {.Margin_Bottom}, {.Margin_Left}}},
    {"padding", .Box, {{.Padding_Top}, {.Padding_Right}, {.Padding_Bottom}, {.Padding_Left}}},
    {"inset", .Box, {{.Top}, {.Right}, {.Bottom}, {.Left}}},
    // banana lays text out left to right, so inline is left and right and block is top and bottom
    {"margin-inline", .Pair, {{.Margin_Left}, {.Margin_Right}}},
    {"margin-block", .Pair, {{.Margin_Top}, {.Margin_Bottom}}},
    {"padding-inline", .Pair, {{.Padding_Left}, {.Padding_Right}}},
    {"padding-block", .Pair, {{.Padding_Top}, {.Padding_Bottom}}},
    {"inset-inline", .Pair, {{.Left}, {.Right}}},
    {"inset-block", .Pair, {{.Top}, {.Bottom}}},
    {"border-width", .Box, {{.Border_Top_Width}, {.Border_Right_Width}, {.Border_Bottom_Width}, {.Border_Left_Width}}},
    {"border-style", .Box, {{.Border_Top_Style}, {.Border_Right_Style}, {.Border_Bottom_Style}, {.Border_Left_Style}}},
    {"border-color", .Box, {{.Border_Top_Color}, {.Border_Right_Color}, {.Border_Bottom_Color}, {.Border_Left_Color}}},
    {"border-radius", .Radius, {
        {.Border_Top_Left_Radius}, {.Border_Top_Right_Radius}, {.Border_Bottom_Right_Radius}, {.Border_Bottom_Left_Radius},
        {.Border_Top_Left_Radius_Y}, {.Border_Top_Right_Radius_Y}, {.Border_Bottom_Right_Radius_Y}, {.Border_Bottom_Left_Radius_Y},
    }},
    {"border-top-left-radius", .Corner, {{.Border_Top_Left_Radius}, {.Border_Top_Left_Radius_Y}}},
    {"border-top-right-radius", .Corner, {{.Border_Top_Right_Radius}, {.Border_Top_Right_Radius_Y}}},
    {"border-bottom-right-radius", .Corner, {{.Border_Bottom_Right_Radius}, {.Border_Bottom_Right_Radius_Y}}},
    {"border-bottom-left-radius", .Corner, {{.Border_Bottom_Left_Radius}, {.Border_Bottom_Left_Radius_Y}}},
    {"border", .Border, {
        {.Border_Top_Width, .Border_Right_Width, .Border_Bottom_Width, .Border_Left_Width},
        {.Border_Top_Style, .Border_Right_Style, .Border_Bottom_Style, .Border_Left_Style},
        {.Border_Top_Color, .Border_Right_Color, .Border_Bottom_Color, .Border_Left_Color},
    }},
    {"border-top", .Border, {{.Border_Top_Width}, {.Border_Top_Style}, {.Border_Top_Color}}},
    {"border-right", .Border, {{.Border_Right_Width}, {.Border_Right_Style}, {.Border_Right_Color}}},
    {"border-bottom", .Border, {{.Border_Bottom_Width}, {.Border_Bottom_Style}, {.Border_Bottom_Color}}},
    {"border-left", .Border, {{.Border_Left_Width}, {.Border_Left_Style}, {.Border_Left_Color}}},
    {"outline", .Outline, {{.Outline_Width}, {.Outline_Style}, {.Outline_Color}}},
    {"gap", .Pair, {{.Row_Gap}, {.Column_Gap}}},
    {"overflow", .Pair, {{.Overflow_X}, {.Overflow_Y}}},
    {"scale", .Pair, {{.Scale_X}, {.Scale_Y}}},
    {"translate", .Translate, {{.Translate_X}, {.Translate_Y}}},
    {"scrollbar-color", .Scrollbar_Color, {{.Scrollbar_Thumb_Color}, {.Scrollbar_Track_Color}}},
    {"place-items", .Place_Items, {{.Align_Items}, {.Justify_Items}}},
    {"background", .Background, {{.Background_Color}, {.Background_Image}}},
    {"flex", .Flex, {{.Flex_Grow}, {.Flex_Shrink}, {.Flex_Basis}}},
    {"flex-flow", .Flex_Flow, {{.Flex_Direction}, {.Flex_Wrap}}},
    // not a css shorthand, but a var() in it can hold whole shadows just the same
    {"box-shadow", .Shadow_List, {{.Box_Shadow}}},
    {"text-decoration", .Text_Decoration, {{.Text_Decoration_Line}}},
    {"transform-origin", .Origin, {{.Transform_Origin_X}, {.Transform_Origin_Y}}},
    {"grid-row", .Grid_Lines, {{.Grid_Row_Start}, {.Grid_Row_End}}},
    {"grid-column", .Grid_Lines, {{.Grid_Column_Start}, {.Grid_Column_End}}},
    {"grid-area", .Grid_Area, {{.Grid_Row_Start}, {.Grid_Column_Start}, {.Grid_Row_End}, {.Grid_Column_End}}},
}
