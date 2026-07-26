#!/bin/bash
# myoctopus 一键部署脚本 - Linux 专用
# 用法: curl -sSL https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/deploy.sh | bash
# 或: wget -qO- https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/deploy.sh | bash

set -euo pipefail

# 配置区域（可通过环境变量覆盖）
REPO="${REPO:-https://github.com/sdjeny/myoctopus.git}"
BRANCH="${BRANCH:-dev}"
APP_NAME="${APP_NAME:-myoctopus}"
IMAGE_NAME="${IMAGE_NAME:-${APP_NAME}:latest}"
CONTAINER_NAME="${CONTAINER_NAME:-${APP_NAME}}"
PORT="${PORT:-8080}"
DEPLOY_DIR="${DEPLOY_DIR:-/opt/${APP_NAME}}"
DOCKERFILE_URL="${DOCKERFILE_URL:-https://raw.githubusercontent.com/sdjeny/myoctopus/${BRANCH}/deploy/Dockerfile}"
COMPOSE_URL="${COMPOSE_URL:-https://raw.githubusercontent.com/sdjeny/myoctopus/${BRANCH}/deploy/docker-compose.yml}"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()   { echo -e "${RED}[ERR]${NC} $*"; }

# 检查是否为 root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_err "请使用 root 权限运行 (sudo bash $0)"
        exit 1
    fi
}

# 检查/安装 Docker
install_docker() {
    if command -v docker &>/dev/null && docker version &>/dev/null; then
        log_ok "Docker 已安装: $(docker version --format '{{.Server.Version}}')"
        return
    fi

    log_info "安装 Docker..."
    if command -v apt-get &>/dev/null; then
        apt-get update -qq
        apt-get install -y -qq ca-certificates curl gnupg lsb-release
        install -m 0755 -d /etc/apt/keyrings
        curl -fsSL https://download.docker.com/linux/$(. /etc/os-release && echo "$ID")/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$(. /etc/os-release && echo "$ID") $(lsb_release -cs) stable" > /etc/apt/sources.list.d/docker.list
        apt-get update -qq
        apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    elif command -v yum &>/dev/null; then
        yum install -y -q yum-utils
        yum-config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
        yum install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
        systemctl enable --now docker
    elif command -v dnf &>/dev/null; then
        dnf install -y -q dnf-plugins-core
        dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
        dnf install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
        systemctl enable --now docker
    else
        log_err "不支持的包管理器，请手动安装 Docker"
        exit 1
    fi
    log_ok "Docker 安装完成"
}

# 启用 BuildKit
enable_buildkit() {
    if ! grep -q '"features".*"buildkit"' /etc/docker/daemon.json 2>/dev/null; then
        log_info "启用 BuildKit..."
        mkdir -p /etc/docker
        cat > /etc/docker/daemon.json <<'EOF'
{
  "features": {
    "buildkit": true
  }
}
EOF
        systemctl restart docker
        log_ok "BuildKit 已启用"
    fi
}

# 下载部署文件
download_files() {
    log_info "下载部署文件到 ${DEPLOY_DIR}..."
    mkdir -p "${DEPLOY_DIR}"
    cd "${DEPLOY_DIR}"

    # 下载 Dockerfile
    curl -fsSL "${DOCKERFILE_URL}" -o Dockerfile
    log_ok "Dockerfile 下载完成"

    # 生成 docker-compose.yml（内嵌，无需下载）
    cat > docker-compose.yml <<EOF
version: '3.8'

services:
  ${APP_NAME}:
    build:
      context: .
      dockerfile: Dockerfile
      args:
        GIT_REPO: ${REPO}
        GIT_BRANCH: ${BRANCH}
        GO_MOD_PATH: .
        AXONHUB_REPO: https://github.com/looplj/axonhub.git
        AXONHUB_BRANCH: unstable
        NPM_MIRROR: https://registry.npmmirror.com
        GOMAXPROCS: "2"
    image: ${IMAGE_NAME}
    container_name: ${CONTAINER_NAME}
    restart: unless-stopped
    ports:
      - "${PORT}:8080"
    networks:
      - ${APP_NAME}-net
    mem_limit: 1g
    memswap_limit: 1g

networks:
  ${APP_NAME}-net:
    driver: bridge
EOF
    log_ok "docker-compose.yml 生成完成"
}

# 构建镜像
build_image() {
    log_info "构建镜像 ${IMAGE_NAME} (启用 BuildKit 缓存)..."
    cd "${DEPLOY_DIR}"
    DOCKER_BUILDKIT=1 docker build \
        --build-arg GIT_REPO="${REPO}" \
        --build-arg GIT_BRANCH="${BRANCH}" \
        --build-arg GO_MOD_PATH=. \
        --build-arg AXONHUB_REPO="https://github.com/looplj/axonhub.git" \
        --build-arg AXONHUB_BRANCH="unstable" \
        --build-arg NPM_MIRROR="https://registry.npmmirror.com" \
        --build-arg GOMAXPROCS="2" \
        -t "${IMAGE_NAME}" \
        -f Dockerfile .
    log_ok "镜像构建完成"
}

# 启动服务
start_service() {
    log_info "启动服务..."
    cd "${DEPLOY_DIR}"
    docker compose up -d
    log_ok "服务已启动"
    sleep 2
    docker compose ps
}

# 健康检查
health_check() {
    log_info "健康检查..."
    for i in {1..10}; do
        if curl -sf "http://localhost:${PORT}/health" >/dev/null 2>&1; then
            log_ok "服务健康检查通过: http://localhost:${PORT}/health"
            return 0
        fi
        sleep 1
    done
    log_warn "健康检查超时，请查看日志: docker compose logs -f"
}

# 显示信息
show_info() {
    echo
    log_ok "========================================="
    log_ok "  myoctopus 部署完成！"
    log_ok "========================================="
    echo
    echo "  访问地址: http://$(hostname -I | awk '{print $1}'):${PORT}"
    echo "  部署目录: ${DEPLOY_DIR}"
    echo "  容器名称: ${CONTAINER_NAME}"
    echo "  镜像名称: ${IMAGE_NAME}"
    echo
    echo "  常用命令:"
    echo "    查看日志:  cd ${DEPLOY_DIR} && docker compose logs -f"
    echo "    重启服务:  cd ${DEPLOY_DIR} && docker compose restart"
    echo "    停止服务:  cd ${DEPLOY_DIR} && docker compose down"
    echo "    更新代码:  cd ${DEPLOY_DIR} && DOCKER_BUILDKIT=1 docker compose build --no-cache && docker compose up -d"
    echo "    卸载:      cd ${DEPLOY_DIR} && docker compose down -v && rm -rf ${DEPLOY_DIR}"
    echo
}

# 主流程
main() {
    log_info "开始部署 myoctopus..."
    check_root
    install_docker
    enable_buildkit
    download_files
    build_image
    start_service
    health_check
    show_info
}

# 捕获错误
trap 'log_err "部署失败，请检查日志"; exit 1' ERR

main "$@"