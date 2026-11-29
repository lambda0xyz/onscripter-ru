#!/bin/bash

#
# ndktoolchain.sh
# ONScripter-RU
#
# Droid NDK toolchain setup script.
#
# Modern NDKs (r19+) ship a ready-to-use clang that targets every ABI via
# --target=<triple><api>, and make_standalone_toolchain.py was removed in r22.
# This script locates (or downloads) an NDK and generates a tiny "shim"
# toolchain directory per architecture containing <triple>-clang & co
# wrappers, so configure and onscrlib can keep treating it like the old
# standalone toolchain (bin/<triple>-*, triple and version files).
#
# NDK lookup order: $ANDROID_NDK_HOME, $ANDROID_NDK_ROOT,
# $ANDROID_HOME/ndk/<rev>, $ANDROID_SDK_ROOT/ndk/<rev>, <path>/ndk/<dir>,
# otherwise the pinned NDK is downloaded into <path>/ndk.
#
# Consult LICENSE file for licensing terms and copyright holders.
#

srcdir=$(dirname "$0")
source "$srcdir/../Dependencies/common.sh"

if [ "$#" != "1" ]; then
    error "usage: ./ndktoolchain.sh <path>"
    exit 1
fi

dstdir="$1"
ndkpath="$dstdir/ndk"

ndkver="r29"
ndkrev="29.0.14206865"
# Bump when the generated shim layout changes to force regeneration.
ndkrel="3"
ndkhash="invalid"

# Keep these in sync
ndkarch=(
    "arm"
    "arm64"
    "x86"
    "x86_64"
)
# Binutils-style prefix (used by configure and onscrlib for <triple>-ar etc.)
ndkabi=(
    "arm-linux-androideabi"
    "aarch64-linux-android"
    "i686-linux-android"
    "x86_64-linux-android"
)
# Clang target triple (without api level)
ndktarget=(
    "armv7a-linux-androideabi"
    "aarch64-linux-android"
    "i686-linux-android"
    "x86_64-linux-android"
)
# 21 is the minimum supported by NDK r27+.
# 24 (7.0) is used for full _FILE_OFFSET_BITS=64 support on 32-bit ABIs.
ndkapi=(
    "24"
    "24"
    "24"
    "24"
)
archnum="${#ndkarch[@]}"

ndkgood=true
for ((i=0; $i<$archnum; i++)); do
    arch="${ndkarch[$i]}"
    abi="${ndkabi[$i]}"

    if [ ! -f "$ndkpath/toolchain-$arch/triple" ] || [ "$(cat "$ndkpath/toolchain-$arch/triple")" != "$abi" ]; then
        ndkgood=false
        break
    fi

    if [ ! -f "$ndkpath/toolchain-$arch/version" ] || [ "$(cat "$ndkpath/toolchain-$arch/version")" != "${ndkver}-${ndkrel}" ]; then
        ndkgood=false
        break
    fi

    if [ ! -x "$(cat "$ndkpath/toolchain-$arch/ndkbin" 2>/dev/null)/clang" ]; then
        ndkgood=false
        break
    fi
done

if $ndkgood; then
    # This ndk and its toolchains are already recent.
    exit 0
fi

case $(uname) in
    Darwin*)
        platform="darwin"
        ndkhash="03d29fbb57e3c05a7d53597dd011d856c1456a4f"
        ;;
    MINGW*)
        platform="windows"
        ndkhash="ab3bb30fbb9e6903666d60c55d11e78b04e07472"
        ;;
    Linux*)
        platform="linux"
        ndkhash="87e2bb7e9be5d6a1c6cdf5ec40dd4e0c6d07c30b"
        ;;
esac

# All NDK hosts use the linux-x86_64/darwin-x86_64/windows-x86_64 prebuilt dir name.
prebuilt="${platform}-x86_64"

findndk() {
    local candidates=(
        "$ANDROID_NDK_HOME"
        "$ANDROID_NDK_ROOT"
    )
    if [ "$ANDROID_HOME" != "" ]; then
        candidates+=("$ANDROID_HOME/ndk/$ndkrev")
    fi
    if [ "$ANDROID_SDK_ROOT" != "" ]; then
        candidates+=("$ANDROID_SDK_ROOT/ndk/$ndkrev")
    fi
    candidates+=("$ndkpath/android-ndk-$ndkver")

    for c in "${candidates[@]}"; do
        if [ "$c" != "" ] && [ -x "$c/toolchains/llvm/prebuilt/$prebuilt/bin/clang" ]; then
            echo "$c"
            return
        fi
    done
}

ndkroot="$(findndk)"

