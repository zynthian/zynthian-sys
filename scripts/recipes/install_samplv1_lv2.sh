#!/bin/bash
set -e

#REQUIRE: cmake qt6-base-dev qt6-svg-dev qt6-tools-dev liblo-dev libsndfile1-dev libfftw3-dev librubberband-dev lv2-dev libasound2-dev

# samplv1 as an LV2 plugin, built from rncbc's release.
# 1.5.2 has the fix for freeing an instance while the scheduler thread is busy
# (rncbc/samplv1#50). Debian trixie ships 1.3.1, without it.

SAMPLV1_RELEASE=v1.5.2

cd "$ZYNTHIAN_PLUGINS_SRC_DIR"
if [ -d "samplv1" ]; then
	rm -rf "samplv1"
fi

git clone --branch $SAMPLV1_RELEASE --depth 1 https://github.com/rncbc/samplv1.git
cd samplv1
cmake -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib -DCONFIG_JACK=OFF
cmake --build build -j 2
DESTDIR="$PWD/stage" cmake --install build
mkdir -p "$ZYNTHIAN_PLUGINS_DIR/lv2"
rm -rf "$ZYNTHIAN_PLUGINS_DIR/lv2/samplv1.lv2"
cp -rp stage/usr/lib/lv2/samplv1.lv2 "$ZYNTHIAN_PLUGINS_DIR/lv2/"

cd ..
rm -rf "samplv1"
