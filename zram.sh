#!/usr/bin/env bash
set -euo pipefail

# systemd-zram-generator を使って圧縮 RAM スワップ (zram) を構成します。
#
# このマシン (M1 MacBook Air, 8GB) でディスクの swapfile「だけ」にしない理由:
#   - Apple 内蔵 SSD は基板直付けで書き込み寿命 (TBW) に上限があり、ディスクへ
#     激しくスワップすると不可逆に劣化する。zram は RAM 上にあるので SSD への
#     書き込みはゼロ。
#   - zram はスワップしたページを圧縮するため (ここでは zstd で約2〜3倍)、遅い
#     ストレージに退避させるのではなく実質的に使えるメモリが増える。
#   - RAM 速度で動くため、高い vm.swappiness がむしろ有利に働く。
#
# 多層構成: zram を主スワップにし (優先度 100、generator が設定)、既存のディスク
# /swapfile (swap.sh 参照、優先度 -1) は zram が尽きたときの予備として残す。

ZRAM_CONF=/etc/systemd/zram-generator.conf
SYSCTL_CONF=/etc/sysctl.d/99-zram.conf
OLD_SWAPPINESS_CONF=/etc/sysctl.d/99-swappiness.conf

sudo apt update
sudo apt install -y systemd-zram-generator

# zram-size = ram   -> 上限を全 RAM と同じにする (予約ではなく上限。実際に保持した
#                      データ量に比例して、しかも圧縮後の分だけ RAM を消費する)。
# compression-algorithm = zstd -> カーネル既定の lzo-rle より圧縮率が良い。
sudo tee "$ZRAM_CONF" >/dev/null <<'EOF'
[zram0]
zram-size = ram
compression-algorithm = zstd
EOF

# vm.swappiness = 150 -> (低コストで可逆な) zram を積極的に使う。
# vm.page-cluster = 0 -> スワップの先読みを無効化。zram はランダム読み込みが速いので
#                        先読みは無駄になるだけ。
sudo tee "$SYSCTL_CONF" >/dev/null <<'EOF'
vm.swappiness = 150
vm.page-cluster = 0
EOF

# ディスク swapfile 用の古い swappiness=20 設定 (swap.sh 由来) を削除し、上の zram
# 用の値と競合しないようにする。
sudo rm -f "$OLD_SWAPPINESS_CONF"
sudo sysctl --system

# 上の設定を実際に反映させるため zram デバイスを作り直す。注意点:
# systemd-zram-setup@zram0 サービスは oneshot なので、zram0 が既に作成済み
# (例: 起動時に既定値で作られた) の場合、スワップが有効なまま restart しても
# 足りない。先にスワップを切る。
sudo systemctl daemon-reload
if swapon --show=NAME --noheadings | grep -qx /dev/zram0; then
  sudo swapoff /dev/zram0
fi
sudo systemctl restart systemd-zram-setup@zram0.service

# 確認: ALGORITHM=zstd、DISKSIZE が全 RAM とほぼ同じ、zram0 が PRIO 100 であること。
echo "--- zramctl ---"
zramctl
echo "--- swapon --show ---"
swapon --show
