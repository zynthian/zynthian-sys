#!/bin/bash

BASE_URL_DOWNLOAD="https://os.zynthian.org/plugins/aarch64"

cd "$ZYNTHIAN_PLUGINS_DIR/lv2"

wget "$BASE_URL_DOWNLOAD/samplv1.lv2.tar.xz"
tar xfv "samplv1.lv2.tar.xz"
rm -f "samplv1.lv2.tar.xz"
