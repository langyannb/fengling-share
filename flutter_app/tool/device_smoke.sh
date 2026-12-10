#!/usr/bin/env bash
# 真机冒烟：装包 + 截图（SEA-AL00，串行执行）。
#
# 安全约定（2026-12 设备被并发操作压崩后新增，勿删）：
#   - 禁止 pm create-user / switch-user / remove-user：切换用户会让华为整机
#     重启到 HarmonyOS 开机画面，system_server 在并发下会崩。
#   - 禁止 adb reboot：设备上有别人正在用的账号与前台应用。
#   - 装包/截图必须用 flock 串行；多会话共用这台机器，先确认没有别的会话在测。
#   - 不要用 pm clear 清数据来“看登录页”：会登出别人的账号。
#
# 用法：sh flutter_app/tool/device_smoke.sh <apk> <shot.png>
set -eu

ADB="adb -s 192.168.1.4:5555"
APK="${1:?用法: device_smoke.sh <apk> <shot.png>}"
SHOT="${2:?用法: device_smoke.sh <apk> <shot.png>}"

flock /tmp/opencode/sea-al00.lock -c "
  adb connect 192.168.1.4:5555 >/dev/null
  $ADB install -r '$APK'
  $ADB shell am force-stop com.fengling.share
  $ADB shell am start -n com.fengling.share/.MainActivity >/dev/null
  sleep 8
  $ADB exec-out screencap -p > '$SHOT'
"
echo "截图: $SHOT"
