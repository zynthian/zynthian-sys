#!/bin/bash

# fluidplug
cd "$ZYNTHIAN_PLUGINS_SRC_DIR" || exit 1
if [ -d "FluidPlug" ]; then
	rm -rf "FluidPlug"
fi

#git clone https://github.com/falkTX/FluidPlug.git
git clone https://github.com/zynthian/FluidPlug.git
# lv2_instantiate spelled the pre-LV2-1.18 struct tag: gcc 14 refuses the pointer type and builds no FluidPlug.so.
# Applied only while the clone lacks the fix (zynthian/FluidPlug#1), so the recipe works before and after that merge.
patch="$ZYNTHIAN_RECIPE_DIR/patches/fluidplug-lv2-descriptor-type.patch"
if git -C FluidPlug apply --check "$patch" 2>/dev/null; then
	git -C FluidPlug apply "$patch" || exit 1
fi
cd FluidPlug/ || exit 1
sed -i -- 's/-ffast-math -mtune=generic -msse -msse2 -mfpmath=sse -fdata-sections -ffunction-sections//' Makefile.mk
sed -i -- 's/-msse -msse2//' Makefile.mk
sed -i -- 's/^DESTDIR =/DESTDIR =\/zynthian\/zynthian-plugins/' Makefile
sed -i -- 's/^PREFIX  = \/usr//' Makefile
sed -i -- 's/\$(PREFIX)\/lib//' Makefile

# a failed build must not install: make install would copy the first bundle without its FluidPlug.so and stop
make -j 4 || exit 1
make install || exit 1
ldconfig
make distclean

cd ..
rm -rf "FluidPlug"
