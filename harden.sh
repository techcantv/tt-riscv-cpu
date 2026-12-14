#!/usr/bin/env bash
# Harden one TT tree: harden.sh ext/tt/ttihp   (logs in the tree: cfg.log, harden.log, stats.log)
set -e
cd "$1"
EDA=${EDA:?set EDA to your OSS ASIC env (yosys, openroad, IHP PDK)}
export PATH=$EDA/bin:$PATH
export PDK_ROOT=${PDK_ROOT:-$EDA/share/pdk}
python ./tt/tt_tool.py --create-user-config --pdk ihp-sg13g2 > cfg.log 2>&1
python ./tt/tt_tool.py --harden --no-docker --pdk ihp-sg13g2 > harden.log 2>&1
python ./tt/tt_tool.py --print-stats --pdk ihp-sg13g2 > stats.log 2>&1 || true
python ./tt/tt_tool.py --print-warnings --pdk ihp-sg13g2 > warnings.log 2>&1 || true
