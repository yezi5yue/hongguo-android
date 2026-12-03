#!/data/data/com.termux/files/usr/bin/bash
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
PORT="${HG_PORT:-8787}"
PIDFILE="$TOOLS/service.pid"
echo "=== 红果短剧网页版 状态 ==="
echo "版本: $(grep -m1 '"version"' "$ROOT/package.json" 2>/dev/null | sed -E 's/.*: *"([^"]+)".*/\1/')"
# 以 health 接口为准判断服务是否真的可用（PID 文件可能因重启而记录到已退出的进程）
if command -v curl >/dev/null 2>&1 && curl -fsS -m 3 -o /dev/null "http://127.0.0.1:$PORT/health" 2>/dev/null; then
  REAL_PID=$(pgrep -f 'server/src/main.js' 2>/dev/null | head -1)
  echo "服务: 运行中${REAL_PID:+ (PID $REAL_PID)}"
else
  echo "服务: 未运行 / 无响应"
fi
echo "守护: $(pgrep -f 'hongguo-android/daemon.sh' >/dev/null 2>&1 && echo 运行中 || echo 未运行)"

# ── 保活自检 ────────────────────────────────────────────────────────────
# 这一段专门用来回答「一会儿没用就打不开」：到底是服务挂了，还是整个 Termux 被系统
# 冻结了。三种信息缺一不可。
HB="$TOOLS/daemon.hb"
if [ -f "$HB" ]; then
  HB_AGE=$(( $(date +%s) - $(cat "$HB" 2>/dev/null || echo 0) ))
  if [ "$HB_AGE" -le 60 ]; then
    echo "守护心跳: ${HB_AGE}s 前（正常）"
  else
    echo "守护心跳: ${HB_AGE}s 前（异常！守护进程已被系统冻结，自愈能力失效）"
  fi
else
  echo "守护心跳: 无（守护进程未启动过）"
fi

# 唤醒锁：Termux 的 uid 没有 android.permission.DUMP，`dumpsys power` 会被
# Permission Denial 拒绝，因此手机上无法自检。这里如实说明，避免误报「未持有」
# 把人引向错误的排查方向；真要确认就用电脑上的 adb 命令。
if command -v dumpsys >/dev/null 2>&1; then
  POWER_DUMP=$(dumpsys power 2>&1)
  case "$POWER_DUMP" in
    *"termux:service-wakelock"*)
      echo "唤醒锁:   已持有（后台可保活）" ;;
    *"Permission Denial"*|"")
      echo "唤醒锁:   无法自检（Termux 无 DUMP 权限）。查证请在电脑上运行："
      echo "          adb shell dumpsys power | grep termux:service-wakelock" ;;
    *)
      echo "唤醒锁:   未持有（会被系统冻结！检查 Termux:API 是否安装、通知权限是否开启）" ;;
  esac
fi

# grep -c 无匹配时会输出 "0" 且返回 1，直接用 `|| echo 0` 会得到两行 "0"，故分开处理
RESTARTS=$(grep -c '次重启' "$TOOLS/service.log" 2>/dev/null || true)
[ -n "$RESTARTS" ] || RESTARTS=0
echo "自动重启: 累计 ${RESTARTS} 次"

echo "--- 访问地址 ---"
echo "本机浏览器:  http://127.0.0.1:$PORT"
# 热点地址：各家 ROM 网段不同（原生 Android 是 192.168.43.x，OPPO 是 192.168.224.x），
# 必须动态读 ap0 的实际 IP。
# 注意：带接口名的 `ifconfig ap0` 要读 /proc/net/dev，在 SELinux 下会被拒（Limited output），
# 所以用无参数的 ifconfig 再按接口名筛。
AP_IP=$(ifconfig 2>/dev/null | awk '
  /^[a-zA-Z0-9_.]+:/ { ifc=$1; sub(":","",ifc) }
  ifc=="ap0" && /inet / { print $2; exit }')
if [ -z "$AP_IP" ] && command -v ip >/dev/null 2>&1; then
  AP_IP=$(ip -4 addr show ap0 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1)
fi
if [ -n "$AP_IP" ]; then
  echo "热点设备用:  http://$AP_IP:$PORT   （连本机热点的手机/平板填这个）"
else
  echo "热点:        未开启（开启个人热点后重跑本脚本）"
fi
# 连路由器 WiFi 时另外给出的局域网地址
WLAN_IP=$(ifconfig 2>/dev/null | awk '
  /^[a-zA-Z0-9_.]+:/ { ifc=$1; sub(":","",ifc) }
  ifc=="wlan0" && /inet / { print $2; exit }')
if [ -n "$WLAN_IP" ] && [ "$WLAN_IP" != "$AP_IP" ]; then
  echo "同一WiFi用:  http://$WLAN_IP:$PORT"
fi
echo "提示: 已连热点的设备若打不开，先确认它拿到的网关段与本机热点一致"
echo "      （另一台手机看 WiFi 详情页里的「网关」地址）"
echo "--- 最近更新检查 ---"
tail -5 "$TOOLS/update.log" 2>/dev/null || echo "(暂无)"
echo "--- 最近服务日志 ---"
tail -5 "$TOOLS/service.log" 2>/dev/null || echo "(暂无)"
