#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir "${1:?provide a new build directory}"
cd "$1"
work=$PWD
bin="${ANDROID_NDK_HOME:?point to Android NDK r28}/toolchains/llvm/prebuilt/linux-x86_64/bin"
test -x "$bin/clang"
curl --retry 3 -fsSLO https://archive.mesa3d.org/mesa-26.3.1.tar.xz
echo '4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961  mesa-26.3.1.tar.xz' | sha256sum -c
tar xf mesa-26.3.1.tar.xz
mkdir out
cat >android.ini <<EOF
[binaries]
c = ['$bin/clang', '--target=aarch64-linux-android34']
cpp = ['$bin/clang++', '--target=aarch64-linux-android34', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '--start-no-unused-arguments', '-static-libstdc++', '--end-no-unused-arguments']
ar = '$bin/llvm-ar'
strip = '$bin/llvm-strip'
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'
EOF
cd mesa-26.3.1
grep -Fq 'GPUId(613)' src/freedreno/common/freedreno_devices.py
meson setup build --cross-file "$work/android.ini" --buildtype release \
    -Dplatforms=android -Dplatform-sdk-version=34 -Dandroid-stub=true \
    -Dandroid-libbacktrace=disabled -Degl=disabled -Dgallium-drivers= \
    -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dlibunwind=disabled \
    -Dzstd=disabled -Dexpat=disabled -Dxmlconfig=disabled -Dllvm=disabled

for profile in control profiled; do
    if [[ $profile == profiled ]]; then
        patch -p1 --fuzz=0 < "$here/a613-profiled.patch"
    fi
    lib=src/freedreno/vulkan/libvulkan_freedreno.so
    ninja -C build -j4 "$lib"
    "$bin/llvm-strip" --strip-unneeded -o "$work/vulkan.turnip.so" "build/$lib"
    "$bin/llvm-readelf" -d "$work/vulkan.turnip.so" > "$work/out/$profile-deps.txt"
    "$bin/llvm-nm" -D --defined-only "$work/vulkan.turnip.so" > "$work/symbols"
    grep -q 'HMI' "$work/symbols"
    python3 "$here/package.py" "$profile" "$work"
done
cd "$work/out"
sha256sum *.zip > SHA256SUMS
