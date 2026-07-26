# 单文件多阶段 Dockerfile - 支持缓存构建
# 使用 BuildKit: DOCKER_BUILDKIT=1 docker build -t myoctopus .

# ===========================================
# Stage 1: Builder - 克隆、编译（带缓存）
# ===========================================
FROM docker.1ms.run/golang:1.26-alpine AS builder

# 配置国内 apk 源（阿里云镜像，解决国内拉取慢/超时问题）
RUN sed -i 's/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g' /etc/apk/repositories

# 安装 git、make、gcc
RUN apk add --no-cache git make gcc musl-dev

# 克隆 axonhub 到 /axonhub（go.mod replace 指令依赖 ../axonhub/llm）
ARG AXONHUB_REPO=https://github.com/looplj/axonhub.git
ARG AXONHUB_BRANCH=main
RUN --mount=type=cache,target=/root/.cache/git \
    git clone --depth 1 --branch ${AXONHUB_BRANCH} ${AXONHUB_REPO} /axonhub

WORKDIR /app

# 克隆主项目
ARG GIT_REPO=https://github.com/sdjeny/myoctopus.git
ARG GIT_BRANCH=main
ARG GO_MOD_PATH=.

# 克隆仓库 - 使用 BuildKit 缓存 git 仓库
RUN --mount=type=cache,target=/root/.cache/git \
    git clone --depth 1 --branch ${GIT_BRANCH} ${GIT_REPO} /tmp/repo && \
    cp -r /tmp/repo/. /app/ && \
    rm -rf /tmp/repo

# Go 模块缓存
ENV GOMODCACHE=/go/pkg/mod
ENV GOCACHE=/root/.cache/go-build
# 配置 Go 模块国内代理（加速 go mod download）
ENV GOPROXY=https://goproxy.cn,direct

# 下载依赖 - 缓存 go mod download
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    go mod download

# 编译 - 缓存构建产物
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o /app/myoctopus ${GO_MOD_PATH}

# ===========================================
# Stage 2: Runner - 极简运行时镜像
# ===========================================
FROM docker.1ms.run/alpine:3.20 AS runner

# 配置国内 apk 源（阿里云镜像，解决国内拉取慢/超时问题）
RUN sed -i 's/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g' /etc/apk/repositories

RUN apk add --no-cache ca-certificates tzdata

WORKDIR /app

# 从 builder 复制二进制
COPY --from=builder /app/myoctopus /app/myoctopus

EXPOSE 8080

ENTRYPOINT ["/app/myoctopus"]