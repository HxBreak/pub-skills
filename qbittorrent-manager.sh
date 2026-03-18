#!/bin/bash
#
# qBittorrent Web API Script
# 功能：添加 magnet link、设置下载限速、下载完成后移动文件
#
# 用法: ./qbittorrent-manager.sh -m <magnet_link> -p <save_path> [-u <url>] [-l <limit_mb>]
#
# 依赖: curl, jq

set -e

# 默认配置
DEFAULT_URL="http://localhost:8080"
DEFAULT_LIMIT_MB=1  # 默认限速 1MB/s
COOKIE_FILE="/tmp/qbittorrent_cookie.txt"

# 帮助信息
show_help() {
    cat << EOF
用法: $0 [选项]

选项:
  -m, --magnet      Magnet link (必需)
  -p, --path        保存路径 (必需)
  -u, --url         qBittorrent Web UI URL (默认: http://localhost:8080)
  -l, --limit       下载限速 MB/s (默认: 1)
  -U, --username    用户名 (默认: admin)
  -P, --password    密码 (默认: adminadmin)
  -h, --help        显示帮助信息

示例:
  $0 -m "magnet:?xt=urn:btih:xxxx" -p "/downloads/complete" -l 2
  $0 --magnet "magnet:?xt=urn:btih:xxxx" --path "/data/torrents" --limit 5

EOF
}

# 解析命令行参数
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -m|--magnet)
                MAGNET_LINK="$2"
                shift 2
                ;;
            -p|--path)
                SAVE_PATH="$2"
                shift 2
                ;;
            -u|--url)
                QB_URL="$2"
                shift 2
                ;;
            -l|--limit)
                LIMIT_MB="$2"
                shift 2
                ;;
            -U|--username)
                USERNAME="$2"
                shift 2
                ;;
            -P|--password)
                PASSWORD="$2"
                shift 2
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                echo "错误: 未知选项 $1"
                show_help
                exit 1
                ;;
        esac
    done
}

# 检查依赖
check_dependencies() {
    if ! command -v curl &> /dev/null; then
        echo "错误: 需要安装 curl"
        exit 1
    fi
    if ! command -v jq &> /dev/null; then
        echo "错误: 需要安装 jq"
        exit 1
    fi
}

# 验证必要参数
validate_args() {
    if [[ -z "$MAGNET_LINK" ]]; then
        echo "错误: 必须提供 magnet link (-m)"
        show_help
        exit 1
    fi
    if [[ -z "$SAVE_PATH" ]]; then
        echo "错误: 必须提供保存路径 (-p)"
        show_help
        exit 1
    fi
}

# 登录 qBittorrent
login() {
    echo "[*] 正在登录 qBittorrent..."
    local response
    response=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        -X POST \
        -d "username=${USERNAME}" \
        -d "password=${PASSWORD}" \
        "${QB_URL}/api/v2/auth/login")

    if [[ "$response" == "Fails." ]]; then
        echo "错误: 登录失败，请检查用户名和密码"
        exit 1
    fi
    echo "[+] 登录成功"
}

# 登出 qBittorrent
logout() {
    curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        "${QB_URL}/api/v2/auth/logout" > /dev/null
    rm -f "$COOKIE_FILE"
}

# 添加 torrent
add_torrent() {
    echo "[*] 正在添加 torrent..."
    local response
    response=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        -X POST \
        -d "urls=${MAGNET_LINK}" \
        -d "savepath=${SAVE_PATH}" \
        -d "paused=false" \
        "${QB_URL}/api/v2/torrents/add")

    if [[ -n "$response" ]]; then
        echo "警告: 添加 torrent 返回: $response"
    else
        echo "[+] Torrent 添加成功"
    fi
}

# 获取 torrent hash
get_torrent_hash() {
    echo "[*] 正在获取 torrent 信息..."

    # 等待 torrent 被添加到列表中
    sleep 2

    # 从 magnet link 提取 hash
    local magnet_hash
    magnet_hash=$(echo "$MAGNET_LINK" | grep -oP 'btih:\K[^&]+' | head -1 | tr '[:upper:]' '[:lower:]')

    if [[ -z "$magnet_hash" ]]; then
        echo "错误: 无法从 magnet link 提取 hash"
        exit 1
    fi

    # 验证 torrent 是否存在
    local torrent_info
    torrent_info=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        "${QB_URL}/api/v2/torrents/info?hashes=${magnet_hash}")

    if [[ -z "$torrent_info" ]] || [[ "$torrent_info" == "[]" ]]; then
        echo "警告: 无法找到刚添加的 torrent，使用备用方法..."
        # 获取所有 torrent 并找到最新的
        local all_torrents
        all_torrents=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
            "${QB_URL}/api/v2/torrents/info" | jq -r '.[-1].hash')
        TORRENT_HASH="$all_torrents"
    else
        TORRENT_HASH="$magnet_hash"
    fi

    echo "[+] Torrent hash: $TORRENT_HASH"
}

