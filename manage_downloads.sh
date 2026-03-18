#!/bin/bash

# qBittorrent 下载管理脚本
# 功能：列出正在下载的种子并设置下载限速

# 配置
QB_URL="http://localhost:8080"
QB_USER="admin"
QB_PASS="password"
COOKIE_FILE="/tmp/qb_cookies.txt"

# 下载限速：2 MB/s = 2097152 bytes/s
DOWNLOAD_LIMIT=2097152

# 登录函数
qb_login() {
    local result
    result=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        -H "Referer: $QB_URL" \
        -d "username=$QB_USER&password=$QB_PASS" \
        "$QB_URL/api/v2/auth/login")

    if [[ "$result" == "Ok." ]]; then
        echo "登录成功"
        return 0
    else
        echo "登录失败: $result"
        return 1
    fi
}

# 登出函数
qb_logout() {
    curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        "$QB_URL/api/v2/auth/logout" > /dev/null
    rm -f "$COOKIE_FILE"
    echo "已登出"
}

# 获取正在下载的种子
get_downloading_torrents() {
    curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        "$QB_URL/api/v2/torrents/info?filter=downloading"
}

# 设置下载限速
set_download_limit() {
    local hashes="$1"
    curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        -d "hashes=$hashes&limit=$DOWNLOAD_LIMIT" \
        "$QB_URL/api/v2/torrents/setDownloadLimit"
}

# 主程序
main() {
    echo "=== qBittorrent 下载管理 ==="
    echo ""

    # 登录
    echo "正在连接 qBittorrent..."
    if ! qb_login; then
        exit 1
    fi
    echo ""

    # 获取正在下载的种子
    echo "正在获取下载中的种子列表..."
    torrents=$(get_downloading_torrents)

    # 检查是否有下载中的种子
    count=$(echo "$torrents" | jq 'length')

    if [[ "$count" -eq 0 ]]; then
        echo "当前没有正在下载的种子"
        qb_logout
        exit 0
    fi

    echo "找到 $count 个正在下载的种子:"
    echo "----------------------------------------"

    # 显示种子信息并收集 hash
    hashes=""
    while IFS= read -r torrent; do
        hash=$(echo "$torrent" | jq -r '.hash')
        name=$(echo "$torrent" | jq -r '.name')
        progress=$(echo "$torrent" | jq -r '.progress')
        size=$(echo "$torrent" | jq -r '.size')
        dlspeed=$(echo "$torrent" | jq -r '.dlspeed')

        # 转换进度为百分比
        progress_pct=$(echo "scale=1; $progress * 100" | bc)

        # 转换大小为 MB
        size_mb=$(echo "scale=2; $size / 1048576" | bc)

        # 转换下载速度为 MB/s
        dlspeed_mb=$(echo "scale=2; $dlspeed / 1048576" | bc)

        echo "名称: $name"
        echo "Hash: $hash"
        echo "进度: ${progress_pct}%"
        echo "大小: ${size_mb} MB"
        echo "下载速度: ${dlspeed_mb} MB/s"
        echo "----------------------------------------"

        # 收集 hash（用 | 分隔）
        if [[ -z "$hashes" ]]; then
            hashes="$hash"
        else
            hashes="$hashes|$hash"
        fi
    done < <(echo "$torrents" | jq -c '.[]')

    # 设置下载限速
    echo ""
    echo "正在设置下载限速为 2 MB/s..."
    set_download_limit "$hashes"
    echo "限速设置完成"
    echo ""

    # 登出
    qb_logout
}

# 检查依赖
if ! command -v jq &> /dev/null; then
    echo "错误: 需要安装 jq"
    echo "安装: brew install jq (macOS) 或 apt install jq (Linux)"
    exit 1
fi

if ! command -v bc &> /dev/null; then
    echo "错误: 需要安装 bc"
    echo "安装: brew install bc (macOS) 或 apt install bc (Linux)"
    exit 1
fi

# 运行主程序
main
