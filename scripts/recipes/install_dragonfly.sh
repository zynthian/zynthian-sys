#!/bin/bash
set -e

#REQUIRE: libx11-dev libgl1-mesa-dev libjack-jackd2-dev

DRAGONFLY_RELEASE=3.2.10

cd $ZYNTHIAN_PLUGINS_SRC_DIR
if [ -d "dragonfly-reverb" ]; then
	rm -rf "dragonfly-reverb"
fi

git clone --recurse-submodules https://github.com/michaelwillis/dragonfly-reverb.git
cd dragonfly-reverb
git checkout $DRAGONFLY_RELEASE
git submodule update --init --recursive

# 3.0.0 forced -msse -msse2 in common/Makefile.mk, which does not build on ARM, and this recipe patched it out.
# Since 3.2.x the flags come from DPF and are set only on x86, so no patch is needed.
make -j 4
cp -rp bin/*.lv2 $ZYNTHIAN_PLUGINS_DIR/lv2

cd ..
rm -rf "dragonfly-reverb"
