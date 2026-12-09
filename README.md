# React Compile Docker

构建用于前端 UI 编译的 Docker 镜像:基于 RockyLinux 9.9,安装 Node.js 24.24.0,通过 `podman commit` 固化后导出为 `tar.gz` 离线包,供编译环境分发使用。容器引擎为 Podman。

## 仓库

- GitHub:https://github.com/aweimin/react-compile-docker

## 环境要求

- Podman(脚本直接调用 `podman` 命令;镜像名用完整 `docker.io/` 前缀,兼容 podman 短名策略)
- `wget`、`tar`、`gzip`
- Node.js ≥ 22.7(仅本地打包时需要;打包脚本用纯 Node 内置模块,无第三方依赖)

## 脚本说明

| 脚本 | 职责 |
| --- | --- |
| `version.sh` | 单一事实来源。定义 `LINUX_VERSION`、`NODE_VERSION`、`BUILD_DATE` 及各镜像 tag。升级版本只改这里。 |
| `build_node.sh` | 构建入口。依次调用下面的脚本,构建完成后自动清理旧缓存和镜像。 |
| `docker_build.sh` | 用 heredoc **重新生成 `Dockerfile`**,再构建 RockyLinux 基础镜像。改镜像内容请改这里的 heredoc,不要改手写的 `Dockerfile`(会被覆盖)。 |
| `docker_node_install.sh` | 宿主机脚本:下载 Node.js tarball(带缓存)→ 启动容器挂载 `$PWD` 到 `/soft` → 容器内执行 `node_install.sh` → `podman commit` 提交镜像 → `podman save \| gzip` 导出 tar.gz。 |
| `node_install.sh` | **容器内执行**。复制 Node.js 到 `/usr/local`,创建 `node`/`npm`/`npx` 软链,安装 pnpm。 |
| `cleanup_cache.sh` | 宿主机定时清理脚本(在服务器上运行,不由构建链调用)。清理 30 天以上的缓存、旧镜像、编辑器与工具缓存。 |
| `pack.js` / `pack.cjs` | 把仓库文件打包为 `tar.gz` / `zip` 归档(带顶层目录,解压不散落)。`pack.js` 是 ESM 主脚本,`pack.cjs` 是旧版 Node 的 CJS 备用。 |

## 使用方法

### 构建镜像

```bash
cd /path/to/react-compile-docker
./build_node.sh
```

产物:
- Docker 镜像:`ui_compile/rockylinux_9.9_node_v24.24.0:<日期>`
- 离线包:`rockylinux_9.9_node_v24.24.0.tar.gz`

### 打包脚本分发

```bash
node pack.js                # 默认生成 react-compile-docker_<日期>.tar.gz
node pack.js --zip          # 生成 .zip
node pack.js --tar --zip    # 两种格式都生成
node pack.js --out myname   # 自定义输出文件名(不含扩展名)
```

文件清单优先取 `git ls-files`;非 git 环境回退到内置清单(含 `cleanup_cache.sh`)。旧版 Node 用 `node pack.cjs`,用法相同。

### 服务器部署与定时清理

把打包文件解压后,脚本放到服务器 `/root/dockerReact/`,清理脚本放到 `/root/cleanup_cache.sh`,然后配置 crontab:

```bash
# 每周一 03:00 执行清理
0 3 * * 1 /root/cleanup_cache.sh >/dev/null 2>&1
```

清理日志记录到 `/var/log/cleanup_cache.log`。

## 缓存清理机制

磁盘占用有两层清理,防止日期 tag 与构建缓存无限堆积:

1. **构建后清理**(`build_node.sh` 末尾):清 30 天+ 构建缓存、悬空镜像、30 天+ 的 tar.gz,每个 `ui_compile/*` 仓库只保留最近 2 个 tag。
2. **每周定时清理**(`cleanup_cache.sh`,crontab 驱动):在上述基础上,还清理 30 天以上的灵码索引、VS Code 旧版本(按 `lru.json` 保留最近 3 个)、nginx 大日志、dnf 缓存。

背景:每次构建用日期作 tag,若不清理旧镜像和缓存,磁盘会被逐步占满。这两段清理逻辑不要删除。

## 注意事项

- 手写的 `Dockerfile` 是生成物,每次构建都会被 `docker_build.sh` 覆盖。
- 若 `NODE_VERSION` 变更,先删掉本地旧版 `node-v*-linux-x64` 目录和缓存的 tarball,否则容器内会装到旧版本。
- 历史镜像 tag 用过 `%Y-%m-%d` 格式,当前为 `%Y%m%d`,清理旧镜像时注意兼容。
- 替换服务器脚本后,建议用 `sha256sum` 对比本地与服务器文件,确认生效。
