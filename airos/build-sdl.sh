#!/usr/bin/env bash
# airos/build-sdl.sh ARCH PREFIX
#
# Moonlight's own SDL 2 for air/OS, installed with it (lib/libSDL2-2.0.so.0,
# which its RPATH finds before the system's): airos-works/SDL airos-2.32,
# SDL 2.32.10 with the HaikuPorts patches and air/OS's displays (one SDL
# display per monitor, full screen on one monitor, OpenGL at the frame
# buffer's density on a scaled desktop, swap interval). Same ABI as the
# system's libSDL2, which SDL2_ttf and the build link against.
# Rebuilt only when the source or this script changes. SDL_COMMIT= (empty)
# builds the checkout (SDL_SRC) as it is, local changes included.
set -euo pipefail
ARCH=${1:?usage: build-sdl.sh ARCH PREFIX}
PREFIX=${2:?usage: build-sdl.sh ARCH PREFIX}
SDL_URL=${SDL_URL:-https://github.com/airos-works/SDL.git}
SDL_BRANCH=${SDL_BRANCH:-airos-2.32}
SDL_COMMIT=${SDL_COMMIT-1bccf14a801a8604c741b1bbc8560802b65b8b8b}	# airos-2.32
WORK=$(dirname "$PREFIX")
SRC=${SDL_SRC:-$WORK/sdl-src}
BUILD=$WORK/sdl-build-$ARCH
ROOT=$(cd "$(dirname "$0")/.." && pwd)
JOBS=${JOBS:-$(nproc)}

if [[ ! -d $SRC/.git ]]; then
	git clone -q --filter=blob:none --branch "$SDL_BRANCH" "$SDL_URL" "$SRC"
fi
if [[ -n $SDL_COMMIT ]]; then
	git -C "$SRC" cat-file -e "$SDL_COMMIT^{commit}" 2>/dev/null \
		|| git -C "$SRC" fetch -q --filter=blob:none origin "$SDL_COMMIT"
	git -C "$SRC" checkout -q --detach --force "$SDL_COMMIT"
fi
commit=$(git -C "$SRC" rev-parse HEAD)
dirty=$(git -C "$SRC" diff HEAD | sha256sum | cut -c1-8)
key="$commit $dirty $(sha256sum "$0" | cut -c1-16)"
if [[ -f $PREFIX/.key && $(cat "$PREFIX/.key") == "$key" ]]; then
	echo "SDL $PREFIX is current"
	exit 0
fi

rm -rf "$PREFIX"
cmake -S "$SRC" -B "$BUILD" -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$ROOT/airos/toolchain.cmake" \
	-DAIROS_ARCH="$ARCH" -DAIROS_SYSROOT="$AIROS_SYSROOT" -DAIROS_CROSS="$AIROS_CROSS" \
	-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
	-DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_RPATH=OFF -DSDL_TEST=OFF \
	-DSDL_TESTS=OFF -DSDL_SYSTEM_ICONV=OFF -DSDL_LIBICONV=OFF > "$WORK/sdl-configure-$ARCH.log" \
	|| { tail -30 "$WORK/sdl-configure-$ARCH.log"; exit 1; }
ninja -C "$BUILD" -j"$JOBS" > "$WORK/sdl-build-$ARCH.log" \
	|| { grep -E "error" -A3 "$WORK/sdl-build-$ARCH.log" | head -40; exit 1; }
ninja -C "$BUILD" install > /dev/null
echo "$key" > "$PREFIX/.key"
echo "SDL $PREFIX ready"
