#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:?Usage: build-armv5.sh <version> <output_dir>}"
OUT_DIR="${2:?Usage: build-armv5.sh <version> <output_dir>}"
SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
TARGET=arm-linux-gnueabi
CPU_FLAGS="-march=armv5te -mtune=xscale -marm"
OPT_FLAGS="-Os -ffunction-sections -fdata-sections"
WORK_DIR="$(mktemp -d)"
SRC_DIR="$WORK_DIR/zapret2"
DEPS_DIR="$WORK_DIR/deps"
LUA_RELEASE=5.5.1
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "$SRC_DIR" "$DEPS_DIR"
curl -fsSL "https://github.com/bol-van/zapret2/releases/download/v${VERSION}/zapret2-v${VERSION}.tar.gz" \
	| tar -xz --strip-components=1 -C "$SRC_DIR"

export CC="$TARGET-gcc"
export LD="$TARGET-ld"
export AR="$TARGET-ar"
export NM="$TARGET-nm"
export STRIP="$TARGET-strip"
export RANLIB="$TARGET-ranlib"
export PKG_CONFIG_PATH="$DEPS_DIR/lib/pkgconfig"

for tool in "$CC" "$LD" "$AR" "$NM" "$STRIP" "$RANLIB"; do
	command -v "$tool" >/dev/null || {
		echo "ERROR: required cross compiler tool not found: $tool" >&2
		exit 1
	}
done

curl -fsSL "https://www.lua.org/ftp/lua-${LUA_RELEASE}.tar.gz" \
	| tar -xz -C "$WORK_DIR"
(
	cd "$WORK_DIR/lua-${LUA_RELEASE}"
	make -j"$(nproc)" \
		CC="$CC" \
		AR="$AR rc" \
		CFLAGS="$CPU_FLAGS $OPT_FLAGS" \
		LDFLAGS="-Wl,--gc-sections" \
		linux
	make install \
		INSTALL_TOP="$DEPS_DIR" \
		INSTALL_BIN="$DEPS_DIR/bin" \
		INSTALL_INC="$DEPS_DIR/include/lua5.5" \
		INSTALL_LIB="$DEPS_DIR/lib"
)

for lib in libnfnetlink-1.0.2 libmnl-1.0.5 libnetfilter_queue-1.0.5; do
	case "$lib" in
		libnfnetlink-*)
			url="https://www.netfilter.org/pub/libnfnetlink/${lib}.tar.bz2"
			;;
		libmnl-*)
			url="https://www.netfilter.org/pub/libmnl/${lib}.tar.bz2"
			;;
		libnetfilter_queue-*)
			url="https://www.netfilter.org/pub/libnetfilter_queue/${lib}.tar.bz2"
			;;
	esac
	curl -fsSL "$url" | tar -xj -C "$WORK_DIR"
	(
		cd "$WORK_DIR/$lib"
		CFLAGS="$CPU_FLAGS $OPT_FLAGS" \
		LDFLAGS="-Wl,--gc-sections" \
			./configure \
				--prefix= \
				--host="$TARGET" \
				--enable-static \
				--disable-shared \
				--disable-dependency-tracking
		make -j"$(nproc)" install DESTDIR="$DEPS_DIR"
	)
	pkg="${lib%-*}"
	sed -i "s|^prefix=.*|prefix=$DEPS_DIR|" "$DEPS_DIR/lib/pkgconfig/$pkg.pc"
done

curl -fsSL https://github.com/madler/zlib/archive/refs/tags/v1.3.1.tar.gz \
	| tar -xz -C "$WORK_DIR"
(
	cd "$WORK_DIR/zlib-1.3.1"
	CFLAGS="$CPU_FLAGS $OPT_FLAGS" ./configure --prefix= --static
	make -j"$(nproc)" install DESTDIR="$DEPS_DIR"
)

install -Dm644 -t "$DEPS_DIR/include/sys" \
	/usr/include/x86_64-linux-gnu/sys/queue.h \
	/usr/include/sys/capability.h

UPSTREAM_HASH="$(sed -n 's/^PKG_SOURCE_VERSION:=//p' \
	"$SCRIPT_DIR/../zapret2/Makefile")"
if [ -z "$UPSTREAM_HASH" ]; then
	echo "ERROR: PKG_SOURCE_VERSION missing from zapret2/Makefile" >&2
	exit 1
fi

(
	cd "$SRC_DIR"
	OPTIMIZE=-Os \
	CFLAGS="-DZAPRET_GH_VER=${VERSION} -DZAPRET_GH_HASH=${UPSTREAM_HASH} -static-libgcc -I${DEPS_DIR}/include ${CPU_FLAGS}" \
	LDFLAGS="-L${DEPS_DIR}/lib" \
		make -j"$(nproc)" \
			CFLAGS_PIC= \
			LDFLAGS_PIE=-static \
			LUA_JIT=0 \
			LUA_VER=5.5 \
			LUA_CFLAGS="-I${DEPS_DIR}/include/lua5.5" \
			LUA_LIB="-L${DEPS_DIR}/lib -llua"
)

mkdir -p "$OUT_DIR"
for binary in nfqws2 ip2net mdig; do
	binary_path="$SRC_DIR/binaries/my/$binary"
	header="$("$TARGET-readelf" -h "$binary_path")"
	if ! grep -q 'Machine:.*ARM' <<< "$header" ||
		! grep -q 'Flags:.*Version5 EABI, soft-float ABI' <<< "$header" ||
		"$TARGET-readelf" -l "$binary_path" | grep -q 'INTERP'; then
		echo "ERROR: $binary is not a static ARM EABI5 soft-float binary" >&2
		exit 1
	fi
	install -m755 "$binary_path" "$OUT_DIR/$binary"
done
