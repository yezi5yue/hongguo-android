#!/data/data/com.termux/files/usr/bin/bash
# 自动更新：检查 GitHub release → 多源下载 → 备份 → 替换 → 重新注入增强层 → 重启
# 全程在手机本地完成，不需要电脑参与。
set -uo pipefail
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
REPO="sunnysky123/hongguo-web"
LOG="$TOOLS/update.log"
LOCKDIR="$TOOLS/.update.lock"
PROXY="${HG_PROXY:-}"
[ -n "$PROXY" ] && export http_proxy="$PROXY" https_proxy="$PROXY"
log(){ printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
say(){ printf '%s\n' "$*"; log "$*"; }

# 文件锁，防止并发更新
if ! mkdir "$LOCKDIR" 2>/dev/null; then
  say "另一更新正在进行，跳过"
  exit 0
fi
trap 'rmdir "$LOCKDIR" 2>/dev/null' EXIT

LOCAL="$(grep -m1 '"version"' "$ROOT/package.json" 2>/dev/null | sed -E 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')"

# ---------- 多源获取 release 元信息 ----------
# 国内网络下 GitHub API 时常被重置，这里依次尝试直连与公共镜像。
API_MIRRORS=(
  "https://api.github.com"
  "https://gh-proxy.com/https://api.github.com"
  "https://ghproxy.net/https://api.github.com"
  "https://hub.gitmirror.com/https://api.github.com"
)
LATEST_JSON=""
for base in "${API_MIRRORS[@]}"; do
  LATEST_JSON="$(curl -fsSL --retry 2 --connect-timeout 12 -m 40 \
    "$base/repos/$REPO/releases/latest" 2>/dev/null)" && [ -n "$LATEST_JSON" ] && break
  LATEST_JSON=""
done
if [ -z "$LATEST_JSON" ]; then
  say "检查更新失败：所有接口源均不可达（可检查手机网络或稍后重试）"
  exit 1
fi

TAG="$(printf '%s' "$LATEST_JSON" | grep -m1 '"tag_name"' | sed -E 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')"
REMOTE="${TAG#v}"
[ -n "$REMOTE" ] || { say "解析远端版本失败"; exit 1; }

if [ "$LOCAL" = "$REMOTE" ]; then
  say "已是最新版本 $LOCAL"
  exit 0
fi
say "发现新版本 $LOCAL -> $REMOTE ($TAG)"

# ---------- 多源下载源码包 ----------
TARBALL="$TOOLS/hongguo-web-$TAG.tar.gz"
TMP="$TOOLS/_update_new"
TAR_URLS=(
  "https://codeload.github.com/$REPO/tar.gz/refs/tags/$TAG"
  "https://gh-proxy.com/https://codeload.github.com/$REPO/tar.gz/refs/tags/$TAG"
  "https://ghproxy.net/https://codeload.github.com/$REPO/tar.gz/refs/tags/$TAG"
  "https://hub.gitmirror.com/https://codeload.github.com/$REPO/tar.gz/refs/tags/$TAG"
)

valid_tar(){ [ -s "$TARBALL" ] && tar -tzf "$TARBALL" >/dev/null 2>&1; }

ok=0
if valid_tar; then
  say "已有缓存包，跳过下载"
  ok=1
else
  rm -f "$TARBALL"
  for u in "${TAR_URLS[@]}"; do
    say "尝试下载：$(printf '%s' "$u" | sed -E 's#https?://([^/]+)/.*#\1#')"
    if curl -fSL --retry 2 --connect-timeout 15 -m 600 -o "$TARBALL" "$u" 2>/dev/null && valid_tar; then
      ok=1
      say "下载成功（$(du -h "$TARBALL" 2>/dev/null | cut -f1)）"
      break
    fi
    rm -f "$TARBALL"
  done
fi
[ "$ok" = "1" ] || { say "下载失败：所有源均不可用"; exit 1; }

rm -rf "$TMP" && mkdir -p "$TMP"
tar -xzf "$TARBALL" -C "$TMP" --strip-components=1 || { say "解压失败"; exit 1; }
[ -f "$TMP/server/src/main.js" ] || { say "源码结构异常"; exit 1; }

# 保留设备身份与链路密钥
if [ -f "$ROOT/server/config/apikeys.json" ]; then
  mkdir -p "$TMP/server/config"
  cp "$ROOT/server/config/apikeys.json" "$TMP/server/config/apikeys.json"
fi
# 保留本地配置（若上游有 config 目录）
if [ -d "$ROOT/server/config" ]; then
  mkdir -p "$TMP/server/config"
  cp -n "$ROOT/server/config/"* "$TMP/server/config/" 2>/dev/null || true
fi

# 停旧进程（守护进程 20 秒内会拉起新版）
# 注意：PID 文件可能因历史重启而失真，必须再用进程名兜底，否则替换了文件但
# 进程仍在跑旧代码（内存里还是旧版），表现为"版本号变了但行为没变"。
PIDFILE="$TOOLS/service.pid"
if [ -f "$PIDFILE" ]; then
  OLDPID="$(cat "$PIDFILE" 2>/dev/null || true)"
  [ -n "$OLDPID" ] && kill "$OLDPID" 2>/dev/null || true
fi
pkill -f 'server/src/main.js' 2>/dev/null || true
sleep 2
pkill -9 -f 'server/src/main.js' 2>/dev/null || true
rm -f "$PIDFILE"

BAK="$TOOLS/backup-$(date +%Y%m%d-%H%M%S)"
mv "$ROOT" "$BAK"
mv "$TMP" "$ROOT"
# 只保留最近 3 个备份
ls -1d "$TOOLS"/backup-* 2>/dev/null | sort | head -n -3 | xargs -r rm -rf

# 上游 index.html 是新版，必须重新注入移动端增强层
MPATCH="$HOME/hongguo-mobile/mpatch.sh"
if [ -f "$MPATCH" ]; then
  if bash "$MPATCH" "$ROOT" >>"$LOG" 2>&1; then
    say "已重新注入移动端增强"
  else
    say "警告：移动端增强注入失败（界面会退回桌面版布局）"
  fi
fi

say "更新完成 $LOCAL -> $REMOTE，备份：$(basename "$BAK")"
say "服务将在数秒内自动重启，稍等后刷新页面即可"
rm -f "$TARBALL"
