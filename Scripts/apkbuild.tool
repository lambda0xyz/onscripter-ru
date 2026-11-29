#!/bin/bash

#
# apkbuild.tool
# ONScripter-RU
#
# Droid apk generation script.
# Run with ["build/dir"] [--release] arguments.
#
# Builds the apk from source with the Android SDK build-tools:
#   aapt2 (resources + manifest) -> javac -> d8 (dex) -> zipalign -> apksigner
#
# Environment:
#   ANDROID_HOME / ANDROID_SDK_ROOT  Android SDK (build-tools and a platform are required)
#   DROID_TOOLS                      explicit build-tools directory (optional)
#   DROID_PLATFORM                   explicit platforms/android-N directory (optional)
#   JAVA_HOME                        JDK 17+ (optional, javac from PATH otherwise)
#   ONS_KEYSTORE, ONS_KEYSTORE_PASS, ONS_KEY_ALIAS
#                                    signing key (default: ~/.android/debug.keystore,
#                                    generated on first use)
#
# Consult LICENSE file for licensing terms and copyright holders.
#

pushd "$(dirname "$0")" &>/dev/null
SCRIPTS="$(pwd)"
popd &>/dev/null

WORK=""
RELEASE=false
for arg in "$@"; do
  case "$arg" in
    --release) RELEASE=true ;;
    --*) echo "Unknown option $arg"; exit 1 ;;
    *) WORK="$arg" ;;
  esac
done

if [ "$WORK" == "" ]; then
  WORK="$SCRIPTS/../DerivedData"
fi

MIN_SDK=24
TARGET_SDK=35

pushd "$WORK" &>/dev/null || { echo "Invalid work directory $WORK!"; exit 1; }
WORK="$(pwd)"
popd &>/dev/null

DROID="$SCRIPTS/../Resources/Droid"
if [ ! -d "$DROID" ]; then
  echo "Invalid launch directory!"
  exit 1
fi

PKGPATH="$WORK/Droid-package"
STAGE="$PKGPATH/stage"
SIGNED_APK="$PKGPATH/onscripter-ru.apk"

echo "Working in $WORK"

# ---------- Tool discovery ----------

SDK="${ANDROID_HOME:-$ANDROID_SDK_ROOT}"

if [ -z "$DROID_TOOLS" ]; then
  if [ -z "$SDK" ] || [ ! -d "$SDK/build-tools" ]; then
    echo "Unable to find droid build tools, please provide ANDROID_HOME or DROID_TOOLS variable!"
    exit 1
  fi
  DROID_TOOLS="$SDK/build-tools/$(ls "$SDK/build-tools" | sort -V | tail -1)"
fi

if [ -z "$DROID_PLATFORM" ]; then
  if [ -z "$SDK" ] || [ ! -d "$SDK/platforms" ]; then
    echo "Unable to find droid platform, please provide ANDROID_HOME or DROID_PLATFORM variable!"
    exit 1
  fi
  DROID_PLATFORM="$SDK/platforms/$(ls "$SDK/platforms" | grep -E '^android-[0-9]+$' | sort -V | tail -1)"
fi

ANDROID_JAR="$DROID_PLATFORM/android.jar"
AAPT2="$DROID_TOOLS/aapt2"
D8="$DROID_TOOLS/d8"
ZIPALIGN="$DROID_TOOLS/zipalign"
APKSIGNER="$DROID_TOOLS/apksigner"

if [ -n "$JAVA_HOME" ]; then
  JAVA_PATH="$JAVA_HOME/bin/"
else
  JAVA_PATH=""
fi
JAVAC="${JAVA_PATH}javac"
KEYTOOL="${JAVA_PATH}keytool"

for tool in "$AAPT2" "$D8" "$ZIPALIGN" "$APKSIGNER" "$ANDROID_JAR"; do
  if [ ! -f "$tool" ]; then
    echo "Unable to find $tool!"
    exit 1
  fi
done

for tool in "$JAVAC" "$KEYTOOL" zip; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Unable to find $tool, which is required to create apk!"
    exit 1
  fi
done

echo "Using droid build-tools from $DROID_TOOLS"
echo "Using droid platform from $DROID_PLATFORM"

rm -rf "$PKGPATH"
mkdir -p "$STAGE" || exit 1

# ---------- Native libraries ----------

# Build directory name -> apk abi
copy_engine() {
  local dir="$1"
  local abi=""
  case "$(basename "$dir")" in
    Droid-arm)     abi="armeabi-v7a" ;;
    Droid-aarch64) abi="arm64-v8a" ;;
    Droid-i386)    abi="x86" ;;
    Droid-x86_64)  abi="x86_64" ;;
    *)
      echo "Unknown architecture: $(basename "$dir"), check your $WORK folder!"
      exit 1
      ;;
  esac
  echo "Found $abi engine, copying..."
  mkdir -p "$STAGE/lib/$abi" || exit 1
  cp "$dir/onscripter-ru" "$STAGE/lib/$abi/libmain.so" || exit 1
}

