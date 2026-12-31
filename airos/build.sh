#!/usr/bin/env bash
# airos/build.sh ARCH [make targets...]
#
# Cross-builds Moonlight for air/OS from Linux:
#   1. airos/setup-sysroot.sh: the air/OS SDK sysroot + HaikuPorts packages
#   2. qmake (the host Qt's, of the target Qt's version) with a qt.conf that
#      takes the target Qt's headers, libraries and module files from the
#      sysroot and the code generators (moc, rcc, qmlcachegen) from the host
#   3. FFmpeg (airos/build-ffmpeg.sh: static, with VA-API) and SDL
#      (airos/build-sdl.sh: Moonlight's own libSDL2, with air/OS's displays)
#   4. make in $MOONLIGHT_BUILD, then the program's RPATH and resources
#
# The program finds its own libraries beside it: lib/ holds libSDL2, lib/va a
# copy of libva and libdrm for systems without the GPU userland (the system's, in
# non-packaged/lib, comes first). airos-ci's build_moonlight packages it.
#
# Environment:
#   AIROS_CI            airos-ci checkout (SDK paths, HaikuPorts resolver)
#   MOONLIGHT_WORK      work area (default /data3/airos/moonlight-work)
#   MOONLIGHT_HOST_QT   host Qt of the target Qt version
#   MOONLIGHT_BUILD     build directory (default $MOONLIGHT_WORK/build-ARCH)
#   QMAKE_CONFIG        extra CONFIG+= words for qmake
#   JOBS                parallel jobs
set -euo pipefail
ARCH=${1:?usage: build.sh ARCH [targets...]}
shift
ROOT=$(cd "$(dirname "$0")/.." && pwd)
AIROS_CI=${AIROS_CI:-/mnt/HaikuWork/src/airos-ci}
WORK=${MOONLIGHT_WORK:-/data3/airos/moonlight-work}
JOBS=${JOBS:-$(nproc)}
HOSTQT=${MOONLIGHT_HOST_QT:-/data1/airos/toolchain/proton-bridge/qt-6.10.3}
SYSROOT_DIR=$WORK/sysroot-$ARCH
BUILD=${MOONLIGHT_BUILD:-$WORK/build-$ARCH}
note() { printf '\n== %s\n' "$*"; }

note "sysroot"
AIROS_CI=$AIROS_CI MOONLIGHT_SYSROOT=$SYSROOT_DIR "$ROOT/airos/setup-sysroot.sh" "$ARCH" "$SYSROOT_DIR"
. "$AIROS_CI/lib/env.sh"

# The cross compiler: a copy of the air/OS SDK's, so that CI rebuilding
# its SDK (which holds the SDK lock for a long time) neither blocks nor
# changes a build under way. Refreshed when the SDK's changes.
sdk_env() { sed -n "s/^$1=//p" "$AIROS_SDK/$ARCH/env.sh"; }
TRIPLET=$(sdk_env TRIPLET)
TOOLS=$(sdk_env TOOLS)
SDK_CROSS=$(sdk_env CROSS)
CROSS_DIR=$WORK/cross-$ARCH
sdk_tools=$(dirname "$(dirname "$SDK_CROSS")")
if [[ ! -x $CROSS_DIR/bin/${TRIPLET}-g++ || $sdk_tools/bin/${TRIPLET}-gcc -nt $CROSS_DIR/bin/${TRIPLET}-gcc ]]; then
	note "cross toolchain snapshot"
	rsync -a --delete "$sdk_tools/" "$CROSS_DIR/"
	cp "$AIROS_SDK/$ARCH/shared-unwinder.specs" "$CROSS_DIR/"
fi
export AIROS_CROSS=$CROSS_DIR/bin/${TRIPLET}-
export AIROS_SYSROOT=$SYSROOT_DIR
UNWIND_SPECS=$CROSS_DIR/shared-unwinder.specs

sys=$SYSROOT_DIR/boot/system
export PKG_CONFIG_LIBDIR=$sys/develop/lib/pkgconfig:$sys/lib/pkgconfig:$sys/data/pkgconfig
export PKG_CONFIG_PATH= PKG_CONFIG_SYSROOT_DIR=$SYSROOT_DIR
export LD_LIBRARY_PATH=$HOSTQT/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}

