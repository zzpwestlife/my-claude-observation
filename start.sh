#!/usr/bin/env bash

set -e

# 颜色输出
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

OS="$(uname -s)"
ENV_FILE=".env"

echo -e "${BLUE}>>> 正在检测操作系统...${NC}"
echo -e "当前系统: ${YELLOW}${OS}${NC}"

# 根据不同系统自动生成不同的默认网络绑定配置
if [ ! -f "$ENV_FILE" ]; then
    echo -e "${BLUE}>>> 首次运行，正在生成 .env 配置文件...${NC}"
    if [ "$OS" = "Darwin" ]; then
        # macOS 默认只绑定本地，避免安全弹窗和安全风险
        echo "HOST_BIND=127.0.0.1" > "$ENV_FILE"
        echo -e "已针对 macOS 生成配置: ${GREEN}HOST_BIND=127.0.0.1 (仅限本地访问)${NC}"
    elif [ "$OS" = "Linux" ]; then
        # Linux 作为服务器通常需要对外提供服务，默认绑定所有 IP
        echo "HOST_BIND=0.0.0.0" > "$ENV_FILE"
        echo -e "已针对 Linux 生成配置: ${GREEN}HOST_BIND=0.0.0.0 (允许外部网络访问)${NC}"
    else
        echo "HOST_BIND=127.0.0.1" > "$ENV_FILE"
        echo -e "未知系统，默认使用安全配置: ${GREEN}HOST_BIND=127.0.0.1${NC}"
    fi
else
    echo -e "${BLUE}>>> 检测到已存在 .env 文件，将使用现有配置:${NC}"
    cat "$ENV_FILE"
fi

# 检查 Docker 是否安装
if ! command -v docker &> /dev/null; then
    echo -e "\n\033[0;31m[错误] 未检测到 docker 命令，请先安装 Docker！\033[0m"
    if [ "$OS" = "Linux" ]; then
        echo "如果是 Rocky/CentOS，可以运行: sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin"
    fi
    exit 1
fi

echo -e "\n${BLUE}>>> 正在启动 Docker 容器...${NC}"
docker compose -p claude-observation up -d

echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}服务已成功启动！${NC}"

if grep -q "HOST_BIND=0.0.0.0" "$ENV_FILE"; then
    echo -e "网络状态: ${YELLOW}对公网/局域网开放 (0.0.0.0)${NC}"
    echo -e "Grafana 面板: ${BLUE}http://<你的服务器IP>:3001${NC}"
    echo -e "OTel 接收端 : ${BLUE}http://<你的服务器IP>:4319${NC}"
    echo -e "\n请确保服务器(如 Rocky 9) 的防火墙已放行 3001 和 4319 端口:"
    echo -e "  sudo firewall-cmd --permanent --add-port=4319/tcp"
    echo -e "  sudo firewall-cmd --permanent --add-port=3001/tcp"
    echo -e "  sudo firewall-cmd --reload"
else
    echo -e "网络状态: ${YELLOW}仅限本地访问 (127.0.0.1)${NC}"
    echo -e "Grafana 面板: ${BLUE}http://127.0.0.1:3001${NC}"
    echo -e "OTel 接收端 : ${BLUE}http://127.0.0.1:4319${NC}"
fi

echo -e "${GREEN}======================================================================${NC}"
