#!/usr/bin/env bash
set -euo pipefail
# ============================================================================
# dp-alt.sh
#
# Ubuntu Asahi の初期状態から、Apple Silicon (M1/t8103) の USB-C 外部
# DisplayPort 出力を有効化するスクリプト。
#
# 対象: MacBook Air/Pro (M1, 2020), Mac mini (M1), iMac 24" (M1)
#       = apple,j274 / j293 / j313 / j456 / j457 (t8103 ファミリー全機種)
#
# やること:
#   1. ビルド依存パッケージの導入
#   2. Rust ツールチェーンの導入 (GPU ドライバ drm/asahi に必要)
#   3. AsahiLinux/linux fairydust ブランチの取得
#   4. カーネルのビルド (Image + modules + DTBs)
#   5. インストール (modules, Image, DTB, initramfs, GRUB, m1n1)
#
# 前提:
#   - Ubuntu Asahi がインストール済みで、公式カーネルで起動できている
#   - インターネット接続がある
#   - sudo が使える
#
# 実行方法:
#   chmod +x setup-dp-altmode.sh
#   ./setup-dp-altmode.sh
#
# DP 出力ポート: 本体左側・手前の USB-C ポート (typec1)
# ============================================================================


# ---------- 設定 ----------

REPO_URL="https://github.com/AsahiLinux/linux.git"
BRANCH="fairydust"
KERNEL_LOCALVERSION="-asahi-fairydust-dp"
BUILD_DIR="${BUILD_DIR:-$HOME/build/linux-fairydust-dp}"
JOBS=$(nproc)

# ---------- ユーティリティ ----------

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

info()  { echo -e "${CYAN}[INFO]${NC}  $*"; }
ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
err()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }
die()   { err "$@"; exit 1; }

step_banner() {
    echo
    echo -e "${GREEN}════════════════════════════════════════════════════════════${NC}"
    echo -e "${GREEN}  $*${NC}"
    echo -e "${GREEN}════════════════════════════════════════════════════════════${NC}"
    echo
}

confirm_reboot() {
    echo
    echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${YELLOW}  全工程完了！${NC}"
    echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo
    echo "  再起動後、GRUB メニューで以下を選択してください："
    echo
    echo "    Advanced options for Ubuntu"
    echo "      → Ubuntu, with Linux ${KERNEL_RELEASE}"
    echo
    echo "  起動後の確認コマンド:"
    echo "    uname -r                                # ${KERNEL_RELEASE} であること"
    echo "    ls /dev/dri/renderD128                   # GPU が有効"
    echo "    cat /sys/class/drm/card*-DP-*/status     # DP 接続時 connected"
    echo
    echo "  外部ディスプレイは 左前の USB-C ポート に接続してください。"
    echo
    read -rp "  今すぐ再起動しますか? [y/N]: " ans
    if [[ "${ans,,}" == "y" ]]; then
        sudo reboot
    else
        info "手動で再起動してください: sudo reboot"
    fi
}

# ---------- 事前チェック ----------

step_banner "Step 0: 事前チェック"

[[ "$(uname -m)" == "aarch64" ]] || die "このスクリプトは aarch64 (ARM64) 環境専用です"
command -v apt >/dev/null || die "apt が見つかりません (Ubuntu/Debian 系専用)"
[[ -f /usr/bin/update-m1n1 ]] || die "update-m1n1 が見つかりません (Ubuntu Asahi 専用)"

ok "Ubuntu Asahi (aarch64) を確認"

# ---------- Step 1: ビルド依存パッケージ ----------

step_banner "Step 1: ビルド依存パッケージの導入"

BUILD_DEPS=(
    build-essential bc bison flex libssl-dev gawk
    clang llvm libclang-dev lld
    device-tree-compiler
    libelf-dev
    zstd
    git curl
)

info "必要パッケージ: ${BUILD_DEPS[*]}"
sudo apt update
sudo apt install -y "${BUILD_DEPS[@]}"
ok "ビルド依存パッケージ導入完了"

# ---------- Step 2: Rust ツールチェーン ----------

step_banner "Step 2: Rust ツールチェーン導入 (GPU ドライバに必要)"

if command -v rustc &>/dev/null && command -v bindgen &>/dev/null; then
    info "rustc $(rustc --version) が既にインストール済み"
    info "bindgen $(bindgen --version) が既にインストール済み"
