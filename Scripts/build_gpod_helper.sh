#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="/tmp/libgpod-build"
SRC_DIR="$WORK_DIR/libgpod-0.8.3"
OUT_BIN="$ROOT_DIR/Resources/bin/ipodtune-gpod"

export PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig:/opt/homebrew/share/pkgconfig:${PKG_CONFIG_PATH:-}"

mkdir -p "$WORK_DIR" "$ROOT_DIR/Resources/bin"

if [[ ! -d "$SRC_DIR/src" ]]; then
  echo "▶ 正在下载 libgpod 0.8.3 源码与现代编译补丁..."
  cd "$WORK_DIR"
  curl -sSL "http://deb.debian.org/debian/pool/main/libg/libgpod/libgpod_0.8.3.orig.tar.bz2" -o libgpod-0.8.3.tar.bz2
  tar -xjf libgpod-0.8.3.tar.bz2

  cd "$SRC_DIR"
  for p in \
    libgpod-0.8.3-libplist-2.2.patch \
    libgpod-0.8.3-libplist-2.3.patch \
    libgpod-0.8.3-implicit-int.patch \
    libgpod-0.8.3-pointer-types.patch
  do
    curl -sSL "https://gitlab.archlinux.org/archlinux/packaging/packages/libgpod/-/raw/main/$p" -o "$WORK_DIR/$p"
    patch -p1 -N -i "$WORK_DIR/$p" || true
  done
fi

cat > "$SRC_DIR/config.h" <<'CFG'
#define PACKAGE "libgpod"
#define VERSION "0.8.3"
#define GETTEXT_PACKAGE "libgpod"
#define HAVE_ZLIB 1
#define HAVE_LIBXML 1
#define HAVE_GDKPIXBUF 1
#define HAVE_LOCALTIME_R 1
#define HAVE_STRUCT_TM_TM_GMTOFF 1
#define HAVE_UNISTD_H 1
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_STRING_H 1
#define HAVE_STDLIB_H 1
#define HAVE_G_INT64_EQUAL 1
#define HAVE_G_INT64_HASH 1
#define LIBGPOD_BLOB_DIR "/opt/homebrew/lib/libgpod"
CFG

CFLAGS_DEPS="$(pkg-config --cflags glib-2.0 gobject-2.0 gmodule-2.0 gdk-pixbuf-2.0 libplist-2.0 sqlite3 libxml-2.0 libusb-1.0)"
LIBS_DEPS="$(pkg-config --libs glib-2.0 gobject-2.0 gmodule-2.0 gdk-pixbuf-2.0 libplist-2.0 sqlite3 libxml-2.0 libusb-1.0) -lz"

OBJ_DIR="$WORK_DIR/obj"
mkdir -p "$OBJ_DIR"

echo "▶ 正在编译 libgpod 0.8.3 核心目标文件..."
C_FILES=(
  db-artwork-debug.c
  db-artwork-parser.c
  db-artwork-writer.c
  db-image-parser.c
  db-parse-context.c
  itdb_artwork.c
  itdb_chapterdata.c
  itdb_device.c
  itdb_hash58.c
  itdb_hash72.c
  itdb_hashAB.c
  itdb_itunesdb.c
  itdb_photoalbum.c
  itdb_playlist.c
  itdb_plist.c
  itdb_sqlite.c
  itdb_sysinfo_extended_parser.c
  itdb_thumb.c
  itdb_track.c
  itdb_tzinfo.c
  itdb_zlib.c
  ithumb-writer.c
  pixmaps.c
  rijndael.c
)

OBJS=()
for f in "${C_FILES[@]}"; do
  obj="$OBJ_DIR/${f%.c}.o"
  OBJS+=("$obj")
  if [[ ! -f "$obj" || "$SRC_DIR/src/$f" -nt "$obj" ]]; then
    clang -O2 -fPIC -DHAVE_CONFIG_H \
      -I"$SRC_DIR" -I"$SRC_DIR/src" \
      $CFLAGS_DEPS \
      -Wno-deprecated-declarations -Wno-incompatible-pointer-types -Wno-implicit-int -Wno-pointer-sign \
      -c "$SRC_DIR/src/$f" -o "$obj"
  fi
done

ar rcs "$WORK_DIR/libgpod.a" "${OBJS[@]}"

echo "▶ 正在编译并链接 ipodtune-gpod..."
clang -O2 \
  -I"$SRC_DIR" -I"$SRC_DIR/src" \
  $CFLAGS_DEPS \
  -Wno-deprecated-declarations \
  "$ROOT_DIR/Tools/ipodtune-gpod.c" "$WORK_DIR/libgpod.a" \
  $LIBS_DEPS \
  -framework IOKit -framework CoreFoundation \
  -o "$OUT_BIN"

chmod +x "$OUT_BIN"
echo "✔ 已成功生成: $OUT_BIN"
