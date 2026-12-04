package platform

import "src:core/events"
import "src:core/platform/file"

File_Dialog_Mode :: enum {
    Open,
    Open_Folder,
    Save,
}

File_Filter :: struct {
    name:       string,
    extensions: []string,
}

File_Dialog_Options :: struct {
    mode:      File_Dialog_Mode,
    title:     string,
    multiple:  bool,
    filters:   []File_Filter,
    folder:    string,
    file_name: string,
}

Dialog_File :: file.File

// files are yours, file_release each one when you are done, the slice itself die after the callback
File_Dialog_Callback :: proc(w: ^Window, files: []Dialog_File, user: rawptr)

File_Dialog_Interface :: struct {
    file_dialog: proc(w: ^Window, opts: File_Dialog_Options, callback: File_Dialog_Callback, user: rawptr = nil)
}
