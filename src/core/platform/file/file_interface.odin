package file

// per OS hook that read and forget the files the user gave the app
@(private)
File_Interface :: struct #all_or_none {
    read:    proc(entry: File_Entry, offset, length: i64, callback: Read_Callback, user: rawptr),
    release: proc(entry: File_Entry),
}