# 设置下载限速 (字节/秒)
set_download_limit() {
    local limit_bytes=$((LIMIT_MB * 1024 * 1024))
    echo "[*] 正在设置下载限速为 ${LIMIT_MB} MB/s..."

    local response
    response=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        -X POST \
        -d "hashes=${TORRENT_HASH}" \
        -d "limit=${limit_bytes}" \
        "${QB_URL}/api/v2/torrents/setDownloadLimit")

    if [[ -n "$response" ]]; then
        echo "警告: 设置限速返回: $response"
    else
        echo "[+] 下载限速设置成功"
    fi
}

# 等待下载完成并移动文件
wait_and_move() {
    echo "[*] 正在监控下载进度..."
    echo "[*] 下载完成后将移动文件到: ${SAVE_PATH}"

    local completed=false
    local progress=0
    local last_progress=0

    while [[ "$completed" == "false" ]]; do
        # 获取 torrent 状态
        local torrent_info
        torrent_info=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
            "${QB_URL}/api/v2/torrents/info?hashes=${TORRENT_HASH}")

        if [[ -z "$torrent_info" ]] || [[ "$torrent_info" == "[]" ]]; then
            echo "警告: 无法获取 torrent 状态"
            sleep 5
            continue
        fi

        # 解析进度和状态
        progress=$(echo "$torrent_info" | jq -r '.[0].progress * 100 | floor')
        local state
        state=$(echo "$torrent_info" | jq -r '.[0].state')

        # 显示进度 (只在进度变化时显示)
        if [[ "$progress" != "$last_progress" ]]; then
            echo "[*] 下载进度: ${progress}% (状态: ${state})"
            last_progress="$progress"
        fi

        # 检查是否完成 (状态为 uploadingUP, stalledUP, queuedUP 等)
        case "$state" in
            *UP|uploading|stalledUP|queuedUP|forcedUP)
                completed=true
                echo "[+] 下载完成!"
                ;;
            error|missingFiles|unknown|errorIO)
                echo "错误: 下载失败，状态: $state"
                exit 1
                ;;
            *)
                sleep 5
                ;;
        esac
    done

    # 文件已经在指定路径，无需移动
    echo "[+] 文件已保存在: ${SAVE_PATH}"

    # 显示 torrent 内容
    echo "[*] Torrent 内容:"
    local content
    content=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        "${QB_URL}/api/v2/torrents/files?hash=${TORRENT_HASH}" | \
        jq -r '.[].name' 2>/dev/null || echo "无法获取文件列表")

    if [[ -n "$content" ]]; then
        echo "$content"
    fi
}

# 获取 torrent 状态
show_status() {
    echo "[*] Torrent 状态:"
    local torrent_info
    torrent_info=$(curl -s -c "$COOKIE_FILE" -b "$COOKIE_FILE" \
        "${QB_URL}/api/v2/torrents/info?hashes=${TORRENT_HASH}")

    if [[ -n "$torrent_info" ]] && [[ "$torrent_info" != "[]" ]]; then
        echo "$torrent_info" | jq -r '.[0] | "名称: \(.name)\n大小: \(.size / 1024 / 1024 | floor) MB\n进度: \(.progress * 100 | floor)%\n状态: \(.state)\n下载速度: \(.dlspeed / 1024 | floor) KB/s"'
    fi
}

# 主函数
main() {
    # 设置默认值
    QB_URL="${QB_URL:-$DEFAULT_URL}"
    LIMIT_MB="${LIMIT_MB:-$DEFAULT_LIMIT_MB}"
    USERNAME="${USERNAME:-admin}"
    PASSWORD="${PASSWORD:-adminadmin}"

    # 解析参数
    parse_args "$@"

    # 检查依赖
    check_dependencies

    # 验证参数
    validate_args

    echo "=========================================="
    echo "  qBittorrent Web API 管理脚本"
    echo "=========================================="
    echo ""
    echo "配置信息:"
    echo "  - Web UI URL: ${QB_URL}"
    echo "  - Magnet Link: ${MAGNET_LINK:0:50}..."
    echo "  - 保存路径: ${SAVE_PATH}"
    echo "  - 下载限速: ${LIMIT_MB} MB/s"
    echo ""

    # 设置 trap 确保退出时登出
    trap logout EXIT

    # 执行操作
    login
    add_torrent
    get_torrent_hash
    set_download_limit
    show_status
    wait_and_move

    echo ""
    echo "[+] 所有操作完成!"
}

# 运行主函数
main "$@"
