#!/bin/sh
set -e
source ./version.sh

NODE_DIR="/usr/local/node-v${NODE_VERSION}-linux-x64"

# 安装 Node.js 到指定目录(-a 保留权限与软链接)
cp -a "/soft/node-v${NODE_VERSION}-linux-x64" "$NODE_DIR"

# 创建软链接
ln -sf "$NODE_DIR/bin/node" /usr/local/bin/node
ln -sf "$NODE_DIR/bin/npx" /usr/local/bin/npx
ln -sf "$NODE_DIR/bin/npm" /usr/local/bin/npm

# 安装 pnpm 并创建软链接(--allow-scripts 允许 pnpm 的 install 脚本执行,新版 npm 默认拦截)
npm install -g pnpm --allow-scripts=pnpm
ln -sf "$NODE_DIR/bin/pnpx" /usr/local/bin/pnpx
ln -sf "$NODE_DIR/bin/pnpm" /usr/local/bin/pnpm
