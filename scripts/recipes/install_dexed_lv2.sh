#!/bin/bash

cd "$ZYNTHIAN_PLUGINS_SRC_DIR" || exit 1
if [ -d "dexed.lv2" ]; then
	rm -rf "dexed.lv2"
fi

git clone https://github.com/dcoredump/dexed.lv2
# Dexed's engine pointer starts uninitialised: a crash on the first note when the heap is not clean
git -C dexed.lv2 apply "$ZYNTHIAN_RECIPE_DIR/patches/dexed-controllers-core-null.patch" || exit 1
cd dexed.lv2/src || exit 1
# Replace "lvtk-plugin-2" by "lvtk-plugin-1" in Makefile: lvtk 1's plugin library holds lv2_descriptor
# ("lvtk-1" is the headers only, and builds a dexed.so that no host can load)
sed -i "s/lvtk-plugin-2/lvtk-plugin-1/g" Makefile
make -j 3
make install
cd ../..

rm -rf "dexed.lv2"
