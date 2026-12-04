package events

import "src:core/platform/file"

// Drag data model

Drop_Effect :: enum {
    None,
    Copy,
    Move,
    Link,
}

// what the source of a drag let the drop do
Effect_Allowed :: enum {
    All,
    None,
    Copy,
    Move,
    Link,
    Copy_Move,
    Copy_Link,
    Link_Move,
}

Drag_Item_Kind :: enum {
    File,
    String,
}

// one thing being dragged, known before the drop
Drag_Item :: struct {
    kind: Drag_Item_Kind,
    type: string, // mime type, empty when unknown
}

Drag_Entry :: struct {
    type:  string,
    value: string,
}

// what follows the cursor, node nil means the dragged element itself
Drag_Image :: struct {
    node: rawptr, // ^Node
    x:    f32,
    y:    f32, // where the cursor hold it
    set:  bool,
}

// what a drag carries and what the drop would do
Data_Transfer :: struct {
    types:          []string, // "Files" for files, the set_data types for an element
    items:          []Drag_Item,
    files:          []file.File,         // empty until "drop"
    drop_effect:    Drop_Effect,         // set it in "dragover", "dragend" tell what happened
    effect_allowed: Effect_Allowed,      // set it in "dragstart"
    data:           ^[dynamic]Drag_Entry, // nil for files from outside
    // only "dragstart" may write and only "drop" may read
    writable:       bool,
    readable:       bool,
    drag_image:     Drag_Image,

    set_data:       proc(self: ^Data_Transfer, type, value: string),
    get_data:       proc(self: ^Data_Transfer, type: string) -> string,
    clear_data:     proc(self: ^Data_Transfer),
    set_drag_image: proc(self: ^Data_Transfer, node: rawptr, x, y: f32),
}
