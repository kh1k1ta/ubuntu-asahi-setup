#!/usr/bin/env bash
set -euo pipefail

# Ubuntu Asahi に Steam をインストールします。
# kaazoo 氏の asahi-gaming PPA を使い、Apple Silicon 向けに調整されたA64版の Steam と関連ソフトを導入します。
# 構成:
#   - kaazoo 氏の asahi-gaming PPA: Asahi 向けに調整された ARM64 版の Steam 等。
#   - 高めの APT pin (1001): Ubuntu 標準リポジトリより PPA のパッケージを優先します。
#     （標準リポジトリ側が新しくても PPA を使う。意図的にダウングレードを許可）
#
# x86/x86-64 のゲームを FEX-emu で動かしたい場合は fex.sh も実行してください。

sudo apt update

# --- asahi-gaming PPA ---
sudo add-apt-repository -y ppa:kaazoo/asahi-gaming

# PPA を Ubuntu 標準リポジトリより優先する (1001 > 1000 でダウングレードも許可)。
sudo tee /etc/apt/preferences.d/asahi-gaming >/dev/null <<'EOF'
Package: *
Pin: release o=LP-PPA-kaazoo-asahi-gaming
Pin-Priority: 1001
EOF

# --- Steam ---
sudo apt update
sudo apt install -y steam
