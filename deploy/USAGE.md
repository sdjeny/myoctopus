# myoctopus Docker 部署指南

## 目录结构

```
deploy/
├── Dockerfile          # 单文件多阶段构建（支持 BuildKit 缓存）
├── docker-compose.yml  # 运行时编排（引用构建好的镜像）
├── deploy.sh           # Linux 一键部署脚本
├── deploy.ps1          # Windows 一键部署脚本
└── USAGE.md            # 本文件
```

---

## 一、首次部署

### 方式 A：一键脚本（推荐）

```bash
# Linux (需 root)
curl -sSL https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/deploy.sh | sudo bash

# Windows PowerShell (管理员)
iwr -useb https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/deploy.ps1 | iex
```

### 方式 B：手动操作

```bash
# 1. 进入部署目录
cd deploy/

# 2. 构建镜像（首次较慢：拉取 Go 镜像 → 克隆代码 → 下载依赖 → 编译）
DOCKER_BUILDKIT=1 docker compose build

# 3. 启动服务
docker compose up -d

# 4. 确认启动成功
docker compose ps
docker compose logs -f    # 实时日志，按 Ctrl+C 退出
```

---

## 二、日常维护

### 查看状态

```bash
docker compose ps          # 查看容器运行状态
docker compose logs -f     # 实时查看日志
docker compose logs --tail=100  # 查看最后 100 行日志
```

### 启动/停止/重启

```bash
docker compose up -d       # 启动服务（后台运行）
docker compose stop        # 停止容器（保留容器，可再次 start）
docker compose start       # 启动已停止的容器
docker compose restart     # 重启容器
docker compose down        # 停止并删除容器（保留镜像）
```

### 进入容器

```bash
docker exec -it myoctopus sh   # 进入运行的容器
```

---

## 三、更新代码（Rebuild）

### 增量更新（推荐，利用缓存，秒级完成）

```bash
DOCKER_BUILDKIT=1 docker compose build
docker compose up -d
```

### 强制重新构建（不缓存，拉取最新代码）

```bash
DOCKER_BUILDKIT=1 docker compose build --no-cache
docker compose up -d
```

### 指定其他仓库/分支

```bash
DOCKER_BUILDKIT=1 docker compose build \
  --build-arg GIT_REPO=https://github.com/xxx/xxx.git \
  --build-arg GIT_BRANCH=feature/xxx
docker compose up -d
```

---

## 四、配置说明

### 构建参数（--build-arg）

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `GIT_REPO` | `https://github.com/sdjeny/myoctopus.git` | Git 仓库地址 |
| `GIT_BRANCH` | `dev` | 分支名 |
| `GO_MOD_PATH` | `.` | go.mod 相对路径 |
| `AXONHUB_REPO` | `https://github.com/looplj/axonhub.git` | axonhub 依赖仓库 |
| `AXONHUB_BRANCH` | `unstable` | axonhub 分支名 |
| `GOMAXPROCS` | `2` | 编译并行度（低内存设备设为 1） |

### 端口映射

默认 `8080:8080`，如需修改，编辑 `docker-compose.yml`：

```yaml
ports:
  - "8080:8080"   # 改为 主机端口:容器端口
```

---

## 五、卸载

```bash
# 停止并删除容器、网络、卷
docker compose down -v

# 删除镜像
docker rmi myoctopus:latest

# 删除部署目录（Linux）
rm -rf /opt/myoctopus
```

---

## 六、快速速查表

| 场景 | 命令 |
|------|------|
| **首次部署** | `docker compose build && docker compose up -d` |
| **日常启动** | `docker compose up -d` |
| **查看日志** | `docker compose logs -f` |
| **重启** | `docker compose restart` |
| **增量更新代码** | `docker compose build && docker compose up -d` |
| **强制重新构建** | `docker compose build --no-cache && docker compose up -d` |
| **指定 CPU 核数** | `docker compose build --build-arg GOMAXPROCS=3` |
| **停止** | `docker compose down` |
| **卸载** | `docker compose down -v && docker rmi myoctopus:latest` |

