#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir "${1:?provide a new build directory}"
cd "$1"
work=$PWD
mkdir out
git init -q source
cd source
git remote add origin https://github.com/rafaelvcaetano/melonDS-android.git
git fetch --depth 1 origin 909647ba95ce903797e0112fedae570732bfd9cc
git checkout --detach FETCH_HEAD
git submodule update --init --depth 1 --jobs 4
git apply "$here/melonds-lite.patch"
git submodule status > "$work/out/submodules.txt"
git rev-parse HEAD > "$work/out/upstream.txt"
cp LICENSE "$here/melonds-lite.patch" "$here/melonds.sh" "$work/out/"
export ANDROID_NDK_HOME="${ANDROID_HOME:?}/ndk/28.0.13004108"
bash gradlew --no-daemon --max-workers 3 -Dorg.gradle.jvmargs=-Xmx4g :app:assemblePlayStoreProdRelease
apk="$work/out/melonDS-Classic-Lite-P1.apk"
cp app/build/outputs/apk/playStoreProd/release/*.apk "$apk"
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
"$tools/apksigner" verify "$apk"
"$tools/aapt" dump badging "$apk" > "$work/out/badging.txt"
grep -F "package: name='me.magnum.melonds.classiclite'" "$work/out/badging.txt"
grep -E "^native-code: 'arm64-v8a'[[:space:]]*$" "$work/out/badging.txt"
cd "$work/out"
sha256sum *.apk > SHA256SUMS
