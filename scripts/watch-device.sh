#!/bin/bash
# 临时监听 origin/main 的新提交，有更新就自动拉代码、装到已连接的 iPhone 并拉起 App。
# 不会开机自启，默认连续 2 小时没有新提交后自动停止（每次有新提交重新计时）。
# 用法：
#   scripts/watch-device.sh start [分钟]   # 后台启动（默认连续无更新 120 分钟后停止）
#   scripts/watch-device.sh stop          # 立即停止
#   scripts/watch-device.sh status        # 查看状态和最近日志
#   scripts/watch-device.sh run [分钟]    # 前台运行（默认 120 分钟）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

mkdir -p build
PID_FILE="$ROOT/build/watch-device.pid"
META_FILE="$ROOT/build/watch-device.meta"
LOG_FILE="$ROOT/build/watch-device.log"

BRANCH="main"
INTERVAL="${WATCH_INTERVAL:-30}"
DEFAULT_MINUTES=120

is_running() {
  if [ -f "$PID_FILE" ]; then
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

write_meta() {
  local start_epoch="$1"
  local last_activity_epoch="$2"
  local end_epoch="$3"
  local minutes="$4"
  cat > "$META_FILE" << META
START_EPOCH=$start_epoch
LAST_ACTIVITY_EPOCH=$last_activity_epoch
END_EPOCH=$end_epoch
MINUTES=$minutes
INTERVAL=$INTERVAL
META
}

cmd_stop() {
  if ! is_running; then
    rm -f "$PID_FILE" "$META_FILE"
    echo "当前没有在运行的监听脚本。"
    return 0
  fi
  local pid
  pid="$(cat "$PID_FILE")"
  kill "$pid" 2>/dev/null || true
  for _ in 1 2 3 4 5; do
    if ! kill -0 "$pid" 2>/dev/null; then
      break
    fi
    sleep 0.5
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$PID_FILE" "$META_FILE"
  log "手动停止监听（PID ${pid}）" >> "$LOG_FILE"
  echo "已停止监听（PID ${pid}）。"
}

cmd_status() {
  if is_running; then
    local pid end_epoch now rem_min end_str
    pid="$(cat "$PID_FILE")"
    end_epoch="$(awk -F= '$1=="END_EPOCH"{print $2}' "$META_FILE" 2>/dev/null || echo 0)"
    now="$(date +%s)"
    if [ "$end_epoch" -gt "$now" ]; then
      rem_min=$(( (end_epoch - now + 59) / 60 ))
      end_str="$(date -r "$end_epoch" '+%H:%M:%S')"
      echo "运行中（PID ${pid}），若无新提交将于 ${end_str} 自动停止（剩余约 ${rem_min} 分钟）。"
    else
      echo "运行中（PID ${pid}），即将自动停止。"
    fi
  else
    rm -f "$PID_FILE" "$META_FILE"
    echo "未运行。"
  fi
  if [ -f "$LOG_FILE" ]; then
    echo "--- 最近日志 ($LOG_FILE) ---"
    tail -10 "$LOG_FILE"
  fi
}

cmd_run() {
  local minutes="${1:-$DEFAULT_MINUTES}"
  if ! [[ "$minutes" =~ ^[0-9]+$ ]] || [ "$minutes" -le 0 ]; then
    echo "分钟数必须是正整数：$minutes" >&2
    exit 1
  fi

  local start_epoch last_activity_epoch end_epoch end_str
  start_epoch="$(date +%s)"
  last_activity_epoch="$start_epoch"
  end_epoch=$(( last_activity_epoch + minutes * 60 ))
  end_str="$(date -r "$end_epoch" '+%Y-%m-%d %H:%M:%S')"

  echo "$$" > "$PID_FILE"
  write_meta "$start_epoch" "$last_activity_epoch" "$end_epoch" "$minutes"

  cleanup() {
    local cur
    cur="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ "$cur" = "$$" ]; then
      rm -f "$PID_FILE" "$META_FILE"
    fi
  }
  trap cleanup EXIT
  trap 'log "收到退出信号，停止监听。"; exit 0' INT TERM

  log "开始监听 origin/${BRANCH}（每 ${INTERVAL} 秒检查一次，连续 ${minutes} 分钟无新提交后自动停止，当前预计 ${end_str}）"

  local last_failed_sha=""

  while true; do
    local now
    now="$(date +%s)"
    if [ "$now" -ge "$end_epoch" ]; then
      log "连续 ${minutes} 分钟没有新提交，自动停止监听。"
      break
    fi

    if git fetch origin "$BRANCH" --quiet 2>&1; then
      local local_sha remote_sha
      local_sha="$(git rev-parse HEAD)"
      remote_sha="$(git rev-parse "origin/$BRANCH")"

      if [ "$local_sha" != "$remote_sha" ] && [ "$remote_sha" != "$last_failed_sha" ]; then
        log "发现新提交：${local_sha:0:7} -> ${remote_sha:0:7}"
        if git pull --ff-only origin "$BRANCH" 2>&1; then
          log "拉取成功，开始构建并安装到 iPhone…"
          if "$ROOT/scripts/install-device.sh" 2>&1; then
            log "安装并拉起成功：$(git rev-parse --short HEAD) $(git log -1 --format=%s)"
            last_failed_sha=""
          else
            log "安装失败（${remote_sha:0:7}），等待下一次新提交再试。"
            last_failed_sha="$remote_sha"
          fi
        else
          log "git pull --ff-only 失败（可能本地有未提交改动或分叉），跳过 ${remote_sha:0:7}。"
          last_failed_sha="$remote_sha"
        fi
        last_activity_epoch="$(date +%s)"
        end_epoch=$(( last_activity_epoch + minutes * 60 ))
        end_str="$(date -r "$end_epoch" '+%Y-%m-%d %H:%M:%S')"
        write_meta "$start_epoch" "$last_activity_epoch" "$end_epoch" "$minutes"
        log "已重置空闲倒计时，若无新提交将于 ${end_str} 自动停止。"
      fi
    else
      log "git fetch 失败，稍后重试。"
    fi

    now="$(date +%s)"
    if [ "$now" -ge "$end_epoch" ]; then
      log "连续 ${minutes} 分钟没有新提交，自动停止监听。"
      break
    fi

    local sleep_sec=$(( end_epoch - now ))
    if [ "$sleep_sec" -gt "$INTERVAL" ]; then
      sleep_sec="$INTERVAL"
    fi
    sleep "$sleep_sec"
  done
}

cmd_start() {
  local minutes="${1:-$DEFAULT_MINUTES}"
  if is_running; then
    echo "监听已在运行中："
    cmd_status
    return 0
  fi
  nohup "$ROOT/scripts/watch-device.sh" run "$minutes" </dev/null >> "$LOG_FILE" 2>&1 &
  disown 2>/dev/null || true
  sleep 0.5
  if is_running; then
    cmd_status
  else
    echo "启动失败，请查看日志：$LOG_FILE" >&2
    exit 1
  fi
}

case "${1:-status}" in
  start)  shift; cmd_start "${1:-$DEFAULT_MINUTES}" ;;
  stop)   cmd_stop ;;
  status) cmd_status ;;
  run)    shift; cmd_run "${1:-$DEFAULT_MINUTES}" ;;
  -h|--help)
    sed -n '2,8p' "$0"
    ;;
  *)
    echo "未知命令：${1}（支持 start / stop / status / run）" >&2
    exit 1
    ;;
esac
