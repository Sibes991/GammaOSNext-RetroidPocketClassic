#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
target=${1:?target required}
mkdir "${2:?provide a new directory}"
cd "$2"
out=$PWD/out
mkdir "$out"
case "$target" in
    dolphin)
        repo=dolphin-emu/dolphin
        sha=413bd3dad0c594edfba8c06d38d3836d4536f0ff
        project=Source/Android
        id=org.dolphinemu.dolphinemu.classiclite
        license=COPYING ;;
    azahar)
        repo=azahar-emu/azahar
        sha=47578f8e8a46557774abd4d3b50d8b60d27ba694
        project=src/android
        id=org.azahar_emu.azahar.classiclite
        license=LICENSE.txt ;;
    pcsx)
        repo=libretro/pcsx_rearmed
        sha=e18c57469424764a191275868fa292da5899cb42
        license=COPYING ;;
    armsx2)
        repo=ARMSX2/ARMSX2
        sha=2e86b7c172a1487d31661786e0514bbec766a941
        project=platforms/android
        id=com.armsx2.classiclite
        license=COPYING.GPLv3 ;;
    vita3k)
        repo=Vita3K/Vita3K
        sha=7546104ee237f8e217caf60e743c16a900de5efc
        project=android
        id=org.vita3k.emulator.classiclite
        license=COPYING.txt ;;
    *) echo "Unknown target" >&2; exit 1 ;;
esac

git init -q source
cd source
git remote add origin "https://github.com/$repo.git"
git fetch --depth=1 origin "$sha"
git checkout --detach FETCH_HEAD
if [[ $target == dolphin ]]; then
    git config submodule.Externals/Qt.update none
    git config submodule.Externals/FFmpeg-bin.update none
fi
git submodule update --init --recursive --depth 1 --jobs 6
git submodule status --recursive > "$out/submodules.txt"
echo "https://github.com/$repo/tree/$sha" > "$out/upstream.txt"
cp "$license" "$here/build.sh" "$out/"
if [[ -f $here/$target.patch ]]; then
    git apply "$here/$target.patch"
    cp "$here/$target.patch" "$out/"
fi
task=:app:assembleRelease
args=()
case "$target" in
    pcsx)
        ndk=$ANDROID_NDK_HOME
        "$ndk/ndk-build" -j4 APP_BUILD_SCRIPT="$PWD/jni/Android.mk" APP_ABI=arm64-v8a APP_PLATFORM=android-34 \
            APP_CFLAGS="-mtune=cortex-a78 -ffunction-sections -fdata-sections" \
            APP_OPTIM=release USE_ASYNC_GPU=1 USE_ASYNC_CDROM=1
        core=pcsx_rearmed_classic_libretro_android.so
        cp libs/arm64-v8a/libretro.so "$out/$core"
        cd "$out"
        "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-nm" -D "$core" > symbols.txt
        grep -w retro_run symbols.txt
        grep -w retro_load_game symbols.txt
        sha256sum "$core" > SHA256SUMS
        exit 0 ;;
    dolphin)
        sdkmanager 'cmake;3.30.3' ;;
    azahar)
        sdkmanager 'cmake;3.30.3'
        task=:app:assembleVanillaRelease ;;
    armsx2)
        sdkmanager 'ndk;29.0.14206865' 'cmake;3.31.6'
        rustup target add aarch64-linux-android
        (cd platforms/android && python3 app/src/main/cpp/3rdparty/shaderc/utils/git-sync-deps)
        task=:app:assemblePlayRelease
        args=("-Parmsx2.applicationId=$id" "-Parmsx2.appLabel=ARMSX2 Classic Lite"
              "-Parmsx2.marchExtra=-mtune=cortex-a78" "-Parmsx2.pineDebugger=false") ;;
    vita3k)
        sdkmanager 'platforms;android-37.2' 'build-tools;37.0.0' 'ndk;30.0.16248370'
        export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/30.0.16248370"
        export VCPKG_ROOT=/usr/local/share/vcpkg
        mkdir -p android/app/assets
        cp -r data vita3k/shaders-builtin android/app/assets/ ;;
esac
cd "$project"
export CMAKE_BUILD_PARALLEL_LEVEL=4
bash gradlew --no-daemon --max-workers 3 -Dorg.gradle.jvmargs=-Xmx4g "$task" "${args[@]}"
apk="$out/$target-Classic-Lite-P1.apk"
mapfile -t files < <(find app/build/outputs/apk -name '*.apk')
[[ ${#files[@]} == 1 ]]
cp "${files[0]}" "$apk"
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
"$tools/apksigner" verify "$apk"
"$tools/aapt" dump badging "$apk" > "$out/badging.txt"
grep -F "package: name='$id'" "$out/badging.txt"
grep -E "^native-code: 'arm64-v8a'[[:space:]]*$" "$out/badging.txt"
cd "$out"
sha256sum *.apk > SHA256SUMS
