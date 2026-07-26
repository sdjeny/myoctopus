# 单文件多阶段 Dockerfile - 支持缓存构建
# 使用 BuildKit: DOCKER_BUILDKIT=1 docker build -t myoctopus .

# ===========================================
# Stage 1: Frontend Builder - 构建 Next.js 前端
# ===========================================
FROM docker.1ms.run/node:22-alpine AS frontend-builder

# 配置国内 npm 源（阿里云镜像）
ARG NPM_MIRROR=https://registry.npmmirror.com
RUN npm config set registry ${NPM_MIRROR}

# 配置国内 apk 源 + git 跳过 SSL 验证
RUN sed -i 's/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g' /etc/apk/repositories && \
    apk add --no-cache git && \
    git config --global http.sslVerify false

# 克隆仓库获取前端源码（带重试）
ARG GIT_REPO=https://github.com/sdjeny/myoctopus.git
ARG GIT_BRANCH=dev
WORKDIR /web
RUN --mount=type=cache,target=/root/.cache/git \
    for i in 1 2 3; do \
        git clone --depth 1 --branch ${GIT_BRANCH} ${GIT_REPO} /tmp/repo && break || \
        echo "克隆重试 ($i/3)..." && rm -rf /tmp/repo && sleep 3; \
    done && \
    cp -r /tmp/repo/web/* ./ && \
    rm -rf /tmp/repo

# 安装依赖并构建（利用缓存：先复制 package.json）
RUN npm ci && npm run build

# ===========================================
# Stage 2: Backend Builder - 克隆、编译 Go 后端
# ===========================================
FROM docker.1ms.run/golang:1.26-alpine AS backend-builder

# 配置国内 apk 源（阿里云镜像，解决国内拉取慢/超时问题）
RUN sed -i 's/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g' /etc/apk/repositories

# 安装 git、make、gcc
RUN apk add --no-cache git make gcc musl-dev

# 配置 git 跳过 SSL 验证（国内网络对 GitHub HTTPS 不稳定）
RUN git config --global http.sslVerify false

# 克隆 axonhub 到 /axonhub（go.mod replace 指令依赖 ../axonhub/llm，带重试）
ARG AXONHUB_REPO=https://github.com/looplj/axonhub.git
ARG AXONHUB_BRANCH=unstable
RUN rm -rf /axonhub && \
    for i in 1 2 3; do \
        git clone --depth 1 --branch ${AXONHUB_BRANCH} ${AXONHUB_REPO} /axonhub && break || \
        echo "axonhub 克隆重试 ($i/3)..." && rm -rf /axonhub && sleep 3; \
    done && \
    echo "=== axonhub 目录结构 ===" && \
    ls -la /axonhub/ && \
    ls -la /axonhub/llm/ 2>/dev/null || echo "llm/ 子目录不存在，检查分支"

WORKDIR /app

# 克隆主项目
ARG GIT_REPO=https://github.com/sdjeny/myoctopus.git
ARG GIT_BRANCH=dev
ARG GO_MOD_PATH=.
# TARGETARCH: Docker BuildKit 自动注入（amd64/arm64/arm/v7 等）
ARG TARGETARCH
# GOMAXPROCS: 限制编译并行度，默认 2（多核机器），低内存设备可设 1
ARG GOMAXPROCS=2

# 克隆仓库 - 使用 BuildKit 缓存 git 仓库（带重试）
RUN --mount=type=cache,target=/root/.cache/git \
    for i in 1 2 3; do \
        git clone --depth 1 --branch ${GIT_BRANCH} ${GIT_REPO} /tmp/repo && break || \
        echo "克隆重试 ($i/3)..." && rm -rf /tmp/repo && sleep 3; \
    done && \
    cp -r /tmp/repo/. /app/ && \
    rm -rf /tmp/repo

# 复制前端构建产物到 static/out（go:embed all:out 需要）
COPY --from=frontend-builder /web/out ./static/out

# 确保 static/out 目录存在（go:embed all:out 需要至少一个文件）
RUN mkdir -p /app/static/out && touch /app/static/out/.gitkeep

# Go 模块缓存
ENV GOMODCACHE=/go/pkg/mod
ENV GOCACHE=/root/.cache/go-build
# 配置 Go 模块国内代理（加速 go mod download）
ENV GOPROXY=https://goproxy.cn,direct
# 限制编译并行度，降低内存消耗（低内存设备必需），多核机器可通过 --build-arg GOMAXPROCS=2 调大
ENV GOMAXPROCS=${GOMAXPROCS}
ENV GOFLAGS="-p=1 -trimpath"

# 调试：确认 axonhub/llm 存在
RUN ls -la /axonhub/llm/ && cat /axonhub/llm/go.mod

# 下载依赖 - 缓存 go mod download
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    go mod download

# 编译 - 自适应架构（通过 TARGETARCH 自动检测）
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} \
    go build -p 1 -trimpath -o /app/myoctopus ${GO_MOD_PATH}

# ===========================================
# Stage 3: Runner - 极简运行时镜像
# ===========================================
FROM docker.1ms.run/alpine:3.20 AS runner

# 配置国内 apk 源（阿里云镜像，解决国内拉取慢/超时问题）
RUN sed -i 's/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g' /etc/apk/repositories

RUN apk add --no-cache ca-certificates tzdata

WORKDIR /app

# 从 builder 复制二进制
COPY --from=backend-builder /app/myoctopus /app/myoctopus

EXPOSE 8080

ENTRYPOINT ["/app/myoctopus", "start"]