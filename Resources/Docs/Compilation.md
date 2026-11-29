ONScripter-RU Compilation
=========================

This document does not cover all the compilation steps for every platform, but tries to provide a general idea to give one the right direction on the minimal recommended platform versions as follows:

- macOS 10.6 (i386 SSE3, x86_64)
- macOS 10.7 (x86_64h)
- iOS 8.0 (armv7, armv7s, aarch64)
- Debian Linux 9 (x86_64)
- Ubuntu Linux 18.04 (x86_64)
- Windows XP SP3 (i686 SSE3)
- Android 7.0 (aarch64, x86_64, armv7, i386)

Build stacks use a shared dependency compilation system called **onscrlib** (see `Dependencies` folder for more details). The supported build stacks are as follows:

- Xcode (macOS and iOS support)
- configure & make (everything else)

A generic way to compile the project for the host is as follows:

```
cd /path/to/onscripter
./configure # Add --release-build --strip-binary for release builds
make -j8    # Add DEBUG=1 for debugging
```

#### macOS and iOS

[Xcode](https://developer.apple.com/xcode/) is a requirement regardless of the compilation method. Xcode 9.2 or 9.4 is a recommended choice, Xcode 10 is **NOT** recommended, as you may not be able to target 32-bit 10.6, and its new build system may not be optimised for ONScripter-RU needs. It is suggested to use [MacPorts](https://www.macports.org), as it is supported by Apple and can provide the necessary tools at easy cost.

1. Install the dependencies required to build onscrlib.
```
sudo port install automake autoconf yasm pkgconfig gmake cmake
```
2. Install custom clang compiler if you plan to target 10.6.  
At least Clang 5.0 is required, any newer should work too. You can use the one from MacPorts by running:
```
sudo port install llvm-7.0 clang-7.0 cctools +xcode ld64 +ld64_xcode
```
To enable external clang support in Xcode perform the following steps:
    1. Recursively create ~/Library/Application Support/Developer/Shared/Xcode/Plug-Ins directory.
    2. Copy a provided xcplugin to it.
    3. Add your Xcode DVTPlugInCompatibilityUUID to the plugin:
```
XCODEUUID=$(defaults read /Applications/Xcode.app/Contents/Info DVTPlugInCompatibilityUUID)
defaults write ~/Library/Application\ Support/Developer/Shared/Xcode/Plug-Ins/Clang\ MacPorts.xcplugin/Contents/Info.plist DVTPlugInCompatibilityUUIDs -array-add $XCODEUUID
```
    4. Patch `/opt/local/libexec/llvm-7.0/include/c++/v1/__config` to fix libcxxabi compilation by replacing:
```
	#define _LIBCPP_AVAILABILITY_TYPEINFO_VTABLE                                   \
	  __attribute__((availability(macosx,strict,introduced=10.9)))                 \
	  __attribute__((availability(ios,strict,introduced=7.0)))
```
with:
```
	#define _LIBCPP_AVAILABILITY_TYPEINFO_VTABLE                                   \
	  __attribute__((availability(macosx,strict,introduced=10.6)))                 \
	  __attribute__((availability(ios,strict,introduced=7.0)))
```
3. Run Xcode and select the project of your choice:
    - `onscripter-ru-osx64h` for native compilation for macOS 10.7+
    - `onscripter-ru-ios` for native compilation for iOS 8.0+
    - `onscripter-ru-osx64` for custom compilation for macOS 10.6+ x86_64
    - `onscripter-ru-osx32` for custom compilation for macOS 10.6+ i386
    - `onscripter-ru-osx` to create an aggregated FAT binary with all osx targets
4. Set the compiler to `Clang MacPorts` and update `Clang compiler path` if you use custom compilation targets in project settings.
5. Set custom working directory in `Edit Scheme` → `Options`.
6. Set build configuration (`Release` or `Debug`) in `Edit Scheme` → `Options`.
7. Build and debug.


**NOTES**:

- It is recommended to use project-relative path to DerivedData in Xcode preferences, as some build scripts assume it by default.
- You can obviously attempt to use command line compilation. Follow Linux recommendations after installing the dependencies. This is not a supported option and has limitations with Cocoa integration.
- `onscripter-ru-osx64h` has AVX 2 extensions turned on, make sure to turn them off if your CPU is older than Haswell.
- For iOS ipa generation use `Scripts/ipabuild.tool` after compiling the app in Xcode.

#### Cross-compiling for Windows

Cross compiling is the easiest way to get Windows binaries.

1. Install the MinGW-W64 dependencies for i686. On macOS this could be done with a MacPorts command:
```
sudo port install i686-w64-mingw32-binutils i686-w64-mingw32-crt i686-w64-mingw32-gcc i686-w64-mingw32-headers
```
2. Run the necessary commands:
```
cd /path/to/onscripter
export CC=i686-w64-mingw32-gcc
export CXX=i686-w64-mingw32-g++
export LD=i686-w64-mingw32-ld
export AR=i686-w64-mingw32-ar
export RANLIB=i686-w64-mingw32-ranlib
export AS=i686-w64-mingw32-as
chmod a+x configure
./configure --cross=i686-w64-mingw32
make
```

#### Host-compiling Windows

Windows compilation is normally the most difficult one due to Linux build tools ported not ideally to a Microsoft system.

You will need these tools:

* [MSYS2](https://msys2.github.io/) (pick an installer file according to your system architecture)
* [CLion](https://www.jetbrains.com/clion/) or [CodeLite](http://codelite.org/) for a more convenient debugging interface (optional)

1. Install MSYS2 to `C:\msys64` (installing to other locations and using CLion require one to change `MSYS_PATH` in CMakeLists.txt).
2. Update MSYS2 core (always use `mingw32.exe`):
```
pacman -Syu
```
3. Close MSYS2 at that point and run the following command after reopening it:
```
pacman -Syu
```
4. Repeat the previous action until you are fully updated.
5. Install the required packages via pacman:
```
pacman -S base-devel git mercurial subversion unzip yasm mingw-w64-i686-toolchain mingw-w64-i686-cmake python
```
6. Optionally install these packages:
```
pacman -S mingw-w64-i686-codelite-git mingw-w64-i686-gcc-debug mingw-w64-i686-clang
```
7. Proceed using the generic method of compilation at the beginning of these instructions. Provide `--prefer-clang` configure argument if using Clang.

**NOTES**:

- GDB may find no source in your executable, `make DEBUG=1` is needed to build a debug binary.
- If you need to build a shared SDL2 library, after you change `--disable-shared` to `--disable-static` you may get an error on compilation step with `SDL_window_main.o` not found. To fix that you are in need to go to SDL2 sources and copy the contents of build/.libs to build (perhaps one more time after next step). Then manually run `make` and `make install`. To mark the package as built run `touch onscrlib/onscrlib/.pkgs/SDL2`.
- Latest gdb versions from MSYS2 distribution do not always work properly in Codelite. A slightly older mingw build may be more stable (try [gdb2014-05-23.zip](https://sourceforge.net/projects/gdbmingw/files/)).
- You may run into issues if you forget to start MSYS2 via `mingw32.exe`.
- You must remember that MSYS2 uses linux-style slashes for paths. This means a path `C:\Directory\AnotherDir` should be written as `/c/Directory/AnotherDir` in MSYS2.
- First compilation must be performed outside of CLion due to several incompatibilities.
- Using `make -j4` or similar is prohibited for the first compilation and is not recommended when building with gcc due to MinGW issues.

**Using CLion**:

As an alternative to Codelite you may use CLion IDE created by JetBrains. Copy the onscripter/.idea folder inside your onscripter directory with configured target and open the project from CLion IDE. Most of the actions can be found by pressing Ctrl+Shift+A combination and typing them. A short problem list includes:

- Uneasy navigation (Use favourites window with project viewer in file structure mode)
- Slow step-by-step debugging (decrease Value tooltip display in Debug settings)
- Missing class variables when debugging (disable Hide out-of-scope variables option)
- Annoying typo finds (disable spelling correction in settings)
- No line numbers ("Editor" → "Appearance" → "Enable line numbers")
- Spaces instead of TABs (enable Use TAB character and disable Detect and use existing file indents for editing)

#### Android

Android builds target **Android 7.0+ (API 24)** with **targetSdk 35**, for the `arm64-v8a`, `x86_64`, `armeabi-v7a`, and `x86` ABIs. They are cross-compiled with a modern NDK (r29) on a Linux or macOS host (on Windows use WSL, e.g. Ubuntu 24.04). Building from MSYS2 is not supported.

**Prerequisites**:

- everything necessary to build a hosted engine (`build-essential autoconf automake libtool pkg-config cmake nasm yasm gettext texinfo gperf` on Ubuntu)
- `zip`, `unzip`, `wget` or `curl` command line tools
- JDK 17 or newer (e.g. `openjdk-21-jdk-headless`)
- Android SDK command line tools with these packages:
    ```
    sdkmanager "ndk;29.0.14206865" "build-tools;36.1.0" "platforms;android-36" "platform-tools"
    ```
    `ANDROID_HOME` must point to the SDK. If the NDK cannot be found (`ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT`, or `$ANDROID_HOME/ndk/<rev>`), `Scripts/ndktoolchain.sh` downloads NDK r29 into the build directory.

On WSL, build in the Linux filesystem (not under `/mnt/c`), and run the build with a Linux-only `PATH`. The Windows directories WSL adds to `PATH` contain spaces and Git-for-Windows tools that break old autotools scripts:
```
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
```

**Basic compilation guide**:

This guide is useful for development when targeting a single device with a single architecture:

1. Run configure for your target architecture:
```
./configure --droid-build --droid-arch=arm64 --release-build
```
The target architecture is one of arm64 (default), x86_64, arm, and x86. `--release-build` is required to run retail games that ship a compiled `.file` script; development builds only load plain `0.txt` scripts. All the normal configure options from the beginning of the document apply.
2. Make the engine:
```
make -j8
```
3. Create the apk and grab it from the Droid-package subfolder in the build directory:
```
make apk
```

**Release apk for sharing**:

A development apk is debuggable and signed with the shared debug key. For an apk to give to other people, build a stripped engine and sign a non-debuggable apk with your own key. Keep the same key for later builds, so they install as updates:
```
# once: create a signing key, and keep it (and its password) safe
keytool -genkeypair -keystore ~/.android/release.keystore -storetype PKCS12 \
  -alias release -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=ONScripter-RU"

./configure --droid-build --droid-arch=arm64 --release-build --strip-binary
make clean && make -j8
ONS_KEYSTORE=~/.android/release.keystore ONS_KEYSTORE_PASS=<password> ONS_KEY_ALIAS=release \
  ./Scripts/apkbuild.tool DerivedData/Droid-aarch64 --release
```
The apk is `DerivedData/Droid-aarch64/Droid-package/onscripter-ru.apk`. An apk signed with a different key can't be installed over an older one; uninstall the old app first. The game data and saves in `ONScripter-RU/` are kept.

**Multiple architecture compilation guide**:

To compile for multiple architectures (i.e. create a FAT apk file) for deployment you could either use `./Scripts/quickdroid.tool` tool or run the following commands manually:
```
./configure --droid-build --droid-arch=arm64 --release-build
make
./configure --droid-build --droid-arch=x86_64 --release-build
make
make apkall
```

`./Scripts/quickdroid.tool` accepts the following arguments:
- `--normal` — normal developer build (default)
- `--release` — stripped release build with a non-debuggable apk
- `--debug` — debug build

Set `DROID_ARCHS` to build a subset, e.g. `DROID_ARCHS="arm64 x86_64" ./Scripts/quickdroid.tool --release`.

**How the toolchain and apk are built**:

- `Scripts/ndktoolchain.sh` generates a small wrapper toolchain per architecture in `DerivedData/ndk/toolchain-<arch>/bin` (`<triple>-clang`, `<triple>-ar`, …). Each wrapper calls the NDK's clang with `--target=<triple>24` or the matching `llvm-*` tool. configure and onscrlib use them like the old standalone toolchains.
- `Scripts/apkbuild.tool` compiles the manifest and resources with `aapt2`, the Java sources in `Resources/Droid/src` with `javac` and `d8`, aligns the apk with `zipalign -P 16` (16 KB page devices), and signs it with `apksigner`. Without `ONS_KEYSTORE` it signs with `~/.android/debug.keystore`, which is generated on first use. Pass `--release` (or `make apk APKFLAGS=--release`) for a non-debuggable apk.

**Installing and game data**:

```
adb install -r DerivedData/Droid-package/onscripter-ru.apk
adb push <game folder>/. /sdcard/ONScripter-RU/
```

The engine reads game data and stores saves (`SaveData/`) in `<shared storage>/ONScripter-RU/`. On first start the app asks for the "All files access" permission, which Android 11+ requires to read that folder; Android 6.0–10 asks for the storage permission instead. No root is needed. For very large game folders, `tar -cf - <dir> | adb exec-in "tar -xf - -C /sdcard/ONScripter-RU"` is more reliable than `adb push`. Afterwards, check that file sizes match on both sides.

**Touch controls**: a tap is a left click, and a **two-finger tap or the Back button/gesture is a right click** (Escape), which opens the menu and closes info screens such as the game file verification screen. A two-finger swipe scrolls; three-finger swipes send skip (right), `A` (left), `Tab` (down) and mute (up). Holding the translucent ⏩ button in the top-right corner fast-forwards, the same as holding Ctrl.

**Debugging the binaries**:

The development apk is debuggable, so Android Studio's "Profile or Debug APK" (LLDB) can attach to `libmain.so`; release builds without `--strip-binary` keep their symbols. The logs are generated with ONScripter-RU and SDL tags:
```
adb logcat | grep -E '(ONScripter-RU|SDL|APPLICATION)'
```
`APPLICATION` is the SDL_gpu log tag.

**NOTES**:

- The Java layer in `Resources/Droid/src` is SDL 2.0.9's `org.libsdl.app`, with backported fixes for modern Android (USB/receiver flags, lifecycle), and Back mapped to Escape. `ONSLauncherActivity` handles storage permission before starting the engine.
- Building on macOS hosts should work but is untested; Windows hosts must use WSL.

#### Linux Ubuntu 18.04/Debian 9/SteamOS

1. You will need a number of packages:
```
apt-get install build-essential cmake subversion mercurial git libreadline-dev autoconf yasm libasound-dev libgl1-mesa-dev libegl1-mesa-dev libxrandr-dev pkg-config unzip
```
    1. You may not need mesa GL packages if you use NVIDIA proprietary drivers.
2. Don't forget to set an executive bit for shell files, otherwise it may fail:
```
chmod +x configure Scripts/* Dependencies/build.sh
```
3. Proceed using the generic method of compilation at the beginning of these instructions.

_Unlike macOS (manual architecture specification) and Windows (untested 64-bit binary), the executable architecture on Linux depends on the default compiler architecture. On 32-bit systems 32-bit binaries are normally produced and on 64-bit systems — 64-bit binaries._

#### arm64 Debian

Same as above but you will need to add `--prefer-clang` to the configure script when you proceed using the generic method of compilation at the beginning of these instructions. Not before installing the required clang packages however:

```
apt-get install clang libclang-dev
```

#### Linux OpenSUSE

1. You will need a number of packages (similarly to Debian). Install them with YaST or whatever you like:
```
cmake, autoconf, automake, yasm, mercurial, subversion, git, libtool, gcc-c++, patch, readline-devel, Mesa-libGL-devel, freeglut-devel, glibc-devel-static, alsa-devel
```
2. Don't forget to set an executive bit for shell files, otherwise it may fail:
```
chmod +x configure Scripts/* Dependencies/build.sh
```
3. Proceed using the generic method of compilation at the beginning of these instructions.
