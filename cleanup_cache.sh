#!/usr/bin/env bash
# 定时清理脚本:清理超过 30 天的缓存与旧版本
# 由 crontab 每周执行,日志记录到 /var/log/cleanup_cache.log
set -u

log() { echo "[$(date "+%F %T")] $*" | tee -a /var/log/cleanup_cache.log; }

log "===== 开始清理 ====="
log "清理前: $(df -h / | tail -1)"

# 1. Docker 构建缓存(保留 30 天内)
log "--- Docker build cache (until=720h) ---"
docker builder prune -f --filter "until=720h" 2>&1 | tee -a /var/log/cleanup_cache.log

# 2. 悬空镜像(无容器引用的 <none>)
log "--- 悬空镜像 ---"
docker image prune -f 2>&1 | tee -a /var/log/cleanup_cache.log

# 3. 灵码索引缓存(超过 30 天未修改的 meta 目录)
if [ -d /root/.lingma/index/meta ]; then
  old_count=$(find /root/.lingma/index/meta -mindepth 1 -mtime +30 2>/dev/null | wc -l)
  if [ "$old_count" -gt 0 ]; then
    log "--- 灵码索引:删除 $old_count 个超过30天的条目 ---"
    find /root/.lingma/index/meta -mindepth 1 -mtime +30 -exec rm -rf {} + 2>/dev/null
  fi
fi

# 4. VS Code Server 旧版本(按 lru.json 保留最近 3 个,其余删除)
VSCOD_SERVERS=/root/.vscode-server/cli/servers
if [ -d "$VSCOD_SERVERS" ]; then
  keep=$(python3 -c 'import json; d=json.load(open("/root/.vscode-server/cli/servers/lru.json")); print(" ".join(d[:3]))' 2>/dev/null)
  log "--- VS Code 保留版本: $keep ---"
  for dir in "$VSCOD_SERVERS"/Stable-*; do
    [ -d "$dir" ] || continue
    name=$(basename "$dir")
    case " $keep " in
      *" $name "*) continue ;;
    esac
    age=$(( ( $(date +%s) - $(stat -c %Y "$dir") ) / 86400 ))
    if [ "$age" -gt 30 ]; then
      log "删除旧版本: $name (${age}天)"
      rm -rf "$dir"
    fi
  done
fi

# 5. nginx 超过 30 天的日志
find /var/log/nginx -type f -name "*.log*" -mtime +30 -size +10M -exec truncate -s 0 {} + 2>/dev/null

# 6. dnf 缓存
dnf clean all >/dev/null 2>&1

# 7. /root 下超过 30 天的镜像导出包
find /root -maxdepth 1 -type f -name "*.tar.gz" -mtime +30 -exec rm -f {} + 2>/dev/null

log "清理后: $(df -h / | tail -1)"
log "===== 完成 ====="