mkdir -p "$BUILD"
cat > "$BUILD/qt.conf" <<CONF
[Paths]
Prefix=/boot/system
Headers=develop/headers/Qt6
Libraries=develop/lib
ArchData=data/Qt6
Data=data/Qt6
Plugins=add-ons/Qt6
Qml2Imports=data/Qt6/qml
Translations=data/Qt6/translations
Sysroot=$SYSROOT_DIR
SysrootifyPrefix=true
HostPrefix=$HOSTQT
HostBinaries=bin
HostLibraries=lib
HostLibraryExecutables=libexec
HostData=$sys/data/Qt6
HostSpec=linux-g++
TargetSpec=$ROOT/airos/mkspecs/airos-g++
CONF

note "FFmpeg ($ARCH)"
FFMPEG=$WORK/ffmpeg-$ARCH
"$ROOT/airos/build-ffmpeg.sh" "$ARCH" "$FFMPEG"

note "SDL ($ARCH)"
SDL=$WORK/sdl-$ARCH
"$ROOT/airos/build-sdl.sh" "$ARCH" "$SDL"

note "Moonlight ($ARCH)"
# Haiku links every program as a shared object: bind the program's own
# references at link time and give runtime_loader both hash tables.
LFLAGS="-specs=$UNWIND_SPECS -Wl,-O1 -Wl,-Bsymbolic -Wl,--hash-style=both"
if [[ ! -f $BUILD/Makefile || $ROOT/airos/build.sh -nt $BUILD/Makefile ]]; then
	(cd "$BUILD" && "$HOSTQT/bin/qmake" -r -qtconf "$BUILD/qt.conf" "$ROOT/moonlight-qt.pro" \
		-spec "$ROOT/airos/mkspecs/airos-g++" \
		CONFIG+=release CONFIG+=airos CONFIG+=disable-ffmpeg AIROS_FFMPEG="$FFMPEG" ${QMAKE_CONFIG:-} \
		"QMAKE_LFLAGS+=$LFLAGS")
fi
make -C "$BUILD" -j"$JOBS" "$@"

# The program: its own libraries, then the GPU userland's (libva and its
# drivers live in non-packaged/lib), then the fallback libva.
[[ $# -eq 0 ]] || exit 0
note "program"
program=$BUILD/app/moonlight
patchelf --force-rpath --set-rpath '$ORIGIN/lib:/boot/system/non-packaged/lib:$ORIGIN/lib/va' "$program"
version=$(cat "$ROOT/app/version.txt")
IFS=. read -r major middle minor <<< "$version"
icon=$(xxd -p -c 32 "$ROOT/airos/resources/moonlight.hvif" | sed 's/.*/\t$"&"/')
python3 - "$ROOT/airos/resources/moonlight.rdef.in" "$BUILD/moonlight.rdef" \
	"application/x-vnd.moonlight-stream.Moonlight" "$version" "$major" "$middle" "${minor:-0}" "$icon" <<'PY'
import sys
src, out, signature, version, major, middle, minor, icon = sys.argv[1:]
text = open(src).read()
for key, value in (("APP_SIGNATURE", signature), ("VERSION", version), ("MAJOR", major),
                   ("MIDDLE", middle), ("MINOR", minor), ("INTERNAL", "0"), ("VECTOR_ICON", icon)):
    text = text.replace("@%s@" % key, value)
open(out, "w").write(text)
PY
"$TOOLS/rc/rc" -o "$BUILD/moonlight.rsrc" "$BUILD/moonlight.rdef"
"$TOOLS/xres" -o "$program" "$BUILD/moonlight.rsrc"
# lib/: what the program loads from beside it
rm -rf "$BUILD/lib"
mkdir -p "$BUILD/lib/va"
cp -L "$SDL/lib/libSDL2-2.0.so.0" "$BUILD/lib/"
gpu=$AIROS_ROOT/gl/$ARCH-amdgpu
cp -L "$gpu/addon/lib/libva.so.2" "$gpu/addon/lib/libva-drm.so.2" \
	"$gpu/root/lib/libdrm.so.2" "$BUILD/lib/va/"
# runtime_loader uses the requesting library's path for indirect dependencies.
# Keep system drivers first, then look beside libva-drm for its libdrm.
patchelf --force-rpath --set-rpath '/boot/system/non-packaged/lib:$ORIGIN' \
	"$BUILD/lib/va/libva-drm.so.2"
echo "Moonlight $version: $program, $BUILD/lib"
