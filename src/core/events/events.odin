package events

import "src:core/binding"

BLUR_EVENT                 :: "blur"
FOCUS_EVENT                :: "focus"
MOUSE_MOVE_EVENT           :: "mousemove"
MOUSE_LEAVE_EVENT          :: "mouseleave"
MOUSE_ENTER_EVENT          :: "mouseenter"
MOUSE_DOWN_EVENT           :: "mousedown"
MOUSE_UP_EVENT             :: "mouseup"
MOUSE_CLICK_EVENT          :: "click"
MOUSE_WHEEL_EVENT          :: "wheel"
SCROLL_EVENT               :: "scroll"

KEY_DOWN_EVENT             :: "keydown"
KEY_UP_EVENT               :: "keyup"

TEXT_INPUT_EVENT           :: "input"

WINDOW_RESIZE_EVENT        :: "window:resize"
WINDOW_FOCUS_EVENT         :: "window:focus"
WINDOW_BLUR_EVENT          :: "window:blur"
WINDOW_REFRESH_EVENT       :: "window:refresh"
WINDOW_CLOSE_REQUEST_EVENT :: "window:close-request"

TRAY_CLICK_EVENT           :: "tray:click"
TRAY_MENU_EVENT            :: "tray:menu"

DRAG_START_EVENT           :: "dragstart"
DRAG_EVENT                 :: "drag"
DRAG_END_EVENT             :: "dragend"
DRAG_ENTER_EVENT           :: "dragenter"
DRAG_OVER_EVENT            :: "dragover"
DRAG_LEAVE_EVENT           :: "dragleave"
DROP_EVENT                 :: "drop"

ANIMATION_START_EVENT      :: "animationstart"
ANIMATION_ITERATION_EVENT  :: "animationiteration"
ANIMATION_END_EVENT        :: "animationend"
ANIMATION_CANCEL_EVENT     :: "animationcancel"

// Backends translate their native codes to this; see platform/p_glfw.odin
Key  :: binding.Key
Mod  :: binding.Mod
Mods :: binding.Mods

// This is for "keydown", "keyup".
Key_Data :: struct {
    code:   Key,
    key:    rune,
    mods:   Mods,
    repeat: bool,
}

// "textinput"
Text_Data :: struct {
    codepoint: rune,
}

// "mousedown", "mouseup", "mousemove", "click", "mouseenter", "mouseleave"
Mouse_Data :: struct {
    x:      f32,
    y:      f32,
    button: int, // 0 = left, 1 = right, 2 = middle
    mods:   Mods,
    // "mousemove" and "mouseup": where the mouse passed since the event before.
    // valid when the event is handled.
    path:   [][2]f32,
}

// "tray:click", "tray:menu"
Tray_Data :: struct {
    button: int, // 0 = left, 1 = right
    item:   int, // id of the chosen Tray_Item
}

// "wheel"
Wheel_Data :: struct {
    x:       f32,
    y:       f32, // cursor position
    delta_x: f32, // logical pixels; positive points up/left
    delta_y: f32,
    mods:    Mods,
}

Scroll_Data :: struct {
    x: f32,
    y: f32,
}

Window_Resize_Data :: struct {
    width:  int,
    height: int,
    scale:  f32,
}

// "dragstart", "drag", "dragend" on the dragged element
// "dragenter", "dragover", "dragleave", "drop" where it is over
// drop only happen where "dragover" call prevent_default
Drag_Data :: struct {
    x:             f32,
    y:             f32,
    mods:          Mods,
    data_transfer: ^Data_Transfer,
}

// "animationstart", "animationiteration", "animationend", "animationcancel"
Animation_Data :: struct {
    animation_name: string, // empty for an animation played from Odin
    elapsed_time:   f32,    // seconds the animation had run, delay not counted
}

// an event is the signal it travel on plus what it carry, a listener build one from the signal
Key_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Key_Data,
}

Text_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Text_Data,
}

Mouse_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Mouse_Data,
}

Tray_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Tray_Data,
}

Wheel_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Wheel_Data,
}

Scroll_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Scroll_Data,
}

Window_Resize_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Window_Resize_Data,
}

Drag_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Drag_Data,
}

Animation_Event :: struct {
    using base:    ^Event_Signal,
    using payload: ^Animation_Data,
}
