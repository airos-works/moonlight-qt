#!/usr/bin/env bash
# airos/build-ffmpeg.sh ARCH PREFIX
#
# Moonlight's own FFmpeg for air/OS, linked statically into it: the
# HaikuPorts FFmpeg has no VA-API. Decoders for what a GameStream host
# sends (H.264, HEVC, AV1 through dav1d and VA-API), swscale, and on
# x86_64 the VA-API hwaccels, against the libva of the air/OS GPU user land
# (airos-ci deps/build-amdgpu-userland.sh, $AIROS_ROOT/gl/x86_64-amdgpu).
#
# Source: airos-works/ffmpeg (FFmpeg with the Haiku patches), pinned below.
# Rebuilt only when the commit, this script or the libva changes.
# Expects airos/build.sh's environment: AIROS_CROSS, AIROS_SYSROOT,
# PKG_CONFIG_*.
set -euo pipefail
ARCH=${1:?usage: build-ffmpeg.sh ARCH PREFIX}
PREFIX=${2:?usage: build-ffmpeg.sh ARCH PREFIX}
FFMPEG_URL=${FFMPEG_URL:-https://github.com/airos-works/ffmpeg.git}
FFMPEG_COMMIT=${FFMPEG_COMMIT:-28eb846d5b41a4397e22a07d2e0f73941b1c6a20}	# airos-6.1.6
WORK=$(dirname "$PREFIX")
SRC=$WORK/ffmpeg-src
BUILD=$WORK/ffmpeg-build-$ARCH
JOBS=${JOBS:-$(nproc)}
AIROS_ROOT=${AIROS_ROOT:-/data1/airos}
VA=${MOONLIGHT_VA:-$AIROS_ROOT/gl/$ARCH-amdgpu/addon}

hwaccel=()
if [[ -f $VA/lib/libva-drm.so && -d $VA/include/va ]]; then
	hwaccel=(--enable-vaapi --enable-hwaccel=h264_vaapi,hevc_vaapi,av1_vaapi)
	va_sum=$(sha256sum "$VA"/lib/libva.so.2.* "$VA"/lib/libva-drm.so.2.* | sha256sum | cut -c1-16)
else
	echo "build-ffmpeg: no libva for $ARCH at $VA: software decoding only"
	va_sum=none
fi
key="$FFMPEG_COMMIT $(sha256sum "$0" | cut -c1-16) $va_sum"

if [[ ! -d $SRC/.git ]]; then
	git clone -q --filter=blob:none --no-checkout "$FFMPEG_URL" "$SRC"
fi
git -C "$SRC" cat-file -e "$FFMPEG_COMMIT^{commit}" 2>/dev/null \
	|| git -C "$SRC" fetch -q --filter=blob:none origin "$FFMPEG_COMMIT"
git -C "$SRC" checkout -q --detach --force "$FFMPEG_COMMIT"

# libva into the sysroot (develop/headers/va, develop/lib) with pkg-config
# files, where configure and Moonlight look for it
stage_va() {
	local sys=$AIROS_SYSROOT/boot/system ver
	mkdir -p "$sys/develop/headers" "$sys/develop/lib/pkgconfig"
	rm -rf "$sys/develop/headers/va"
	cp -a "$VA/include/va" "$sys/develop/headers/"
	cp -a "$VA"/lib/libva.so* "$VA"/lib/libva-drm.so* "$sys/develop/lib/"
	ver=$(sed -n 's/^#define VA_VERSION_S *"\(.*\)"/\1/p' "$VA/include/va/va_version.h")
	cat > "$sys/develop/lib/pkgconfig/libva.pc" <<PC
prefix=/boot/system
libdir=\${prefix}/develop/lib
includedir=\${prefix}/develop/headers
Name: libva
Description: Userspace Video Acceleration (VA) core interface (air/OS GPU user land)
Version: ${ver:-1.24.0}
Libs: -L\${libdir} -lva
Cflags: -I\${includedir}
PC
	cat > "$sys/develop/lib/pkgconfig/libva-drm.pc" <<PC
prefix=/boot/system
libdir=\${prefix}/develop/lib
includedir=\${prefix}/develop/headers
Name: libva-drm
Description: Userspace Video Acceleration (VA) DRM interface (air/OS GPU user land)
Version: ${ver:-1.24.0}
Requires: libva
Libs: -L\${libdir} -lva-drm
Cflags: -I\${includedir}
PC
}
[[ ${#hwaccel[@]} -eq 0 ]] || stage_va
if [[ -f $PREFIX/.key && $(cat "$PREFIX/.key") == "$key" ]]; then
	echo "FFmpeg $PREFIX is current"
	exit 0
fi

rm -rf "$BUILD" "$PREFIX"
mkdir -p "$BUILD"
extra_cflags="--sysroot=$AIROS_SYSROOT"
extra_ldflags="--sysroot=$AIROS_SYSROOT"
(cd "$BUILD" && "$SRC/configure" --prefix="$PREFIX" \
	--enable-cross-compile --target-os=haiku --arch="$ARCH" --cross-prefix="$AIROS_CROSS" \
	--pkg-config=pkg-config --sysroot="$AIROS_SYSROOT" \
	--extra-cflags="$extra_cflags" --extra-ldflags="$extra_ldflags" \
	--enable-static --disable-shared --enable-pic --disable-programs --disable-doc \
	--disable-avdevice --disable-avformat --disable-avfilter --disable-swresample \
	--disable-network --disable-autodetect --disable-everything \
	--enable-swscale --enable-libdav1d \
	--enable-decoder=h264,hevc,libdav1d \
	--enable-parser=h264,hevc,av1 \
	--enable-bsf=h264_mp4toannexb,hevc_mp4toannexb \
	"${hwaccel[@]}" \
	> "$BUILD/configure.log" 2>&1) \
	|| { tail -30 "$BUILD/configure.log"; echo "FFmpeg configure failed ($BUILD/configure.log)"; exit 1; }
if [[ ${#hwaccel[@]} -gt 0 ]]; then
	for h in h264_vaapi hevc_vaapi av1_vaapi; do
		grep -q "^#define CONFIG_${h^^}_HWACCEL 1" "$BUILD/config_components.h" \
			|| { echo "FFmpeg was configured without $h"; exit 1; }
	done
fi
make -C "$BUILD" -j"$JOBS" > "$BUILD/build.log" 2>&1 \
	|| { tail -30 "$BUILD/build.log"; echo "FFmpeg build failed ($BUILD/build.log)"; exit 1; }
make -C "$BUILD" install > /dev/null
echo "$key" > "$PREFIX/.key"
echo "FFmpeg $PREFIX ready"
