# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 项目用途

构建用于前端 UI 编译的 Docker 镜像(`ui_compile/*`):基于 RockyLinux,先构建基础镜像,再在容器内安装 Node.js,通过 `docker commit` 固化并导出为 tar.gz 离线包。

## 常用命令

```bash
./build_node.sh    # 完整构建流程(需要已安装 docker 和 wget)
node pack.js       # 将 git 跟踪的脚本打包为 tar.gz(--zip 生成 zip,--tar --zip 两者都生成)
```

脚本所有输出和注释均为中文,新增代码请保持一致。

## 构建流程与脚本职责

执行链:`build_node.sh` → `version.sh`(source)→ `docker_build.sh` → `docker_node_install.sh`(容器内再执行 `node_install.sh`)

1. **`version.sh`** — 单一事实来源。所有版本号与镜像 tag 变量都在这里定义(`LINUX_VERSION`、`NODE_VERSION`、`BUILD_DATE` 及各镜像 tag)。升级 RockyLinux 或 Node.js 版本只需改这一个文件。
2. **`build_node.sh`** — 主入口,顺序调用上述脚本。
3. **`docker_build.sh`** — 用 heredoc **重新生成 Dockerfile**(`FROM docker.io/...` 用完整 registry 前缀,兼容 podman 短名策略),再构建基础镜像 `ui_compile/rockylinux_${LINUX_VERSION}:v${BUILD_DATE}`。
4. **`docker_node_install.sh`** — 宿主机脚本:下载 Node.js tarball(带缓存,已存在则跳过下载)→ 启动容器并将 `$PWD` 挂载到 `/soft` → 容器内执行 `/soft/node_install.sh` → `podman commit` 提交为新镜像 → `podman save | gzip` 导出为 `*.tar.gz`。
5. **`node_install.sh`** — **在容器内执行**的脚本(工作目录为 `/soft`):把挂载卷中已解压的 Node.js 目录复制到 `/usr/local/node-v${NODE_VERSION}-linux-x64`,为 `node`/`npm`/`npx` 创建软链接,再用 `npm install -g pnpm` 安装 pnpm 并软链。
6. **`pack.js`** — 无第三方依赖的归档工具(纯 Node 内置模块,手写 ustar/zip 格式,ESM 版):文件清单优先取 `git ls-files`,非 git 环境回退到内置清单(**两个清单都含 `cleanup_cache.sh`**);打包为带顶层目录的 tar.gz 或 zip。`.js` 以 ESM 运行依赖 Node ≥ 22.7 的语法自动检测;旧环境用 CJS 备用脚本 **`pack.cjs`**(功能相同)。
7. **`cleanup_cache.sh`** — 宿主机定时清理脚本(在服务器上运行,不由构建链调用):清理 30 天以上的 Docker 构建缓存、悬空镜像、灵码索引、VS Code 旧版本、nginx 日志、dnf 缓存、旧 tar.gz 包。服务器 crontab 每周一 03:00 执行,日志写入 `/var/log/cleanup_cache.log`。

## 关键注意事项

- **容器引擎用 podman**:服务器 `/usr/local/bin/docker` 是 `/usr/bin/podman` 的软链,脚本统一直接调用 `podman` 命令(不依赖软链)。三个 podman 特有坑已规避:① 镜像名必须带完整 registry(`docker.io/...`),否则无 TTY 时报 `short-name resolution enforced`;② `docker run` 不加 `-it`,无 TTY 会告警;③ `podman commit` 不加 `-m`,其 `--message` 仅兼容 OCI 格式,与默认 Docker 格式冲突。
- **仓库中的 `Dockerfile` 是生成物**:`docker_build.sh` 每次运行都会用 heredoc 覆盖它。修改镜像内容(安装包等)必须改 `docker_build.sh` 中的 heredoc 模板,改手写的 Dockerfile 会被覆盖。
- **`node_install.sh` 运行在容器内**:它 source 了 `./version.sh` 并从 `/soft` 复制 Node.js 目录,依赖宿主机 `$PWD` 挂载;若 `NODE_VERSION` 变了,需先删掉本地已解压的旧版 `node-v*-linux-x64` 目录(以及缓存的 tarball),否则容器内会装到旧版本。
- **版本号可能不同步**:手写的 `Dockerfile` 中 FROM 的版本落后于 `version.sh` 的 `LINUX_VERSION` 属正常现象,以 `version.sh` 为准。
- **构建后会自动清理**:`build_node.sh` 末尾会清理 30 天+ 构建缓存、悬空镜像、旧 tar.gz,并确保每个 `ui_compile/*` 仓库只保留最近 2 个 tag。这是为了防止日期 tag 无限累积占满磁盘,不要删掉这段逻辑。真正的日常兜底是服务器上 `cleanup_cache.sh` 的 crontab 任务。
- `BUILD_DATE` 格式为 `%Y%m%d`(如 `20261023`);历史镜像 tag 用过 `%Y-%m-%d` 格式(见 `xx.log`),清理旧镜像时注意。
- 脚本依赖 `set -eEuo pipefail` 与 `trap cleanup EXIT`,容器名/镜像名清理逻辑依赖 `version.sh` 的变量,新增步骤时复用 `log_info`/`log_warn`/`log_error` 函数。
- `xx.log` 仅是手动进入容器调试的命令便签,不是代码。
- 本目录不是 git 仓库。
