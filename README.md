# Banana

Me try to build UI runtime. Some what of a stupid man myself.

Im writing this project like a noob pls forgive me.

Banana is a framework that aim to make things easier for create high-level ui with low-memory usage app; there is no JavaScript engine and no browser inside it.

### Built with banana

<img  width="600px" src="./resources/catch.webp" alt="demo"/>

<img  width="300px" src="https://raw.githubusercontent.com/boon4681/banana/refs/heads/main/resources/preview.png" alt="demo"/>

banana compiler (still in an internal use) emit weird odin cuz odin doesn't have closures, every procedure has isolated stack frames make it hard to passing variables around.
So banana emit odin with Context object and passing it around to every function that needs to access variables.

Banana aim to having all platform its support to have the render same output, low memory footprints (NOTE: if you use window and see 100MB of ram usage that is normal for this os)

### NOTE:

I dont have mac and my laptop is kinda full so i haven't test linux either.

### Goal

Banana doesn't try to replace odin, its just a language to write together. UI is hard and when you do a lot of context and state, its kinda annoy to work with.

### Why not Clay lib?

First when i start this project i didn't know clay existed, im too disconnected from the world. Also after see its api, i think my head like to wrap around what i do in js more than imgui or microui api-style.

### License

MIT