else
    if command -v rustup &>/dev/null; then
        info "rustup は既にインストール済み、更新します"
        rustup update
    else
        info "rustup をインストール中..."
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    fi

    # shellcheck source=/dev/null
    [ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

    rustup component add rust-src

    if ! command -v bindgen &>/dev/null; then
        info "bindgen をインストール中..."
        cargo install --locked bindgen-cli
    fi
fi

# shellcheck source=/dev/null
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

ok "Rust: $(rustc --version)"
ok "bindgen: $(bindgen --version)"

# ---------- Step 3: ソース取得 ----------

step_banner "Step 3: fairydust ブランチの取得"

if [[ -d "${BUILD_DIR}/.git" ]]; then
    info "既存リポジトリを更新: ${BUILD_DIR}"
    cd "${BUILD_DIR}"
    git fetch origin "${BRANCH}"
    git checkout "${BRANCH}"
    git reset --hard "origin/${BRANCH}"
else
    info "クローン中 (shallow): ${REPO_URL} → ${BUILD_DIR}"
    mkdir -p "$(dirname "${BUILD_DIR}")"
    git clone --depth=1 --branch "${BRANCH}" "${REPO_URL}" "${BUILD_DIR}"
    cd "${BUILD_DIR}"
fi

ok "ソース取得完了: $(git log --oneline -1)"

# ---------- Step 4: カーネル設定 ----------

step_banner "Step 4: カーネル設定"

# バージョン名を固定して "+" サフィックスを防ぐ
#   setlocalversion は .scmversion があるとその中身をそのまま使う
#   → uname -r = "6.19.11-asahi-fairydust-dp" のように綺麗な名前になる
echo "${KERNEL_LOCALVERSION}" > .scmversion
info "バージョンサフィックス固定: ${KERNEL_LOCALVERSION}"

# 実行中カーネルの .config をベースにする (Ubuntu Asahi のフル設定)
RUNNING_CONFIG="/boot/config-$(uname -r)"
if [[ -f "${RUNNING_CONFIG}" ]]; then
    info "ベース config: ${RUNNING_CONFIG}"
    cp "${RUNNING_CONFIG}" .config
else
    warn "${RUNNING_CONFIG} が見つかりません、defconfig を使います"
    make ARCH=arm64 defconfig
fi

# asahi.config フラグメントをマージ (CONFIG_RUST=y, CONFIG_DRM_ASAHI=m 等)
if [[ -f arch/arm64/configs/asahi.config ]]; then
    info "asahi.config をマージ (GPU/Rust/Apple デバイスドライバ有効化)"
    ./scripts/kconfig/merge_config.sh -m .config arch/arm64/configs/asahi.config
else
    warn "asahi.config が見つかりません、手動で Rust/GPU を有効化します"
    ./scripts/config --enable CONFIG_RUST
    ./scripts/config --module CONFIG_DRM_ASAHI
fi

# Ubuntu の .config は Canonical 署名証明書を指している
#   CONFIG_SYSTEM_TRUSTED_KEYS="debian/canonical-certs.pem"
#   CONFIG_SYSTEM_REVOCATION_KEYS="debian/canonical-revoked-certs.pem"
# これらのファイルはカーネルソースツリーに存在しないため、
# certs ターゲットが Error 2 で失敗する。自前ビルドでは不要なので空にする。
info "Canonical 署名証明書の参照を解除 (certs ビルド失敗の回避)"
./scripts/config --set-str SYSTEM_TRUSTED_KEYS ""
./scripts/config --set-str SYSTEM_REVOCATION_KEYS ""

make ARCH=arm64 LLVM=1 olddefconfig

# 確認
KERNEL_RELEASE=$(make -s LLVM=1 kernelrelease)
info "カーネルリリース名: ${KERNEL_RELEASE}"

# 重要な設定の検証
CHECKS=(
    "CONFIG_RUST=y"
    "CONFIG_DRM_ASAHI=m"
    "CONFIG_DRM_APPLE=m"
    "CONFIG_NVME_APPLE=m"
    "CONFIG_PHY_APPLE_ATC=m"
)
for check in "${CHECKS[@]}"; do
    key="${check%%=*}"
    val="${check#*=}"
    actual=$(grep "^${key}=" .config | head -1 | cut -d= -f2)
    if [[ "${actual}" == "${val}" ]]; then
        ok "${check}"
    else
        die "${key} が期待値 ${val} ではなく ${actual:-未設定} です"
    fi
done

# Rust がカーネルビルドシステムから見えるか最終確認
if make ARCH=arm64 LLVM=1 rustavailable 2>/dev/null; then
    ok "make rustavailable: Rust is available!"
else
    err "make rustavailable の出力:"
    make ARCH=arm64 LLVM=1 rustavailable 2>&1 || true
    die "Rust がカーネルビルドシステムに認識されていません"
fi

# ---------- Step 5: ビルド ----------

step_banner "Step 5: カーネルビルド (Image + modules + DTBs)"

info "並列ジョブ数: ${JOBS}"
info "これには時間がかかります（M1 で 30〜60 分程度）..."
echo

make ARCH=arm64 LLVM=1 -j"${JOBS}" Image modules dtbs

ok "ビルド完了"

# 成果物の確認
[[ -f arch/arm64/boot/Image ]] || die "Image が見つかりません"
ASAHI_KO=$(find drivers/gpu/drm/asahi -name 'asahi.ko' 2>/dev/null | head -1)
[[ -n "${ASAHI_KO}" ]] || die "asahi.ko (GPU ドライバ) がビルドされていません"
[[ -f arch/arm64/boot/dts/apple/t8103-j313.dtb ]] || die "t8103-j313.dtb が見つかりません"

ok "Image:     arch/arm64/boot/Image"
ok "GPU:       ${ASAHI_KO}"
ok "DTB (j313): arch/arm64/boot/dts/apple/t8103-j313.dtb"

# DTB に DP ハックが入っているか検証
#   注意: `dtc ... | grep -q` を `set -o pipefail` 下で使うと、
#   dtc の出力 (約 85KB) がパイプバッファ (64KB) を超える一方で
#   grep -q が前半のマッチで即終了するため、dtc が SIGPIPE (終了 141) で死に、
#   pipefail がこれを失敗扱いにして「displayport が見つかりません」と誤判定する。
#   → dtc の出力を一度変数に受けてから grep し、パイプ自体を無くす。
DTB_DTS=$(dtc -I dtb -O dts arch/arm64/boot/dts/apple/t8103-j313.dtb 2>/dev/null || true)
if grep -q 'displayport' <<<"${DTB_DTS}"; then
    ok "DTB に displayport 配線あり"
else
    die "DTB に displayport が見つかりません。t8103-jxxx.dtsi の ENABLE_DCPEXT_TYPEC を確認してください"
fi

# ---------- Step 6: インストール ----------

step_banner "Step 6: インストール"

info "--- modules_install ---"
sudo make ARCH=arm64 LLVM=1 modules_install
ok "モジュール → /lib/modules/${KERNEL_RELEASE}/"

info "--- Image ---"
sudo cp arch/arm64/boot/Image "/boot/vmlinuz-${KERNEL_RELEASE}"
ok "Image → /boot/vmlinuz-${KERNEL_RELEASE}"

info "--- DTB (update-m1n1 用) ---"
# update-m1n1 は /lib/firmware/<最大バージョン>/device-tree/apple/ から DTB を読む
# fairydust は公式カーネルよりバージョンが低い (6.19 < 7.0) ので、
# 公式カーネルのディレクトリに DP ハック入り DTB を上書きする
FIRMWARE_DIR=$(/bin/ls -d /lib/firmware/*/device-tree 2>/dev/null | sort -rV | head -1)
if [[ -z "${FIRMWARE_DIR}" ]]; then
    die "firmware device-tree ディレクトリが見つかりません"
fi
DTB_DIR="${FIRMWARE_DIR}/apple"
info "DTB 設置先: ${DTB_DIR}"

# t8103 全機種のバックアップと上書き
for dtb in arch/arm64/boot/dts/apple/t8103-j*.dtb; do
    name=$(basename "${dtb}")
    target="${DTB_DIR}/${name}"
    if [[ -f "${target}" && ! -f "${target}.orig-pre-dp" ]]; then
        sudo cp "${target}" "${target}.orig-pre-dp"
        info "バックアップ: ${name} → ${name}.orig-pre-dp"
    fi
    sudo cp "${dtb}" "${target}"
    ok "DTB: ${name}"
done

info "--- update-m1n1 (DTB を boot.bin に焼き込み) ---"
sudo update-m1n1
ok "boot.bin 更新完了"

info "--- initramfs ---"
sudo update-initramfs -c -k "${KERNEL_RELEASE}"
ok "initramfs → /boot/initrd.img-${KERNEL_RELEASE}"

info "--- GRUB ---"
sudo update-grub
ok "GRUB 更新完了"

# 最終確認
echo
info "インストール済みファイル:"
ls -lh "/boot/vmlinuz-${KERNEL_RELEASE}" "/boot/initrd.img-${KERNEL_RELEASE}" 2>/dev/null
echo
info "GRUB エントリ:"
grep -o "with Linux ${KERNEL_RELEASE}[^']*" /boot/grub/grub.cfg 2>/dev/null | head -2 || true

# ---------- 完了 ----------

confirm_reboot