if [ "$ndkroot" == "" ]; then
    msg "No NDK found, downloading NDK $ndkver into $ndkpath..."

    ndkdir="android-ndk-${ndkver}"
    ndkpackage="${ndkdir}-${platform}.zip"
    ndkurl="https://dl.google.com/android/repository/${ndkpackage}"

    mkdir -p "$ndkpath"
    if [ ! -f "$ndkpath/$ndkpackage" ]; then
        if [ "$(which wget)" != "" ]; then
            wget -O "$ndkpath/$ndkpackage" "$ndkurl"
        else
            curl -L -o "$ndkpath/$ndkpackage" "$ndkurl"
        fi
        if [ ! -f "$ndkpath/$ndkpackage" ]; then
            error "Unable to download ndk!"
            exit 1
        fi
    fi

    # Google only publishes sha1 checksums for NDK packages.
    if [ "$(which shasum)" != "" ]; then
        nhash=$(shasum -a 1 "$ndkpath/$ndkpackage" | cut -f1 -d' ')
    else
        nhash=$(openssl sha1 "$ndkpath/$ndkpackage" | cut -f2 -d' ')
    fi

    if [ "$nhash" != "$ndkhash" ]; then
        error "Invalid ndk hash ${nhash}, expected ${ndkhash}"
        rm -f "$ndkpath/$ndkpackage"
        exit 1
    fi

    msg "Extracting ndk..."
    rm -rf "$ndkpath/$ndkdir"
    ret=0
    unzip -q "$ndkpath/$ndkpackage" -d "$ndkpath" || ret=1

    if [ "$ret" == "1" ] || [ ! -d "$ndkpath/$ndkdir" ]; then
        error "Unable to extract ndk!"
        exit 1
    fi
    rm -f "$ndkpath/$ndkpackage"

    ndkroot="$ndkpath/$ndkdir"
fi

ndkbin="$ndkroot/toolchains/llvm/prebuilt/$prebuilt/bin"
if [ ! -x "$ndkbin/clang" ]; then
    error "Unable to find clang in $ndkbin!"
    exit 1
fi

msg "Using ndk from $ndkroot"

# Old autotools configure scripts in onscrlib packages rely on implicit
# declarations that modern clang (16+) turns into errors. Demote them back to
# warnings so feature detection keeps working.
cwarnings="-Wno-error=implicit-function-declaration -Wno-error=implicit-int -Wno-error=int-conversion -Wno-error=incompatible-function-pointer-types"
# Likewise clang 16+ defaults to C++17, where old C++ code (smpeg2) using
# the register keyword fails to compile.
cxxwarnings="-Wno-register"

# Writes a wrapper script that execs an ndk tool with extra arguments.
mkwrapper() {
    local path="$1"
    shift
    printf '#!/bin/sh\nexec %s "$@"\n' "$*" > "$path"
    chmod a+x "$path"
}

for ((i=0; $i<$archnum; i++)); do
    arch="${ndkarch[$i]}"
    api="${ndkapi[$i]}"
    abi="${ndkabi[$i]}"
    target="${ndktarget[$i]}${api}"
    tc="$ndkpath/toolchain-$arch"

    msg "Making $arch ($target) toolchain shim in $tc"
    rm -rf "$tc"
    mkdir -p "$tc/bin" || exit 1

    for prefix in "" "$abi-"; do
        mkwrapper "$tc/bin/${prefix}clang" "\"$ndkbin/clang\"" "--target=$target" "$cwarnings"
        mkwrapper "$tc/bin/${prefix}clang++" "\"$ndkbin/clang++\"" "--target=$target" "$cxxwarnings"
    done
    mkwrapper "$tc/bin/$abi-gcc" "\"$tc/bin/$abi-clang\""
    mkwrapper "$tc/bin/$abi-g++" "\"$tc/bin/$abi-clang++\""
    mkwrapper "$tc/bin/$abi-cpp" "\"$tc/bin/$abi-clang\"" "-E"
    mkwrapper "$tc/bin/$abi-as" "\"$tc/bin/$abi-clang\"" "-c"
    mkwrapper "$tc/bin/$abi-ld" "\"$ndkbin/ld.lld\""

    for tool in ar ranlib strip nm objdump objcopy readelf strings size addr2line; do
        mkwrapper "$tc/bin/$abi-$tool" "\"$ndkbin/llvm-$tool\""
    done

    echo "$abi" > "$tc/triple"
    echo "$target" > "$tc/target"
    echo "$ndkbin" > "$tc/ndkbin"
    echo "$ndkroot" > "$tc/ndkroot"
    echo "$api" > "$tc/api"
    echo "${ndkver}-${ndkrel}" > "$tc/version"
done

exit 0
