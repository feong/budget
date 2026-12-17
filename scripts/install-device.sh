#!/bin/bash
# 构建 Leave a Bite 并安装到已连接的 iPhone。装的是开了优化的 Release 版，和 Debug 版共用同一个账本。
# 用法：
#   scripts/install-device.sh              # 装到当前唯一一台已连接的 iPhone，并启动
#   scripts/install-device.sh <UDID>       # 指定设备
#   scripts/install-device.sh --no-launch  # 只安装，不启动
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ ! -d /Applications/Xcode.app/Contents/Developer ]; then
  echo "找不到 /Applications/Xcode.app，请先安装 Xcode。" >&2
  exit 1
fi
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "找不到 xcodegen。需要 XcodeGen 2.42 以上。" >&2
  exit 1
fi

if [ ! -f Config/Local.xcconfig ]; then
  echo "缺少 Config/Local.xcconfig。先复制 Config/Local.xcconfig.example，填上自己的团队和前缀。" >&2
  exit 1
fi

LAUNCH=1
WANTED=""
for arg in "$@"; do
  case "$arg" in
    --no-launch) LAUNCH=0 ;;
    -h|--help)
      sed -n '2,6p' "$0"
      exit 0
      ;;
    -*)
      echo "不认识的参数：$arg" >&2
      exit 1
      ;;
    *)
      if [ -n "$WANTED" ]; then
        echo "只能指定一个设备 UDID。" >&2
        exit 1
      fi
      WANTED="$arg"
      ;;
  esac
done

DEVICE_JSON="$(mktemp -t leaveabite-devices)"
trap 'rm -f "$DEVICE_JSON"' EXIT
xcrun devicectl list devices --json-output "$DEVICE_JSON" >/dev/null

DEVICE="$(python3 - "$DEVICE_JSON" "$WANTED" << 'PY'
import json, sys

path, wanted = sys.argv[1], sys.argv[2]
devices = json.load(open(path)).get("result", {}).get("devices", [])

phones = []
for item in devices:
    hw = item.get("hardwareProperties") or {}
    dp = item.get("deviceProperties") or {}
    cp = item.get("connectionProperties") or {}
    conn = (item.get("properties") or {}).get("connection") or {}
    if hw.get("reality") != "physical" or hw.get("platform") != "iOS":
        continue
    if (hw.get("deviceType") or "iPhone") != "iPhone":
        continue
    udid = hw.get("udid") or ""
    name = dp.get("name") or udid
    # JSON 里的 disconnected 对应列表上的 available (paired)，这时仍然能装。
    # unavailable 才是连不上。
    state = conn.get("state") or cp.get("tunnelState") or ""
    pairing = conn.get("pairingState") or cp.get("pairingState") or ""
    phones.append((udid, name, state, pairing))

def usable(state, pairing):
    if state == "unavailable":
        return False
    if state in ("connected", "available", "disconnected"):
        return pairing in ("", "paired")
    return False

def fail(message):
    print(message, file=sys.stderr)
    for udid, name, state, pairing in phones:
        print(f"  {name}  {udid}  {state}", file=sys.stderr)
    sys.exit(1)

if wanted:
    matches = [p for p in phones if p[0] == wanted]
    if not matches:
        fail(f"没有找到设备 {wanted}。")
    udid, name, state, pairing = matches[0]
    if not usable(state, pairing):
        fail(f"{name} 现在是 {state or '未连接'}，请连上手机并解锁。")
    print(udid)
    sys.exit(0)

connected = [p for p in phones if usable(p[2], p[3])]
if len(connected) == 1:
    print(connected[0][0])
    sys.exit(0)
if not connected:
    fail("没有已连接的 iPhone。请用数据线或同一网络连上，并解锁。")
fail("连着不止一台 iPhone，请指定 UDID：")
PY
)"

echo "设备：$DEVICE"
echo "生成工程…"
xcodegen generate >/dev/null

mkdir -p build
echo "构建…"
if ! xcodebuild -project LeaveABite.xcodeproj -scheme LeaveABite -configuration Release \
  -destination "id=$DEVICE" \
  -derivedDataPath build/DerivedData-device \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  build > build/device-install.log 2>&1; then
  echo "构建失败，日志在 build/device-install.log" >&2
  tail -40 build/device-install.log >&2
  exit 1
fi

APP="build/DerivedData-device/Build/Products/Release-iphoneos/LeaveABite.app"
if [ ! -d "$APP" ]; then
  echo "构建结束了，但没有找到 $APP" >&2
  exit 1
fi

echo "安装…"
xcrun devicectl device install app --device "$DEVICE" "$APP"

if [ "$LAUNCH" -eq 1 ]; then
  echo "启动…"
  if ! xcrun devicectl device process launch --device "$DEVICE" com.feong.leaveabite; then
    echo "已经装上了，但没能启动。如果手机锁屏，解锁后再打开 Leave a Bite。" >&2
    exit 0
  fi
fi

echo "完成：$(git -C "$ROOT" rev-parse --short HEAD) $(git -C "$ROOT" log -1 --format=%s)"
