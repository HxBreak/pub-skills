# qBittorrent 项目

## 配置

配置信息存储在项目目录的 `.env` 文件中：

```bash
# .env 文件格式
QB_URL="http://192.168.31.88:8080"
QB_USER="admin"
QB_PASS="123123"
```

> **注意**: 敏感信息不要提交到版本控制，`.env` 已添加到 `.gitignore`

## 快速测试

```bash
# 加载配置
source .env

# 登录测试
curl -c /tmp/qb_cookies.txt -b /tmp/qb_cookies.txt \
  -H "Referer: $QB_URL" \
  -d "username=$QB_USER&password=$QB_PASS" \
  "$QB_URL/api/v2/auth/login"

# 获取种子列表
curl -c /tmp/qb_cookies.txt -b /tmp/qb_cookies.txt \
  "$QB_URL/api/v2/torrents/info"
```

## 相关文档

- API 文档: `skills/qbittorrent-api/SKILL.md`
