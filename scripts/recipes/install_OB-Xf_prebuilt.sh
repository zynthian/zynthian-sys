#!/bin/bash

BASE_DOWNLOAD_URL="https://github.com/surge-synthesizer/OB-Xf/releases/download/v1.1.0"

# Install plugin binary

if [ ${MACHINE_HW_NAME} = "aarch64" ]; then
    #FILENAME="ob-xf-Linux-ubuntu24.04-arm64-2026-09-30-b08ffb6.zip"
    #FILENAME="ob-xf-Linux-aarch64-2026-11-17-e03452f.zip"
    FILENAME="ob-xf-Linux-aarch64-v1.1.0.zip"
elif [ ${MACHINE_HW_NAME} = "x86_64" ]; then
    #FILENAME="ob-xf-Linux-2026-11-17-e03452f.zip"
    FILENAME="ob-xf-Linux-v1.1.0.zip"
else
    echo "Platform ${MACHINE_HW_NAME} not supported!"
    exit
fi

cd $ZYNTHIAN_PLUGINS_DIR || exit 1
wget "$BASE_DOWNLOAD_URL/$FILENAME"
if [ ! -f "$FILENAME" ]; then
    exit 1
fi
unzip "$FILENAME"
rm -rf "./lv2/OB-Xf.lv2"
mv "./obxf_products/OB-Xf.lv2" "./lv2"
mv "./obxf_products/LICENSE" "./lv2/OB-Xf.lv2"
mv "./obxf_products/Readme.txt" "./lv2/OB-Xf.lv2"
rm -rf "./obxf_products"
rm -f "$FILENAME"

# Install assets
#FILENAME="ob-xf-assets-2026-09-30-b08ffb6.zip"
#FILENAME="ob-xf-assets-2026-11-17-e03452f.zip"
FILENAME="ob-xf-assets-v1.1.0.zip"
cd "/usr/local/share" || exit 1
wget "$BASE_DOWNLOAD_URL/$FILENAME"
if [ ! -f "$FILENAME" ]; then
    exit 1
fi
# Remove old assets
assets_dir="Surge Synth Team/OB-Xf"
if [ -d "$assets_dir" ]; then
	rm -rf "$assets_dir/Themes"
	rm -rf "$assets_dir/Patches"
fi
unzip "$FILENAME"
rm -f "$FILENAME"
