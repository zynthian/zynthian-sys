#!/bin/bash

BASE_URL_DOWNLOAD="https://os.zynthian.org/plugins/aarch64"

cd $ZYNTHIAN_PLUGINS_DIR

wget "$BASE_URL_DOWNLOAD/dexed.tar.xz"
tar xfv "dexed.tar.xz"
rm -f "dexed.lv2.tar.xz"

rm -rf "lv2/dexed.lv2"
mv "dexed/dexed.lv2" "lv2"

rm -rf "lv2-presets/dexed-DCDCollection.lv2"
mv "dexed/dexed-DCDCollection.lv2" "lv2-presets"

rm -rf "dexed"
