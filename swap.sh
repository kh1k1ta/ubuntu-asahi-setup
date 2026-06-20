#!/usr/bin/env bash
set -euo pipefail

# swap.sh ファイルシステム上にスワップ領域を作成する。
# 16GBのファイルを作成（適当に容量を変更）
sudo fallocate -l 16G /swapfile        
sudo chmod 600 /swapfile               
sudo mkswap /swapfile                  
sudo swapon /swapfile                  
swapon --show && free -h
# 永続化
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab

