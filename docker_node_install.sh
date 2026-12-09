#!/usr/bin/env bash
set -eEuo pipefail

# 加载环境变量
source ./version.sh

readonly NODE_FILE="node-v${NODE_VERSION}-linux-x64.tar.xz"
readonly OUTPUT_TAR="${LINUX_DOCKER_NODE_NAME}.tar.gz"

# ====== 工具函数 ======
log_info() {
    echo -e "\033[1;34m[INFO] $*\033[0m"
}

log_warn() {
    echo -e "\033[1;33m[WARN] $*\033[0m"
}

log_error() {
    echo -e "\033[1;31m[ERROR] $*\033[0m" >&2
}

cleanup() {
    local exit_code=$?

    log_info "执行清理..."
    if podman inspect --type=container "${LINUX_DOCKER_NODE_NAME}" &>/dev/null; then
        podman rm -f "${LINUX_DOCKER_NODE_NAME}" || log_warn "清理容器失败: ${LINUX_DOCKER_NODE_NAME}"
    fi

    if [ "$exit_code" -ne 0 ]; then
        log_error "脚本异常退出，错误码: $exit_code"
    else
        log_info "清理完成。"
    fi
}



# 环境变量检查
check_env_vars() {
    for var in NODE_VERSION LINUX_DOCKER_NODE_NAME LINUX_DOCKER_NODE_NAME_TAG LINUX_DOCKER_NAME_TAG; do
        if [ -z "${!var}" ]; then
            log_error "环境变量 \$$var 未设置，请检查。"
            exit 1
        fi
    done
}

# 下载并解压 Node.js
download_node() {
    if [ ! -f "${NODE_FILE}" ]; then
        log_info "下载 Node.js v${NODE_VERSION}..."
        wget -O "${NODE_FILE}" "https://nodejs.org/dist/v${NODE_VERSION}/${NODE_FILE}"
        tar -xvf "${NODE_FILE}"
    else
        log_info "Node.js 文件已存在: ${NODE_FILE}"
    fi
}

# 清理旧容器和镜像
clean_existing_container_and_image() {
    log_info "清理已有容器与镜像..."
    if podman inspect --type=container "${LINUX_DOCKER_NODE_NAME}" &>/dev/null; then
        podman rm -f "${LINUX_DOCKER_NODE_NAME}"
    fi

    if podman inspect --type=image "${LINUX_DOCKER_NODE_NAME_TAG}" &>/dev/null; then
        podman rmi "${LINUX_DOCKER_NODE_NAME_TAG}"
    fi
}

# 启动容器并安装 Node.js
run_container_and_install_node() {
    log_info "启动容器并安装 Node.js..."
    # 不加 -it:无人值守(如 CI)环境下无 TTY 时 -t 会直接报错
    podman run \
        -v "$PWD:/soft" \
        -w /soft \
        --name "${LINUX_DOCKER_NODE_NAME}" \
        "${LINUX_DOCKER_NAME_TAG}" \
        /bin/bash /soft/node_install.sh

    # 提示手动调试用的命令(交互式需要 -it)
    log_info "如需手动进入容器调试,可执行:"
    cat <<EOF
podman run -it \
    -v "\$PWD:/soft" \
    -w /soft \
    --name "${LINUX_DOCKER_NODE_NAME}" \
    "${LINUX_DOCKER_NAME_TAG}" \
    /bin/bash
EOF
}
# 提交镜像
commit_image() {
    log_info "提交新镜像: ${LINUX_DOCKER_NODE_NAME_TAG}"
    # 不加 -m:podman 的 --message 仅兼容 OCI 格式,commit 默认 Docker 格式时会报错
    podman commit "${LINUX_DOCKER_NODE_NAME}" "${LINUX_DOCKER_NODE_NAME_TAG}"
}

# 保存为 tar.gz
save_image_to_tar_gz() {
    log_info "导出镜像为压缩文件: ${OUTPUT_TAR}"
    podman save "${LINUX_DOCKER_NODE_NAME_TAG}" | gzip > "${OUTPUT_TAR}"
}

# 主流程
main() {
    trap 'cleanup' EXIT

    check_env_vars

    download_node
    clean_existing_container_and_image
    run_container_and_install_node
    commit_image
    # 容器由 EXIT 陷阱中的 cleanup 统一清理
    save_image_to_tar_gz

    log_info "构建完成成功！镜像已保存为: ${OUTPUT_TAR}"
}

# ====== 入口点 ======
main