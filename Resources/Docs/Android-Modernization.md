# Android Modernization

This is a record of how the Android port was moved from NDK r20 / Android 4.1 to
NDK r29 / targetSdk 35 (November 2026), and what is still open. The build
instructions are in [Compilation.md](Compilation.md#android).

## Result

Verified on an Android 15 (API 35) emulator:

- x86_64 runs natively and arm64-v8a runs under ARM translation.
- First-run permission flow: launcher screen → "All files access" settings → engine starts.
- Engine startup: GLES2 renderer, all shaders compile, `*define` section completes.
- The game file verification screen, the opening movie with libass subtitles,
  the title menu, episode select and in-game choice menus, and story text with
  backgrounds all work, as does touch input.
- Home → background → return: the same process resumes and the GL context is
  rebound to the new surface. This includes backgrounding during start-up
  (0.5–3 s after launch), which used to die with `copyGPUImage has null target`.
- Back acts as a right click (skips the opening movie) and doesn't close the
  app, also after a background/foreground cycle.
- Going to the background saves settings, global variables and read flags.
- `onDestroy` (forced with an overlay toggle, which recreates the activity) and
  the in-game Exit both save and end with "exited cleanly (0)". Font size and
  display size changes don't recreate the activity.
- Audio track is active in AudioFlinger. It isn't audible in the headless emulator.
- The engine writes to `SaveData/`.

## What changed

### Toolchain (`Scripts/ndktoolchain.sh`, `configure`, `Dependencies/build.sh`)

NDK r22 removed `make_standalone_toolchain.py`, and r24 removed GNU binutils.
Rather than teach configure and every pkgbuild about `--target`, the script
generates a *shim* toolchain per ABI in `DerivedData/ndk/toolchain-<arch>/`:

- `bin/<triple>-clang`, `bin/clang`, etc. are wrappers that run the NDK clang
  with `--target=<clang-triple>24`.
- `bin/<triple>-ar`, `-ranlib`, `-strip`, etc. call `llvm-*`.
- The `triple`/`version` files work as before, so configure and onscrlib
  are unchanged apart from x86_64 detection.

The NDK is taken from `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT` or
`$ANDROID_HOME/ndk/29.0.14206865`. Otherwise the script downloads it, verified
by sha1, the only checksum Google publishes.

The C wrapper demotes `implicit-function-declaration`, `implicit-int`,
`int-conversion` and `incompatible-function-pointer-types` back to warnings, and
the C++ wrapper adds `-Wno-register`. Clang 16+ made these errors, which breaks
the feature detection in old autotools configure scripts and old C++ code (smpeg2).

Other changes:

- **x86_64** added. configure now matches `*droid*x86_64*` before `*droid*86*`,
  which used to classify x86_64 as i386, and `getTargetCPU` returns `x86_64`.
  The default arch is now arm64.
- **API 24** minimum on all ABIs. The r29 floor is 21; 24 gives full
  `_FILE_OFFSET_BITS=64` on 32-bit ABIs.
- **libunwind** (an old AOSP fork cloned from git) is no longer built for droid.
  It was only used by the DEBUG/PROFILE-only `DroidProfile.cpp`, which already
  falls back when the header is missing.
- **`-Wl,-Bsymbolic`** when linking `libmain.so`. ld.lld refuses ffmpeg's
  aarch64 NEON asm (`R_AARCH64_ADR_PREL_PG_HI21 … recompile with -fPIC`) unless
  symbols bind locally.

### Dependencies (`Dependencies/pkgs`, `Dependencies/patches`)

| Package | Problem with NDK r29 | Fix (droid only) |
|---|---|---|
| HarfBuzz 2.5.2 | `#pragma GCC diagnostic error` turns new warnings into errors | `-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR` (same as the WASM port) |
| SDL2 2.0.9 | `ALooper_pollAll` marked unavailable | `SDL2-droid-looper-pollonce.patch` (upstream SDL made the same change) |
| SDL2 2.0.9 | `-Werror=declaration-after-statement` trips on its own Android code | strip the flag from the generated Makefile |
| smpeg2 | `register` is an error in C++17 (clang's default) | `-Wno-register` in the clang++ shim |

Versions are unchanged; every pin still builds.

### Java layer (`Resources/Droid/src`)

It is still SDL 2.0.9's `org.libsdl.app`, with these fixes backported from later SDL2:

- **Lifecycle**: with `mHasMultiWindow` (API 24+), the native thread pauses in
  `onStop` and resumes in `onStart`, and focus loss no longer pauses (a straight
  SDL 2.0.10+ backport). This alone does **not** fix the GL crash below. It
  only makes pauses rarer.
- **Backgrounding and the GL context** (engine, `Event.cpp`): SDL 2.0.9 pauses an
  Android app by blocking the thread that pumps SDL events. In this engine that is
  the async event queue thread (`EventQueueInstruction`), not the main thread.
  The main thread handled `SDL_APP_WILLENTERBACKGROUND` by releasing its GL
  context (`WindowController::setActiveState(false)`; onscrlib's
  `SDL2-droid-noglctx-handle.patch` disables SDL's own backup/restore). It then
  carried on running the script, and the next GPU call that needed a target died
  with `copyGPUImage has null target`. On droid the main thread now saves
  (`saveAll()`: settings, global variables, read flags) and then waits in
  `waitForForeground()` until `SDL_APP_DIDENTERFOREGROUND` (rebinds the context)
  or `SDL_QUIT` arrives.
- **Back**: raising targetSdk from 16 left no view focused after SDL 2.0.9
  hides its text-edit view, so Back skipped `SDLSurface.onKey`, reached
  `onBackPressed()` and finished the activity. The fix is the later-SDL
  backport, `mSurface.requestFocus()` after hiding the text edit. Back then
  reaches the engine as `SDL_SCANCODE_AC_BACK`, which the engine maps to Escape
  (right click: menu, cancel, close info screens). `SDLSurface.onKey` delivers
  Back on release and drops cancelled presses, as Android's own Back handling
  does. `onBackPressed()` is SDL's default again. The manifest sets
  `enableOnBackInvokedCallback="false"` so Back keeps arriving as a key event
  after a future targetSdk 36 bump.
- **Quit deadlock**: `onDestroy` sends `SDL_QUIT` and joins the SDL thread. The
  engine answered `SDL_QUIT` with `endCommand()`, which on mobile first shows a
  "The game will close now..." message box. On Android that box is created on
  the UI thread, which is blocked in `join()`: a deadlock (black screen, audio
  still playing), and the settings and read flags written on exit were lost.
  `SDL_QUIT` now goes to `systemQuit()`, which on droid quits without the box.
  `join()` is unbounded again, as in upstream SDL.
- **Process exit**: `ctrl.quit()` used `std::exit()` from the SDL thread. That
  also runs the static destructors of Android's own libraries while their
  threads (hwui, SDL audio) are still running, and the process aborted with
  `pthread_mutex_lock called on a destroyed mutex` after saving. On droid it now
  runs `ctrl.deinit()` (what the atexit handler did), flushes stdio and calls
  `_exit()`.
- **Back from `adb shell input keyevent`** has `SOURCE_UNKNOWN`, which SDL 2.0.9
  ignored. Later SDL2's fallback to the device's sources is backported.
- **Configuration changes**: `ONSActivity` also handles `density`, `fontScale`
  and `fontWeightAdjustment`. Changing display size, font size or bold text
  used to recreate the activity, and SDL 2.0.9 can't restart in the same
  process.
- **`HIDDeviceManager`**: receivers registered with `RECEIVER_EXPORTED` on API 33+
  (targetSdk 34+ throws without it, and this runs in `SDLActivity.onCreate`).
  The USB permission `PendingIntent` is `FLAG_MUTABLE` with an explicit package
  (required since API 31 and API 34).
- **`ONSLauncherActivity`** (new): a launcher screen that gets storage access
  ("All files access" on 11+, the runtime permission on 6–10), creates
  `/sdcard/ONScripter-RU/`, tells the user where to copy the game if the folder
  is empty, then starts `ONSActivity`.
- **Hold-to-skip button** (`ONSActivity`, new): a translucent ⏩ view in the
  top-right corner, added to SDL's layout above the surface. Holding it sends
  `KEYCODE_CTRL_LEFT` down/up through `onNativeKeyDown`/`onNativeKeyUp`, so the
  engine sees an ordinary held Ctrl and needs no changes. It eats its own
  touches, so they never reach the game as clicks. It also sends Ctrl up on
  `onPause` and on focus loss, so Ctrl can't get stuck.

### Manifest and packaging

- `AndroidManifest.xml`: `exported` flags, `MANAGE_EXTERNAL_STORAGE`, and legacy
  storage permissions capped with `maxSdkVersion`. `extractNativeLibs="true"`,
  because SDL 2.0.9 `dlopen`s `libmain.so` by path from `nativeLibraryDir`.
  minSdk, targetSdk and version are passed by the build script.
- `Scripts/apkbuild.tool` was rewritten: aapt2 → javac (`-source/-target 8`) →
  d8 → `zipalign -P 16` → apksigner (v2+v3). The checked-in prebuilt
  `classes.dex`/`resources.arsc` (built from the old sources for targetSdk 16)
  were deleted. Java is always compiled from source.
- `make apk[all] APKFLAGS=--release` / `quickdroid.tool --release` produce a
  non-debuggable apk. `DROID_ARCHS` selects ABIs for `quickdroid.tool`. Note
  that `make apkall` packs *every* `DerivedData/Droid-*/onscripter-ru` it finds,
  including stale ones from earlier builds. For a single-ABI release, run
  `Scripts/apkbuild.tool DerivedData/Droid-<arch> --release` instead.

## Notes and gotchas

- **Use `--release-build` for retail games.** Only `PUBLIC_RELEASE` builds load
  compiled `.file` scripts. Develop builds look for `0.txt` and fail with "No
  compatible game script found".
- **Umineko's file verification** compares the files against `game.hash`. A
  truncated or missing file (for example from an interrupted `adb push`) shows
  up there, so check file sizes after copying. Copying a PC global save
  (`gloval.sav`, `envdata`) into `SaveData/<game id>/` carries over progress and
  settings.
- **Hardware video decoding** (MediaCodec) is still opt-in on droid
  (`hwdecoder=on`); software H.264 is the default and plays the opening movie.
- **SwiftShader emulator**: the `EGL_BAD_DISPLAY` line at renderer start-up is
  harmless.

## Still open

- **Physical device** (Samsung S23 Ultra, Android 17 / API 37, arm64): the
  engine starts, GLES2 and audio initialise, and the game file verification
  passes on the full 12 GB install. That screen only closes on a right click,
  so a plain tap appears to hang; a two-finger tap or Back continues (Back
  verified: same process, straight to the title menu). Saves are written to
  `SaveData/`. The lifecycle fixes are verified there too: backgrounding during
  start-up (0.7–4 s), Back as right click (closes Config), saving on going to
  the background (the files are written about 0.6 s before a swipe from Recents
  kills the process), and the in-game Exit ends without a crash. Still open: the verification screen keeps showing "Verifying
  files…" after the check has finished, until the next touch (the redraw seems
  to wait for an input event).
- **Input devices opened as joysticks**: SDL opens the accelerometer and
  Bluetooth HID devices (e.g. a smart band's media controls) as joysticks.
  This is harmless so far.
- **SDL2 2.0.9 → 2.30.x**: not needed to run. It would retire the Java backports
  but ripples into SDL2_gpu/SDL2_mixer/SDL2_image and the engine's SDL patches.
- **Scoped storage / SAF** instead of `MANAGE_EXTERNAL_STORAGE`: needed only for
  Play Store distribution. The engine's file layer (`FileIO`) assumes POSIX paths,
  so app-specific external storage (`Android/data/<pkg>/files`) is the cheaper
  alternative to SAF.
- **Gradle**: not needed. The hand-rolled pipeline uses only SDK build-tools.
