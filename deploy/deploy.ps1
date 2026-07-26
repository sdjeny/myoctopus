<# 
.SYNOPSIS
    myoctopus 一键部署脚本 - Windows PowerShell 版
.DESCRIPTION
    自动安装 Docker、下载源码、构建镜像、启动服务
.USAGE
    # 管理员 PowerShell 运行:
    iwr -useb https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/deploy.ps1 | iex
    # 或下载后运行:
    .\deploy.ps1 -Repo "https://github.com/sdjeny/myoctopus.git" -Branch "main"
#>

param(
    [string]$Repo = "https://github.com/sdjeny/myoctopus.git",
    [string]$Branch = "dev",
    [string]$AppName = "myoctopus",
    [string]$ImageName = "myoctopus:latest",
    [string]$ContainerName = "myoctopus",
    [int]$Port = 8080,
    [string]$DeployDir = "C:\opt\myoctopus",
    [string]$DockerfileUrl = "https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/Dockerfile",
    [string]$ComposeUrl = "https://raw.githubusercontent.com/sdjeny/myoctopus/main/deploy/docker-compose.yml"
)

$ErrorActionPreference = "Stop"

function Log-Info { param([string]$Msg) Write-Host "[INFO] $Msg" -ForegroundColor Cyan }
function Log-Ok   { param([string]$Msg) Write-Host "[OK]   $Msg" -ForegroundColor Green }
function Log-Warn { param([string]$Msg) Write-Host "[WARN] $Msg" -ForegroundColor Yellow }
function Log-Err  { param([string]$Msg) Write-Host "[ERR]  $Msg" -ForegroundColor Red }

# 检查管理员权限
function Check-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal] $identity
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Log-Err "请以管理员身份运行 PowerShell"
        exit 1
    }
}

# 安装 Docker Desktop (Windows)
function Install-Docker {
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        try {
            docker version --format '{{.Server.Version}}' | Out-Null
            Log-Ok "Docker 已安装: $(docker version --format '{{.Server.Version}}')"
            return
        } catch {
            Log-Warn "Docker 已安装但守护进程未运行"
        }
    }

    Log-Info "安装 Docker Desktop..."
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install --id Docker.DockerDesktop --silent --accept-source-agreements --accept-package-agreements
    } elseif (Get-Command choco -ErrorAction SilentlyContinue) {
        choco install docker-desktop -y
    } else {
        Log-Err "请先安装 winget 或 chocolatey，或手动安装 Docker Desktop"
        exit 1
    }
    Log-Ok "Docker Desktop 安装完成，请启动 Docker Desktop 后重新运行脚本"
    exit 0
}

# 下载部署文件
function Download-Files {
    Log-Info "下载部署文件到 $DeployDir..."
    New-Item -ItemType Directory -Force -Path $DeployDir | Out-Null
    Set-Location $DeployDir

    try {
        Invoke-WebRequest -Uri $DockerfileUrl -OutFile "Dockerfile" -UseBasicParsing
        Log-Ok "Dockerfile 下载完成"
    } catch {
        Log-Err "下载 Dockerfile 失败: $_"
        exit 1
    }

    # 生成 docker-compose.yml
    @"
version: '3.8'

services:
  $AppName:
    build:
      context: .
      dockerfile: Dockerfile
      args:
        GIT_REPO: $Repo
        GIT_BRANCH: $Branch
        GO_MOD_PATH: .
        AXONHUB_REPO: https://github.com/looplj/axonhub.git
        AXONHUB_BRANCH: unstable
        NPM_MIRROR: https://registry.npmmirror.com
        GOMAXPROCS: "2"
    image: $ImageName
    container_name: $ContainerName
    restart: unless-stopped
    ports:
      - "$Port:8080"
    networks:
      - ${AppName}-net
    mem_limit: 1g
    memswap_limit: 1g

networks:
  ${AppName}-net:
    driver: bridge
"@ | Set-Content -Path "docker-compose.yml" -Encoding UTF8

    Log-Ok "docker-compose.yml 生成完成"
}

# 构建镜像
function Build-Image {
    Log-Info "构建镜像 $ImageName (启用 BuildKit 缓存)..."
    Set-Location $DeployDir
    $env:DOCKER_BUILDKIT = "1"
    docker build `
        --build-arg GIT_REPO="$Repo" `
        --build-arg GIT_BRANCH="$Branch" `
        --build-arg GO_MOD_PATH=. `
        --build-arg AXONHUB_REPO="https://github.com/looplj/axonhub.git" `
        --build-arg AXONHUB_BRANCH="unstable" `
        --build-arg NPM_MIRROR="https://registry.npmmirror.com" `
        --build-arg GOMAXPROCS="2" `
        -t $ImageName `
        -f Dockerfile .
    Log-Ok "镜像构建完成"
}

# 启动服务
function Start-Service {
    Log-Info "启动服务..."
    Set-Location $DeployDir
    docker compose up -d
    Log-Ok "服务已启动"
    Start-Sleep 3
    docker compose ps
}

# 健康检查
function Check-Health {
    Log-Info "健康检查..."
    for ($i = 1; $i -le 15; $i++) {
        try {
            $resp = Invoke-WebRequest -Uri "http://localhost:$Port/health" -Method Get -TimeoutSec 2 -ErrorAction Stop
            if ($resp.StatusCode -eq 200) {
                Log-Ok "服务健康检查通过: http://localhost:$Port/health"
                return
            }
        } catch { }
        Start-Sleep 1
    }
    Log-Warn "健康检查超时，请查看日志: docker compose logs -f"
}

# 显示信息
function Show-Info {
    $ip = (Test-Connection -ComputerName (hostname) -Count 1 -ErrorAction SilentlyContinue).IPV4Address.IPAddressToString
    Write-Host "`n===========================================" -ForegroundColor Green
    Write-Host "  myoctopus 部署完成！" -ForegroundColor Green
    Write-Host "===========================================" -ForegroundColor Green
    Write-Host "`n  访问地址: http://$ip:$Port"
    Write-Host "  部署目录: $DeployDir"
    Write-Host "  容器名称: $ContainerName"
    Write-Host "  镜像名称: $ImageName"
    Write-Host "`n  常用命令:"
    Write-Host "    查看日志:  cd $DeployDir; docker compose logs -f"
    Write-Host "    重启服务:  cd $DeployDir; docker compose restart"
    Write-Host "    停止服务:  cd $DeployDir; docker compose down"
    Write-Host "    更新代码:  cd $DeployDir; docker compose build --no-cache; docker compose up -d"
    Write-Host "    卸载:      cd $DeployDir; docker compose down -v; Remove-Item -Recurse -Force $DeployDir"
    Write-Host ""
}

# 主流程
try {
    Log-Info "开始部署 myoctopus..."
    Check-Admin
    Install-Docker
    Download-Files
    Build-Image
    Start-Service
    Check-Health
    Show-Info
} catch {
    Log-Err "部署失败: $_"
    exit 1
}