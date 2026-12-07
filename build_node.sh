#!/bin/sh

# 切换到脚本所在目录,保证 source 与 $PWD 挂载路径在任意目录调用时都正确
cd "$(dirname "$0")" || exit 1

# 加载版本信息
source ./version.sh

# 显示版本信息
version

# 执行构建步骤
source ./docker_build.sh
source ./docker_node_install.sh

# ====== 构建后清理:防止缓存和旧镜像无限堆积 ======
# 背景:version.sh 用日期作 tag,每次构建都产生新镜像,
# 若不清旧镜像和构建缓存,磁盘会被逐步占满。
echo "构建完成,执行收尾清理..."

# 1. 清理超过 30 天的构建缓存
docker builder prune -f --filter "until=720h" >/dev/null 2>&1

# 2. 清理悬空镜像(<none>,不删有标签的)
docker image prune -f >/dev/null 2>&1

# 3. 清理旧的 ui_compile 镜像:每个仓库只保留最近 2 个 tag
for repo in \
    "ui_compile/rockylinux_${LINUX_VERSION}" \
    "ui_compile/rockylinux_${LINUX_VERSION}_node_v${NODE_VERSION}"; do
    docker images "$repo" --format "{{.ID}} {{.CreatedAt}}" 2>/dev/null \
        | sort -k2,3r \
        | tail -n +3 \
        | awk '{print $1}' \
        | xargs -r docker rmi -f >/dev/null 2>&1
done

# 4. 清理超过 30 天的镜像导出包
find "$PWD" -maxdepth 1 -type f -name "*.tar.gz" -mtime +30 -delete 2>/dev/null

echo "所有步骤已完成。"