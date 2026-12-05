#!/bin/bash

# Aether reverb (LV2, http://github.com/Dougal-s/Aether)
#  aarch64 => zynMI build (mi_aether.lv2, also installed by install_zynMI_prebuilt.sh)
#  x86_64 => upstream release

cd "$ZYNTHIAN_PLUGINS_DIR/lv2"
rm -rf ./Aether.lv2 ./aether.lv2 ./mi_aether.lv2

if [ "${MACHINE_HW_NAME}" = "aarch64" ]; then
	FILENAME="zynMI.zip"
	wget "https://github.com/PatttF/zynMI/releases/download/BraidsPlaitsMarbles/$FILENAME"
	unzip -o "$FILENAME" "mi_aether.lv2/*"
	rm -f "$FILENAME"
elif [ "${MACHINE_HW_NAME}" = "x86_64" ]; then
	VERSION="v1.2.1"
	FILENAME="Aether-$VERSION-Linux.tar.xz"
	wget "https://github.com/Dougal-s/Aether/releases/download/$VERSION/$FILENAME"
	tar xfv "$FILENAME"
	rm -f "$FILENAME"
else
	echo "Platform ${MACHINE_HW_NAME} not supported!"
	exit
fi
