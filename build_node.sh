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

echo "所有步骤已完成。"