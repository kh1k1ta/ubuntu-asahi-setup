#!/usr/bin/env bash
set -euo pipefail

# GNOME Wayland + IBus 環境で、スリープ/復帰後に mozc の IME ON/OFF が効かなくなる問題を修正するスクリプトです。
# 復帰時に gnome-shell <-> ibus のエンジン紐付けがズレるため、入力ソースを選び直すまでキー入力が mozc エンジンに届かなくなります。
# これを回避するため、復帰フックを用意します。

# グラフィカルセッションを再同期する対象ユーザー (インストール時のユーザー)。
TARGET_USER="${SUDO_USER:-$USER}"

HOOK_PATH=/usr/lib/systemd/system-sleep/ibus-mozc-resume

sudo tee "$HOOK_PATH" >/dev/null <<EOF
#!/bin/bash
# 復帰後に IBus エンジンを選び直し、mozc のIME ON/OFFを復活させる。
case "\$1" in
  post)
    user="${TARGET_USER}"
    uid="\$(id -u "\$user")" || exit 0
    export XDG_RUNTIME_DIR="/run/user/\$uid"
    export DBUS_SESSION_BUS_ADDRESS="unix:path=\$XDG_RUNTIME_DIR/bus"
    # 一度 US の xkb エンジンに切り替えてから mozc に戻し、紐付けを再同期する。
    runuser -u "\$user" -- ibus engine xkb:us::eng || true
    sleep 0.5
    runuser -u "\$user" -- ibus engine mozc-jp || true
    ;;
esac
EOF

sudo chmod +x "$HOOK_PATH"

echo "ユーザー '${TARGET_USER}' 用の復帰フックを ${HOOK_PATH} に導入しました"