---

## 七、架构说明

```
Dockerfile 多阶段构建:
┌──────────────────────────────────────────────────┐
│  Stage 1: Builder (golang:1.26-alpine)          │
│                                                  │
│  git clone → go mod download → go build          │
│  (使用 BuildKit 缓存: git/mod/build 的缓存卷)     │
│  (自动克隆 axonhub/llm 依赖)                     │
│  (自适应 ARM/x86 架构)                           │
└───────────────────────┬──────────────────────────┘
                        │ COPY --from=builder
                        ▼
┌──────────────────────────────────────────────────┐
│  Stage 2: Runner (alpine:3.20)                  │
│                                                  │
│  仅包含编译好的二进制文件 (~5MB)                  │
│  EXPOSE 8080, ENTRYPOINT ["/app/myoctopus", "start"] │
└──────────────────────────────────────────────────┘
```

> **提示：** 首次构建较慢（下载 go 镜像 + 克隆代码 + 下载依赖 + 编译）。后续构建利用 BuildKit 缓存，只重新编译变更的代码，通常几秒到几十秒完成。

---

## 八、常见问题

### Q: `DOCKER_BUILDKIT=1` 是什么？

`DOCKER_BUILDKIT=1` 是临时环境变量，用于启用 **BuildKit** 构建引擎。

- **BuildKit** 是 Docker 的新一代构建后端，相比旧版构建器，**缓存更快、支持并发、构建速度提升 2~5 倍**
- 本 Dockerfile 的 `--mount=type=cache` 特性依赖 BuildKit
- 现代 Docker（v23.0+）默认已启用 BuildKit，所以 **`DOCKER_BUILDKIT=1` 不加也有效**

**等效写法对比：**

| 带 BuildKit 前缀 | 等效命令（现代 Docker） |
|:---|:---|
| `DOCKER_BUILDKIT=1 docker compose build` | `docker compose build` |
| `DOCKER_BUILDKIT=1 docker compose build --no-cache` | `docker compose build --no-cache` |

如果 `DOCKER_BUILDKIT=1 docker compose build` 报错（如 Shell 不支持），直接去掉前缀：
```bash
docker compose build
```

### Q: 如何查看 Docker 是否已启用 BuildKit？

```bash
docker info | grep BuildKit
# 输出: BuildKit: true  表示已启用
```

---

## 九、低内存设备优化（ARM / 1-2GB RAM）

Go 编译在低内存设备上容易 OOM，已在 Dockerfile 内置优化：

### 内置优化项

| 优化 | Dockerfile 位置 | 说明 |
|------|----------------|------|
| 限制编译并行度 | `GOMAXPROCS=2` (默认) | 单核编译，内存占用最低；多核机器可调大 |
| 单包编译模式 | `GOFLAGS="-p=1 -trimpath"` | 强制串行编译包 |
| 禁用 CGO | `CGO_ENABLED=0` | 纯 Go 编译，内存占用更少 |
| 4GB Swap | 需宿主机配置 | 见下方宿主机配置 |

### 宿主机扩大 Swap（必做，1-2GB RAM 设备）

```bash
# 关闭现有 swap
sudo swapoff -a

# 创建 4GB swap 文件
sudo fallocate -l 4G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile

# 永久生效
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab

# 验证
free -h
```

### 调整编译并行度（按 CPU 核心数）

```bash
# 2 核设备（默认，推荐 1-2GB RAM）
docker compose build --build-arg GOMAXPROCS=2

# 4 核设备（推荐 2-4GB RAM）
docker compose build --build-arg GOMAXPROCS=3

# 8 核设备（推荐 4GB+ RAM）
docker compose build --build-arg GOMAXPROCS=4
```

> **经验值**：1GB RAM → GOMAXPROCS=1，2GB RAM → GOMAXPROCS=2，4GB+ → GOMAXPROCS=核心数-1

### 构建时查看内存使用

```bash
# 开启构建进度输出，观察内存
docker compose build --progress=plain 2>&1 | grep -E "(memory|MEM|GOMAXPROCS)"
```