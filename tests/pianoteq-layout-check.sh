#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
#******************************************************************************
# config/lv2/zynthian-pianoteq-layout.lv2, the data that gives Pianoteq 9's
# LV2 parameters the order of the native engine's pt_ctrl_map: it names the
# plugin, declares none (a menu lists nothing more), holds no code, and every
# row it orders is a parameter pt_ctrl_map names, once.
#
#   tests/pianoteq-layout-check.sh [path/to/pt_ctrl_map's zynthian_engine_pianoteq.py]
#******************************************************************************

HERE=$(cd "$(dirname "$0")" && pwd)
B=$HERE/../config/lv2/zynthian-pianoteq-layout.lv2
ENGINE=${1:-}

fails=0
ok() { echo "ok   $*"; }
bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { local what=$1; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }

check "the manifest names Pianoteq 9's plugin URI" grep -q '^<https://www.modartt.com/lv2/Pianoteq9>' "$B/manifest.ttl"
check "the manifest points at layout.ttl" grep -q 'rdfs:seeAlso <layout.ttl>' "$B/manifest.ttl"
check "the manifest declares no plugin" bash -c "! grep -q 'lv2:Plugin' '$B/manifest.ttl'"
# the word is how the adapter tells a data bundle from a plugin's: it must not appear in the manifest, even in a comment
check "the manifest holds no code (the word of lv2:binary appears nowhere in it)" bash -c "! grep -q 'binary' '$B/manifest.ttl'"
for f in manifest.ttl layout.ttl; do
    check "$f carries the SPDX and Copyright headers" bash -c "sed -n 1,2p '$B/$f' | grep -q SPDX-License-Identifier && sed -n 1,3p '$B/$f' | grep -q 'Copyright (C)'"
done
rows=$(grep -c '^plug:[a-z0-9_]* lv2:displayPriority [0-9]* \.$' "$B/layout.ttl")
check "layout.ttl has one displayPriority row per line, none twice ($rows rows)" \
    bash -c "[ $rows -gt 100 ] && [ \$(grep -o '^plug:[a-z0-9_]*' '$B/layout.ttl' | sort | uniq -d | wc -l) -eq 0 ] && [ \$(grep -o 'displayPriority [0-9][0-9]* \.\$' '$B/layout.ttl' | sort | uniq -d | wc -l) -eq 0 ]"
check "the first row is Volume, then Condition, Dynamics, Post Effect Gain" \
    bash -c "grep '^plug:' '$B/layout.ttl' | head -4 | cut -d' ' -f1 | tr '\n' ' ' | grep -qx 'plug:volume plug:condition plug:dynamics plug:post_effect_gain '"
if [ -n "$ENGINE" ]; then
    # every row is a pt_ctrl_map key, in its order (a hyphen of the engine's key is the URI's underscore)
    want=$(python3 -W ignore -I - "$ENGINE" <<'PY'
import ast, sys
tree = ast.parse(open(sys.argv[1]).read())
for n in tree.body:
    if isinstance(n, ast.Assign) and any(getattr(t, 'id', '') == 'pt_ctrl_map' for t in n.targets):
        for k in n.value.keys:
            print('plug:' + ast.literal_eval(k).replace('-', '_'))
PY
)
    have=$(grep -o '^plug:[a-z0-9_]*' "$B/layout.ttl")
    check "the rows are pt_ctrl_map's, in its order (output_mode names no Pianoteq 9 parameter)" \
        test "$(grep -vx 'plug:output_mode' <<<"$want" | grep -xFf <(echo "$have"))" = "$have"
fi
[ "$fails" -eq 0 ] && echo "pianoteq-layout-check ok" || { echo "pianoteq-layout-check FAILED ($fails)"; exit 1; }
