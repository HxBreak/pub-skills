#!/bin/bash

# qBittorrent Web API 配置
QB_HOST="http://localhost:8080"
QB_USER="admin"
QB_PASS="password"

# Cookie 文件路径（用于保存会话）
COOKIE_FILE="/tmp/qbittorrent_cookie.txt"

# 登录并获取 cookie
login() {
    echo "正在连接 qBittorrent..."
    RESPONSE=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        --header "Referer: $QB_HOST" \
        --data "username=$QB_USER&password=$QB_PASS" \
        "$QB_HOST/api/v2/auth/login")

    if [ "$RESPONSE" = "Ok." ]; then
        echo "登录成功!"
        return 0
    else
        echo "登录失败: $RESPONSE"
        return 1
    fi
}

# 获取正在下载的种子列表
get_downloading_torrents() {
    echo ""
    echo "正在获取下载中的种子列表..."
    echo "========================================"

    # 调用 API 获取正在下载的种子
    TORRENTS=$(curl -s -b "$COOKIE_FILE" \
        "$QB_HOST/api/v2/torrents/info?filter=downloading")

    # 检查是否有结果
    if [ -z "$TORRENTS" ] || [ "$TORRENTS" = "[]" ]; then
        echo "当前没有正在下载的种子"
        return 0
    fi

    # 使用 jq 解析 JSON（如果可用）
    if command -v jq &> /dev/null; then
        echo "$TORRENTS" | jq -r '.[] | "名称: \(.name)\n  进度: \((.progress * 100) | floor)%\n  下载速度: \(.dlspeed | . / 1024 | floor) KB/s\n  大小: \(.size | . / 1024 / 1024 | floor) MB\n  状态: \(.state)\n  ---"'
    else
        # 没有 jq 时简单输出
        echo "提示: 安装 jq 可以获得更好的格式化输出"
        echo "$TORRENTS"
    fi
}

# 登出
logout() {
    curl -s -b "$COOKIE_FILE" "$QB_HOST/api/v2/auth/logout" > /dev/null
    rm -f "$COOKIE_FILE"
}

# 主程序
main() {
    # 登录
    if ! login; then
        exit 1
    fi

    # 获取下载中的种子
    get_downloading_torrents

    # 登出
    logout
    echo ""
    echo "========================================"
    echo "已断开连接"
}

main
