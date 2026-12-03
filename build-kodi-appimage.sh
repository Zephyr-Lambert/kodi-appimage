#!/usr/bin/env bash
# =============================================================================
#  Build a portable Kodi AppImage
#  Normally run by GitHub Actions (see .github/workflows/build.yml), inside an
#  Ubuntu 22.04 container. Can also be run by hand inside an Ubuntu 22.04 distrobox.
#  Ubuntu 22.04 is used as the base so the AppImage runs on most distros.
# =============================================================================
set -euo pipefail

# ----------------------------- SETTINGS --------------------------------------
# Kodi version to build (a tag from https://github.com/xbmc/xbmc/tags).
# GitHub Actions passes the latest stable release in automatically.
KODI_TAG="${KODI_TAG:-21.3-Omega}"

# Compiled add-ons to bundle (patterns). Game cores are deliberately left out.
#   pvr.*           live TV / IPTV clients
#   inputstream.*   streaming support (adaptive, ffmpegdirect, rtmp)
#   audiodecoder.*  extra music formats (game music, tracker/module files, etc.)
#   audioencoder.*  formats for ripping CDs (flac, mp3, vorbis, wav)
#   visualization.* music visualizers
#   vfs.*           extra ways to read media (sftp, rar, other archives)
#   peripheral.joystick  makes gamepads/controllers work for navigating Kodi
ADDONS='pvr.* inputstream.* audiodecoder.* audioencoder.* visualization.* vfs.* peripheral.joystick'

# Where everything is built (needs roughly 15 GB free)
WORK="${WORK:-$HOME/kodi-appimage-build}"
JOBS="$(nproc)"
# -----------------------------------------------------------------------------

# CI_MODE=1 (set by the GitHub workflow) deletes build folders as soon as
# they're no longer needed, to stay within GitHub's disk space.
CI_MODE="${CI_MODE:-0}"
# Optional: lets AppImage updaters find new versions on GitHub releases
UPDATE_INFORMATION="${UPDATE_INFORMATION:-}"

SRC="$WORK/xbmc"
BUILD="$WORK/build"
APPDIR="$WORK/AppDir"
PREFIX=/usr/local
# Fixed name on purpose: the portable "<name>.home" folder stays matched across updates
OUTFILE="Kodi-x86_64.AppImage"

if [ "$(id -u)" = 0 ]; then SUDO=""; else SUDO="sudo"; fi

say() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\n\033[1;33m!!  %s\033[0m\n' "$*"; }

. /etc/os-release
if [ "${ID:-}" != "ubuntu" ] || [ "${VERSION_ID:-}" != "22.04" ]; then
  warn "This isn't Ubuntu 22.04 (found: ${PRETTY_NAME:-unknown}). It may still work, but the AppImage may not run on older distros."
fi
mkdir -p "$WORK"

# ----------------------------- 1. Build tools --------------------------------
say "Installing build dependencies"
PKGS=(
  build-essential autoconf automake autopoint autotools-dev gettext cmake curl git
  default-jre-headless doxygen gawk gperf libtool libtool-bin meson nasm ninja-build swig
  unzip zip file pkg-config lsb-release python3-dev uuid-dev zlib1g-dev
  libasound2-dev libass-dev libavahi-client-dev libavahi-common-dev libbluray-dev
  libbz2-dev libcdio-dev libcec-dev libcurl4-openssl-dev libdbus-1-dev libdrm-dev
  libegl1-mesa-dev libenca-dev libexiv2-dev libflac-dev libfontconfig-dev
  libfreetype6-dev libfribidi-dev libgcrypt20-dev libgif-dev libgl1-mesa-dev
  libglu1-mesa-dev libgles2-mesa-dev libgnutls28-dev libgpg-error-dev
  libiso9660-dev libjpeg-dev liblcms2-dev liblirc-dev libltdl-dev liblzo2-dev
  libmicrohttpd-dev libmariadb-dev libnfs-dev libogg-dev libpcre2-dev libpcre3-dev
  libplist-dev libpng-dev libpulse-dev libshairplay-dev libsmbclient-dev
  libsqlite3-dev libssl-dev libtag1-dev libtinyxml-dev libtinyxml2-dev libudev-dev
  libudfread-dev libunistring-dev libva-dev libvdpau-dev libvorbis-dev libxmu-dev
  libxrandr-dev libxslt1-dev libxt-dev libxml2-dev libxkbcommon-dev libinput-dev
  libgbm-dev libwayland-dev waylandpp-dev wayland-protocols libcap-dev
  libsamplerate0-dev
)
export DEBIAN_FRONTEND=noninteractive
$SUDO apt-get update
if ! $SUDO apt-get install -y "${PKGS[@]}"; then
  warn "Some packages failed as a group; installing one at a time"
  MISSING=()
  for p in "${PKGS[@]}"; do
    $SUDO apt-get install -y "$p" >/dev/null 2>&1 || MISSING+=("$p")
  done
  if [ ${#MISSING[@]} -gt 0 ]; then
    warn "Not available (usually fine, Kodi skips optional features): ${MISSING[*]}"
  fi
fi

# Let the build install into the container's /usr/local without sudo
if [ -n "$SUDO" ]; then $SUDO chown -R "$(id -u):$(id -g)" "$PREFIX"; fi

# ----------------------------- 2. Get Kodi source -----------------------------
say "Getting Kodi $KODI_TAG source"
if [ -d "$SRC/.git" ]; then
  git -C "$SRC" fetch --depth 1 origin tag "$KODI_TAG"
  git -C "$SRC" checkout -f "$KODI_TAG"
else
  git clone --depth 1 --branch "$KODI_TAG" https://github.com/xbmc/xbmc.git "$SRC"
fi

# Start fresh if the version changed since the last build
if [ "$(cat "$WORK/.built-tag" 2>/dev/null)" != "$KODI_TAG" ]; then
  rm -rf "$BUILD"
fi
rm -rf "$PREFIX/lib/kodi" "$PREFIX/share/kodi"

# ----------------------------- 3. Build Kodi ----------------------------------
say "Building Kodi (this takes a while)"
mkdir -p "$BUILD"
cmake -S "$SRC" -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCORE_PLATFORM_NAME="x11 wayland" \
  -DAPP_RENDER_SYSTEM=gl \
  -DENABLE_INTERNAL_FFMPEG=ON \
  -DENABLE_INTERNAL_DAV1D=ON \
  -DENABLE_INTERNAL_CROSSGUID=ON \
  -DENABLE_INTERNAL_FLATBUFFERS=ON \
  -DENABLE_INTERNAL_FMT=ON \
  -DENABLE_INTERNAL_SPDLOG=ON \
  -DENABLE_INTERNAL_RapidJSON=ON \
  -DENABLE_INTERNAL_FSTRCMP=ON \
  -DENABLE_INTERNAL_UDFREAD=ON \
  -DENABLE_TESTING=OFF
cmake --build "$BUILD" -j "$JOBS"
cmake --install "$BUILD"
echo "$KODI_TAG" > "$WORK/.built-tag"
if [ "$CI_MODE" = 1 ]; then rm -rf "$BUILD"; fi

# ----------------------------- 4. Build add-ons -------------------------------
say "Building bundled add-ons"
ADDON_FAIL=0
make -C "$SRC/tools/depends/target/binary-addons" clean >/dev/null 2>&1 || true
make -j "$JOBS" -C "$SRC/tools/depends/target/binary-addons" \
  PREFIX="$PREFIX" ADDONS="$ADDONS" || ADDON_FAIL=1

# Second chance for add-ons with known build problems.
# (Kodi's add-on build doesn't reliably report failures, so check what's missing.)
if true; then
  say "Retrying any add-ons that didn't build"
  ADDON_FAIL=0
  NATIVE="$SRC/tools/depends/target/binary-addons/native"
  # gmplib.org blocks many cloud servers (incl. GitHub's); use the official GNU mirror
  find "$NATIVE/build" -path '*/depends/*' -name 'gmp.txt' \
    -exec sed -i 's#https://gmplib.org/download/gmp/#https://ftp.gnu.org/gnu/gmp/#' {} +
  # openmpt's own setup can't see the system's zlib without this
  SYSPC="/usr/lib/x86_64-linux-gnu/pkgconfig:/usr/share/pkgconfig"
  for a in $(make -C "$NATIVE" help 2>/dev/null | grep -oE '^\.\.\. [a-z0-9]+\.[a-z0-9._]+' | cut -d' ' -f2); do
    if [ ! -d "$PREFIX/share/kodi/addons/$a" ] && echo "$a" | grep -qE "^($(echo "$ADDONS" | sed 's/ /|/g'))$"; then
      echo "Retrying $a"
      if [ "$a" = audiodecoder.openmpt ]; then PC="$SYSPC"; else PC="${PKG_CONFIG_PATH:-}"; fi
      PKG_CONFIG_PATH="$PC" make -C "$NATIVE" "$a" || { ADDON_FAIL=1; echo "Still failing: $a"; }
    fi
  done
fi
if [ "$CI_MODE" = 1 ]; then rm -rf "$SRC"; fi

# ----------------------------- 5. Assemble AppDir -----------------------------
say "Assembling the AppImage folder"
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/lib" "$APPDIR/usr/share/applications" "$APPDIR/usr/bin"
cp -a "$PREFIX/lib/kodi"   "$APPDIR/usr/lib/"
cp -a "$PREFIX/share/kodi" "$APPDIR/usr/share/"
ln -s ../lib/kodi/kodi.bin "$APPDIR/usr/bin/kodi"

# Python runtime used by Kodi's add-ons
PYVER="$(python3 -c 'import sys; print(f"{sys.version_info[0]}.{sys.version_info[1]}")')"
cp -a "/usr/lib/python$PYVER" "$APPDIR/usr/lib/"
rm -rf "$APPDIR/usr/lib/python$PYVER"/{test,idlelib,tkinter,turtledemo,ensurepip}
rm -rf "$APPDIR/usr/lib/python$PYVER"/config-*

# Desktop entry + icon
DESKTOP_SRC="$(ls "$PREFIX"/share/applications/*kodi*.desktop | grep -v standalone | head -n1)"
sed -e 's/^Exec=.*/Exec=kodi/' -e 's/^Icon=.*/Icon=kodi/' -e '/^TryExec=/d' \
  "$DESKTOP_SRC" > "$WORK/kodi.desktop"
ICON_SRC="$(find "$PREFIX/share/icons" -path '*256x256*' -name 'kodi.png' | head -n1)"
[ -n "$ICON_SRC" ] || ICON_SRC="$(find "$PREFIX/share" -name 'kodi*.png' | sort | tail -n1)"
cp "$ICON_SRC" "$WORK/kodi.png"

# HTTPS fix: each distro keeps its certificate file in a different place, so the
# launcher links this computer's one into Kodi's data folder, and Kodi is told to use it.
cat > "$APPDIR/usr/share/kodi/system/advancedsettings.xml" <<'EOF'
<advancedsettings>
  <network>
    <catrustfile>special://home/system-ca-bundle.pem</catrustfile>
  </network>
</advancedsettings>
EOF

# Launcher
cat > "$WORK/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
export KODI_HOME="$HERE/usr/share/kodi"
export KODI_BIN_HOME="$HERE/usr/lib/kodi"
export PYTHONHOME="$HERE/usr"
mkdir -p "$HOME/.kodi"
for f in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt \
         /etc/ssl/ca-bundle.pem /etc/pki/tls/cacert.pem /etc/ssl/cert.pem; do
  if [ -f "$f" ]; then
    ln -sf "$f" "$HOME/.kodi/system-ca-bundle.pem"
    export SSL_CERT_FILE="$f"
    break
  fi
done
exec "$HERE/usr/lib/kodi/kodi.bin" "$@"
EOF
chmod +x "$WORK/AppRun"

# ----------------------------- 6. Package -------------------------------------
say "Bundling libraries and creating the AppImage"
cd "$WORK"
if [ ! -x linuxdeploy-x86_64.AppImage ]; then
  curl -fL -o linuxdeploy-x86_64.AppImage \
    https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage
  chmod +x linuxdeploy-x86_64.AppImage
fi

# Every Kodi program/library/add-on whose dependencies need bundling
DEPS_ARGS=()
while IFS= read -r -d '' f; do
  DEPS_ARGS+=(--deploy-deps-only "$f")
done < <(find "$APPDIR/usr/lib/kodi" "$APPDIR/usr/lib/python$PYVER/lib-dynload" -type f \
           \( -name '*.so*' -o -name 'kodi.bin' -o -name 'kodi-xrandr' \) -print0)

# Libraries that must come from the computer running it, NOT be bundled:
# graphics drivers & hardware video decoding (so any GPU works), display
# libraries, fonts, and the C++ runtime (newer system drivers need the newer one).
EXCLUDES=(
  'libstdc++.so*' 'libgcc_s.so*'
  'libGL.so*' 'libGLX*' 'libGLdispatch*' 'libOpenGL*' 'libEGL*' 'libGLES*'
  'libgbm*' 'libdrm*' 'libvulkan*' 'libva.so*' 'libva-*' 'libvdpau*'
  'libX11*' 'libxcb*' 'libXext*' 'libXrender*' 'libXfixes*' 'libXrandr*' 'libXi.so*'
  'libwayland-client.so*' 'libwayland-server.so*' 'libwayland-cursor.so*' 'libwayland-egl.so*' 'libfontconfig*' 'libfreetype*' 'libudev*' 'libdbus-1*' 'libasound.so*'
)
EXCL_ARGS=()
for e in "${EXCLUDES[@]}"; do EXCL_ARGS+=(--exclude-library "$e"); done

export APPIMAGE_EXTRACT_AND_RUN=1
export LDAI_OUTPUT="$OUTFILE" OUTPUT="$OUTFILE"
if [ -n "$UPDATE_INFORMATION" ]; then
  export LDAI_UPDATE_INFORMATION="$UPDATE_INFORMATION"
fi
rm -f "$OUTFILE" "$OUTFILE.zsync"
./linuxdeploy-x86_64.AppImage \
  --appdir "$APPDIR" \
  --desktop-file "$WORK/kodi.desktop" \
  --icon-file "$WORK/kodi.png" \
  --custom-apprun "$WORK/AppRun" \
  "${DEPS_ARGS[@]}" "${EXCL_ARGS[@]}" \
  --output appimage

# ----------------------------- Done -------------------------------------------
say "Done: $WORK/$OUTFILE ($(du -h "$WORK/$OUTFILE" | cut -f1))"
echo "Bundled add-ons:"
ls "$APPDIR/usr/lib/kodi/addons" | sed 's/^/  /'
if [ "$ADDON_FAIL" = 1 ]; then
  warn "Some add-ons failed to build and were skipped. Scroll up for 'failed' to see which."
fi
