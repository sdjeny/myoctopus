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

### 环境变量

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `GIT_REPO` | `https://github.com/sdjeny/myoctopus.git` | Git 仓库地址 |
| `GIT_BRANCH` | `main` | 分支名 |
| `GO_MOD_PATH` | `.` | go.mod 相对路径 |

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
| **首次部署** | `DOCKER_BUILDKIT=1 docker compose build && docker compose up -d` |
| **日常启动** | `docker compose up -d` |
| **查看日志** | `docker compose logs -f` |
| **重启** | `docker compose restart` |
| **增量更新代码** | `DOCKER_BUILDKIT=1 docker compose build && docker compose up -d` |
| **强制重新构建** | `DOCKER_BUILDKIT=1 docker compose build --no-cache && docker compose up -d` |
| **停止** | `docker compose down` |
| **卸载** | `docker compose down -v && docker rmi myoctopus:latest` |

---

## 七、架构说明

```
Dockerfile 多阶段构建:
┌──────────────────────────────────────────────────┐
│  Stage 1: Builder (golang:1.23-alpine)          │
│                                                  │
│  git clone → go mod download → go build          │
│  (使用 BuildKit 缓存: git/mod/build 的缓存卷)     │
└───────────────────────┬──────────────────────────┘
                        │ COPY --from=builder
                        ▼
┌──────────────────────────────────────────────────┐
│  Stage 2: Runner (alpine:3.20)                  │
│                                                  │
│  仅包含编译好的二进制文件 (~5MB)                  │
│  EXPOSE 8080, ENTRYPOINT ["/app/myoctopus"]      │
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