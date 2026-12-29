#!/usr/bin/env bash
# 在「能访问 core.telegram.org」的机器上取回 MTProxy 运行所需的两个官方文件。
# 这两个文件会随 Telegram 服务端变化（官方建议每天更新），因此不适合长期固化在仓库里，
# 建议每次部署前现场拉取，本脚本负责拉取 + 基本校验。
set -euo pipefail
OUT="${1:-.}"
mkdir -p "$OUT"
UA="Mozilla/5.0 (X11; Linux x86_64) mtproxy-mirror/1.0"

fetch() { # $1 url  $2 输出文件  $3 说明
  curl -fsSL --retry 5 --retry-delay 3 --retry-connrefused -A "$UA" "$1" -o "$OUT/$2" \
    || { echo "下载失败: $1 （若返回 503/超时，说明当前网络无法直连 Telegram，请换网络或改用代理）" >&2; return 1; }
  local n; n=$(stat -c %s "$OUT/$2" 2>/dev/null || stat -f %z "$OUT/$2")
  echo "OK  $2  ${n} bytes  ($3)"
  [ "$n" -gt 100 ] || { echo "文件过小，可能是错误页，请检查: $OUT/$2" >&2; return 1; }
}

fetch https://core.telegram.org/getProxySecret proxy-secret     "官方 proxy-secret"
fetch https://core.telegram.org/getProxyConfig proxy-multi.conf "官方上游配置"

echo
echo "下一步（与上游 README 一致）:"
echo "  head -c 16 /dev/urandom | xxd -ps    # 生成自己的连接密钥"
echo "  ./objs/bin/mtproto-proxy -u nobody -p 8888 -H 443 -S <secret> --aes-pwd proxy-secret proxy-multi.conf -M 1"
