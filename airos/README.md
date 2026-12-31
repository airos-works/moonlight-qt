# Moonlight for air/OS

This branch (`airos`) ports Moonlight to air/OS. It is cross-built from
Linux with the air/OS SDK, and the package is `moonlight_airos`, installed at
`/boot/system/apps/Moonlight` with a Deskbar entry.

## What the port changes

- **Build** (`airos/build.sh ARCH`). It sets up a sysroot of the SDK plus
  HaikuPorts packages (`setup-sysroot.sh`, `haikuports-deps.txt`). It then
  runs the host Qt's qmake with a `qt.conf` and the `airos-g++` mkspec, and
  builds two private libraries:
  - a static FFmpeg with VA-API and dav1d (`build-ffmpeg.sh`,
    airos-works/ffmpeg);
  - Moonlight's own libSDL2 (`build-sdl.sh`, airos-works/SDL `airos-2.32`).

  Last it sets the program's RPATH and its resources: signature, version and
  icon. The icon comes from `tools/make-icon.py`.
- **Video decoding.** H.264, HEVC and AV1 decode on the GPU through VA-API on
  air/OS's Mesa drivers (`haikuvaapi.cpp`). Frames are read back into the SDL
  renderer. Without a VA driver Moonlight falls back to software decoding.
  `MOONLIGHT_VAAPI_DEVICE` picks the render node; the default is
  `/dev/dri/renderD128`.
- **SDL** (airos-works/SDL `airos-2.32`, SDL 2.32.10 with HaikuPorts' patches):
  - one display for each monitor;
  - full screen fills one monitor instead of the whole desktop;
  - modes are in desktop units, and the display scale is reported as DPI;
  - OpenGL renders the monitor's real pixels on scaled desktops;
  - vsync works.
- **Qt.** Qt Quick uses its software backend
  (`QT_QUICK_BACKEND=software`). The Haiku platform plug-in's OpenGL path
  doesn't render there yet.

## Package layout

| Path | What |
| --- | --- |
| `apps/Moonlight/Moonlight` | the program |
| `apps/Moonlight/lib/libSDL2-2.0.so.0` | Moonlight's SDL |
| `apps/Moonlight/lib/va/` | fallback libva, libva-drm and libdrm for systems without the GPU userland |

The RPATH is `$ORIGIN/lib:/boot/system/non-packaged/lib:$ORIGIN/lib/va`. The
system's libva and VA drivers, in `non-packaged`, come before the fallback.
The bundled libva-drm also checks its own directory for libdrm so Moonlight
can start and use software decoding without the system GPU libraries.

## Building

    git submodule update --init --recursive
    airos/build.sh x86_64                 # build in $MOONLIGHT_WORK (default /data3/airos/moonlight-work)
    SDL_COMMIT= SDL_SRC=... airos/build.sh x86_64   # with a local SDL checkout as it is

airos-ci's `build_moonlight` turns the build into the package.
