
[unix]
set shell := ['sh', '-cu']

[windows]
set shell := ["powershell.exe", "-c"]

prepare:
    yarn prepare

[windows]
tracy:
    Start-Process ./libc/odin-tracy/server/tracy-profiler.exe

[unix]
tracy:
    tracy-profiler &

run-tracy:
    odin run . -collection:src=./src -define:TRACY_ENABLE=true -define:TRACY_AUTO=true -use-single-module -o:minimal -debug

main:
    odin run . -collection:src=./src

can:
    odin check tests -collection:src=./src -no-entry-point
    odin check tests -target:js_wasm32 -collection:src=./src -no-entry-point

web:
    npx serve web/
