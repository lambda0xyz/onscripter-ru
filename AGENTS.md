# AGENTS.md

Guidance for AI agents working in the ONScripter-RU repository.

## What this project is

ONScripter-RU is a heavily-modified C++ visual novel engine — a fork of
ONScripter (ONS) created to power the [Umineko Project](https://umineko-project.org)
port of *Umineko no Naku Koro ni*. It is NOT a clean general-purpose engine: it
contains many hacks specific to that game, has little API documentation, and
diverges significantly from upstream ONScripter.

- Language: C++ (C++14-era), ~49k lines across `Engine/` and `Support/`.
- Built on SDL2 (+ SDL2_gpu, SDL2_image, SDL2_mixer), ffmpeg, Lua, FreeType,
  HarfBuzz, FriBidi, libass, libepoxy. Renders with OpenGL / OpenGL ES 2/3.
- Active development effectively ended ~2021. Treat it as a legacy codebase.

## Repository layout

| Path | Purpose |
|------|---------|
| `Engine/Core/` | Engine entry/loop, script command dispatch (`ONScripter.cpp`, `Parser*`, `Command*`, `Effect*`, `Image`, `Sound`, `Text`) |
| `Engine/Components/` | Subsystems: fonts, glyph atlas, dialogue, text window, async, joystick |
| `Engine/Graphics/` | GPU abstraction + GL2 / GLES2 / GLES3 backends, PNG, pools |
| `Engine/Handlers/` | `Script` (NScripter script) and `LUA` integration |
| `Engine/Layers/`, `Engine/Entities/`, `Engine/Readers/`, `Engine/Media/` | Render layers, scene entities, archive readers (NSA/SAR), audio/video/subtitle decode |
| `Support/` | Platform glue: `FileIO`, `DirPaths`, `Unicode`, `Cache`, plus `Apple/` (Cocoa/UIKit `.mm`) and `Droid/` (Android HID, profile) |
| `External/` | Vendored small libs / helpers (slre, LRUCache, exception handler) |
| `Dependencies/` | **onscrlib** — builds ALL third-party libs from source (see below) |
| `Resources/` | Assets, shaders, plus per-platform packaging (`Droid/`, `Windows/`, `Bundle/`) |
| `Scripts/` | Build/packaging tools (`*.tool`, `*.sh`) including NDK + APK tooling |
| `ONScripter.xcodeproj/` | Xcode project (macOS/iOS only) |

Entry point: `Engine/Core/Loader.cpp` (`int main` / `SDL_main`).

## Build system (important — it is bespoke)

There is **no CMake for the engine itself** (CMakeLists exists only for the
MSYS2/Windows path). The engine uses a hand-written `./configure` shell script
that generates a `Makefile`, then `make`.

```
./configure            # add --release-build --strip-binary for release
make -j8               # add DEBUG=1 for a debug build
```

Build stacks: **Xcode** (macOS/iOS) and **configure & make** (everything else).
All third-party dependencies are compiled from source by **onscrlib**
(`Dependencies/`), driven by per-library `*.pkgbuild` files in
`Dependencies/pkgs/`. Versions are pinned to tarballs (with SHA-256 hashes)
hosted in the `umineko-project/onscripter-deps` repo. Key pins:
SDL2 **2.0.9**, ffmpeg **3.3.9**.

Full per-platform instructions live in
[Resources/Docs/Compilation.md](Resources/Docs/Compilation.md). Read it before
touching the build.

## Android port — status

**Modernized (branch `android-modern`).** It runs on Android 15 (emulator,
x86_64 natively and arm64 under translation). It goes from launch through the
opening movie, the title menu and gameplay, and survives background/foreground.
Full how-to: [Resources/Docs/Compilation.md](Resources/Docs/Compilation.md)
(Android section). What changed and why:
[Resources/Docs/Android-Modernization.md](Resources/Docs/Android-Modernization.md).

Load-bearing facts:

- **Build host**: Linux or macOS (on Windows, WSL Ubuntu). Requires JDK 17+ and the
  Android SDK (`ndk;29.0.14206865`, `build-tools;36.1.0`, `platforms;android-36`)
  via `ANDROID_HOME`.
- **Toolchain**: `Scripts/ndktoolchain.sh` generates *shim* toolchains
  (`DerivedData/ndk/toolchain-<arch>/bin/<triple>-clang` etc.) that call the NDK's
  clang with `--target=<triple>24` and the `llvm-*` tools. configure and onscrlib
  still see the old standalone-toolchain layout (`triple`/`version` files). The
  clang wrappers demote errors that old autotools-era code hits on clang 16+
  (implicit declarations, `register`).
- **API levels / ABIs**: minSdk 24, targetSdk 35. ABIs arm64-v8a (default),
  x86_64, armeabi-v7a, x86.
- **Retail games need `--release-build`**: only `PUBLIC_RELEASE` builds load the
  compiled `.file` scripts; develop builds look for `0.txt`.
- **Java/SDL layer**: `Resources/Droid/src/` is SDL **2.0.9**'s `org.libsdl.app`
  with backports from later SDL2:
  - pausing happens in `onStop`/`onStart` on API 24+, and focus loss doesn't pause.
    This only makes pauses rarer. It is not what keeps the GL context safe (see
    the engine bullet below).
  - `RECEIVER_EXPORTED` receivers and a mutable, explicit PendingIntent for USB.
  - after hiding the text-edit view, focus goes back to `SDLSurface`
    (`mSurface.requestFocus()`), and key events with `SOURCE_UNKNOWN` take their
    device's sources. Without the first, the targetSdk bump left no view focused
    and Back finished the activity. Back reaches the engine as
    `SDL_SCANCODE_AC_BACK`, on release only, and cancelled presses are dropped.
    `onBackPressed()` is SDL's default. On touch, a two-finger tap is also a right
    click, and Umineko's verification screen only closes on a right click.
  - `onDestroy` joins the SDL thread with no timeout, as upstream does.

  Engine side (all `#ifdef DROID`):
  - SDL pauses by blocking the thread that pumps events, and here that is the
    async event-queue thread, not the main thread. So on
    `SDL_APP_WILLENTERBACKGROUND` the main thread calls `saveAll()` and parks in
    `waitForForeground()` until foreground (context rebound) or `SDL_QUIT`.
    Before this, it kept running the script without a GL context and died with
    `copyGPUImage has null target`.
  - `SDL_QUIT` goes to `systemQuit()`, which skips `endCommand`'s "The game will
    close now..." box. That box needs the UI thread, which is blocked in
    `onDestroy`'s `join()`, so showing it deadlocked.
  - `AC_BACK` is mapped to Escape (right click) in the key translation.
  - `ctrl.quit()` runs `ctrl.deinit()` and `_exit()`s instead of `exit()`.
    `exit()` ran Android's library destructors under live hwui/audio threads and
    aborted ("pthread_mutex_lock called on a destroyed mutex").

  `ONSActivity` adds a translucent hold-to-skip button (top right) over the SDL
  surface. Holding it sends Left Ctrl down, and releasing it sends Ctrl up. It
  also releases Ctrl on pause and on focus loss, so Ctrl can't get stuck.

  `ONSLauncherActivity` gets "All files access" before starting `ONSActivity`.
  The Java code is compiled from source on every apk build; there is no
  checked-in `classes.dex` any more.
- **Packaging**: still no Gradle. `Scripts/apkbuild.tool` runs aapt2 → javac →
  d8 → `zipalign -P 16` → apksigner. `make apk` / `make apkall [APKFLAGS=--release]`
  and `Scripts/quickdroid.tool` wrap it.
- **Storage**: game data and saves live in `/sdcard/ONScripter-RU/`
  (`FileIO::getLaunchDir` via `$EXTERNAL_STORAGE`). This needs
  `MANAGE_EXTERNAL_STORAGE`, which is fine for sideloading but would be a Play
  Store policy problem.
- **Linking**: `-Wl,-Bsymbolic` is required. Without it, ld.lld rejects ffmpeg's
  NEON asm relocations in `libmain.so`.
- **SDL 2.0.9 patches for NDK r27+**: `SDL2-droid-looper-pollonce.patch`
  (`ALooper_pollAll` removed), and `-Werror=declaration-after-statement` stripped.
  HarfBuzz builds with `-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR` on droid.

Not done: SDL2 2.0.9 → 2.30.x, Gradle, scoped storage / SAF instead of
all-files access. None is needed to run.

CI: `.travis.yml` has an "Android build" job invoking `quickdroid.tool`
(Travis is dead; treat as reference only).

## Sibling reference repos (local, very useful)

Two related local repos document and solve problems we will hit again. Read them
before reinventing solutions:

- **`C:\Lambda\Projects\onscripter-ru-wasm`** — VictoriqueMoe's Emscripten/WebAssembly
  fork of *this* engine. Its `README.md` lists exactly which 18 source files needed
  platform changes and why, all gated behind `#ifdef __EMSCRIPTEN__`. The
  per-file map (FileIO, Media/Controller, Layers/Subtitle, Components/Async,
  Graphics/GPU+GLES2, Core/Event, etc.) is the best available guide to *where*
  platform-specific seams live in the engine.
- **`C:\Lambda\Projects\umineko_web_asm`** — the WASM application/build harness
  (`README.md` + `TODO.md`). Deep write-up of the dependency build chain,
  graphics/audio pipelines, asset layout, and save persistence.

Lessons that transfer directly to Android modernization:

- **Gating discipline**: keep every platform change behind a single macro so other
  platforms stay green. The WASM fork uses `#ifdef __EMSCRIPTEN__`; Android uses
  the existing `-DDROID`. Do not scatter unguarded changes.
- **Newer-toolchain compile errors are expected**: bumping the NDK brings a much
  newer Clang. The WASM port (Emscripten 3.1.51 → 5.0.2) had to add
  `-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR` because HarfBuzz's
  `#pragma GCC diagnostic error` turned new warnings into hard errors. Expect the
  same class of breakage across onscrlib deps and reuse these fixes.
- **Known-good dependency versions** (compiled against this engine with a modern
  Clang): FFmpeg 3.3.9, libass 0.14.0, HarfBuzz 2.5.2, FriBidi 1.0.5,
  libwebp 1.6.0. Useful sanity check when bumping onscrlib pins.
- **Graphics**: the engine's SDL2_gpu **GLES2** backend already works over WebGL,
  so the GLES2/GLES3 paths are exercised — favourable for Android's native GLES.
- **Not transferable**: the WASM single-threaded rewrite (`pumpSynchronous()`,
  stripped `SDL_CreateThread`, ASYNCIFY). Android has native pthreads — keep the
  engine's existing multithreaded video/subtitle/async pipeline.

### Fork decision (settled) — base Android work *here*, not on the WASM fork

Git history is decisive: the WASM repo's merge-base with this repo **is this
repo's HEAD** (`360b733`). The WASM fork = this exact tree + ~88 browser-only
commits, and it **never touches the Android scaffolding** (NDK scripts, `Droid/`
Java/SDL layer, `apkbuild` are byte-identical). So it offers no Android head
start, and its biggest changes are in the subsystems most hostile to Android
(threading torn out, I/O rewired to HTTP, IDBFS saves, WebGL context quirks).

→ **Branch from this repo; treat `onscripter-ru-wasm` as read-only reference.**
Because they share history you can inspect any seam with
`git -C ../onscripter-ru-wasm diff 360b733 HEAD -- <file>`.

**There are no cherry-pickable Android wins in the WASM fork** — verified by
reading its small non-pipeline diffs. `Compatibility.hpp`, `embed.c`, and
`FileDefs.hpp` are just `__EMSCRIPTEN__` gating (irrelevant — `DROID` is already
handled in each). `External/LRUCache.hpp` changes `throw 0;` → `return ItemType{};`
on a cache miss — that's an Emscripten no-exceptions workaround, **not** a fix;
adopting it on Android would silently change miss semantics. Don't.

## Conventions

- Formatting is enforced by `_clang-format` at the repo root — run it on changed
  C/C++ files. **Tabs for indentation** (the docs repeatedly call this out).
- Platform code is gated by macros: `-DDROID` for Android, plus Apple/Windows
  equivalents. Android-specific C++ lives in `Support/Droid/`.
- Logging on Android uses tags `ONScripter-RU` and `SDL`
  (`adb logcat | grep -E '(ONScripter-RU|SDL)'`).

## Working agreements for agents

- This is a Windows dev machine; the Windows port builds and runs fine. The
  Android build path is untested here and pulls a large NDK on `configure`.
- Prefer minimal, surgical changes that match surrounding (legacy) style.
- When changing the build or dependency versions, remember the change must hold
  across all platforms sharing onscrlib — don't break macOS/iOS/Windows/Linux
  while fixing Android.
- Don't commit or push unless asked.