if [ -f "$WORK/onscripter-ru" ]; then
  echo "Proceeding with single arch mode..."
  copy_engine "$WORK"
else
  echo "Proceeding with multi arch mode..."
  COPIED=false
  for dir in "$WORK"/Droid-arm "$WORK"/Droid-aarch64 "$WORK"/Droid-i386 "$WORK"/Droid-x86_64; do
    if [ -f "$dir/onscripter-ru" ]; then
      copy_engine "$dir"
      COPIED=true
    fi
  done
  if ! $COPIED ; then
    echo "Failed to find any engine, aborting!"
    exit 1
  fi
fi

# ---------- Resources and manifest ----------

VERSION_NAME="$(awk '/define VER_NUMBER/ { print $3 }' "$SCRIPTS/../Resources/Support/Version.hpp")"
VERSION_CODE="${VERSION_NAME%%-*}"
VERSION_CODE="${VERSION_CODE//[^0-9]/}"
if [ "$VERSION_CODE" == "" ]; then
  VERSION_CODE=1
fi

echo "Compiling resources..."
"$AAPT2" compile --dir "$DROID/res" -o "$PKGPATH/res.zip" || exit 1

LINK_ARGS=()
if ! $RELEASE; then
  LINK_ARGS+=("--debug-mode")
fi

"$AAPT2" link -I "$ANDROID_JAR" \
  --manifest "$DROID/AndroidManifest.xml" \
  --min-sdk-version "$MIN_SDK" --target-sdk-version "$TARGET_SDK" \
  --version-code "$VERSION_CODE" --version-name "$VERSION_NAME" \
  "${LINK_ARGS[@]}" \
  -o "$PKGPATH/base.apk" "$PKGPATH/res.zip" || exit 1

# ---------- Java sources ----------

echo "Compiling sources..."
mkdir -p "$PKGPATH/obj" "$PKGPATH/dex" || exit 1
"$JAVAC" -source 8 -target 8 -bootclasspath "$ANDROID_JAR" -Xlint:-options -nowarn -encoding UTF-8 \
  -d "$PKGPATH/obj" "$DROID"/src/*.java || exit 1

D8_ARGS=("--debug")
if $RELEASE; then
  D8_ARGS=("--release")
fi
"$D8" "${D8_ARGS[@]}" --min-api "$MIN_SDK" --lib "$ANDROID_JAR" --output "$PKGPATH/dex" \
  $(find "$PKGPATH/obj" -name '*.class') || exit 1
cp "$PKGPATH/dex/classes.dex" "$STAGE/" || exit 1

# ---------- Packaging ----------

echo "Creating APK..."
cp "$PKGPATH/base.apk" "$PKGPATH/unaligned.apk" || exit 1
pushd "$STAGE" &>/dev/null
zip -q "$PKGPATH/unaligned.apk" classes.dex || exit 1
# Store native libraries uncompressed so zipalign can page-align them
zip -q -0 -r "$PKGPATH/unaligned.apk" lib || exit 1
popd &>/dev/null

# -P 16 aligns uncompressed .so files to 16 KB pages (required on 16 KB page devices)
"$ZIPALIGN" -f -P 16 4 "$PKGPATH/unaligned.apk" "$PKGPATH/aligned.apk" || exit 1

echo "Signing APK..."
KEYSTORE="${ONS_KEYSTORE:-$HOME/.android/debug.keystore}"
KEYPASS="${ONS_KEYSTORE_PASS:-android}"
KEYALIAS="${ONS_KEY_ALIAS:-androiddebugkey}"

if [ ! -f "$KEYSTORE" ]; then
  if [ -n "$ONS_KEYSTORE" ]; then
    echo "Keystore $KEYSTORE does not exist!"
    exit 1
  fi
  echo "Generating debug keystore at $KEYSTORE..."
  mkdir -p "$(dirname "$KEYSTORE")"
  "$KEYTOOL" -genkeypair -keystore "$KEYSTORE" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" || exit 1
fi

"$APKSIGNER" sign --ks "$KEYSTORE" --ks-pass "pass:$KEYPASS" --key-pass "pass:$KEYPASS" \
  --ks-key-alias "$KEYALIAS" --out "$SIGNED_APK" "$PKGPATH/aligned.apk" || exit 1
"$APKSIGNER" verify "$SIGNED_APK" || exit 1

rm -rf "$STAGE" "$PKGPATH/obj" "$PKGPATH/dex" "$PKGPATH/res.zip" "$PKGPATH/base.apk" \
  "$PKGPATH/unaligned.apk" "$PKGPATH/aligned.apk"

echo "Please grab your apk at $SIGNED_APK"

exit 0
