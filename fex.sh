#!/usr/bin/env bash
set -euo pipefail

# Asahi Ubuntu に FEX-emu (x86/x86-64 -> ARM64 のユーザー空間エミュレーション) をインストールします。これにより Apple Silicon 上で x86 のゲーム/アプリを動かせるようになります。
# 構成:
#   - fex-emu PPA: FEX エミュレーター本体。
#   - x86-64 版 Ubuntu の RootFS: FEX がエミュレートしたバイナリを動かす土台。
# Steam (asahi-gaming PPA の ARM64 版) が必要な場合は先に steam.sh を実行してください。

ROOTFS_VERSION=Ubuntu_26_04
ROOTFS_TARBALL=Stage2_ubuntu-base-26.04-base-amd64.tar.gz
ROOTFS_URL="https://kernelpanik.net/content/images/${ROOTFS_TARBALL}"
ROOTFS_DIR="${HOME}/.fex-emu/RootFS/${ROOTFS_VERSION}"
DOWNLOAD_DIR="${HOME}/Downloads"

sudo apt update
sudo apt install -y socat

# --- FEX-emu ---
sudo add-apt-repository -y ppa:fex-emu/fex
sudo apt update
sudo apt install -y fex-emu-armv8.4

# --- FEX x86-64 RootFS ---
mkdir -p "$DOWNLOAD_DIR" "$ROOTFS_DIR"
wget -O "${DOWNLOAD_DIR}/${ROOTFS_TARBALL}" "$ROOTFS_URL"
tar -xvzf "${DOWNLOAD_DIR}/${ROOTFS_TARBALL}" -C "$ROOTFS_DIR"

# FEXConfig は RootFS を選択/確認するための対話式 UI です。このスクリプトの完了後に、自分で実行してください (最後の手動ステップとして残してあります):
echo
echo "完了しました。次に 'FEXConfig' を実行して RootFS (${ROOTFS_VERSION}) を選択してください。"
