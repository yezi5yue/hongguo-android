#!/data/data/com.termux/files/usr/bin/bash
# 端到端自测：本机取剧集详情 + 取流
K=$(curl -sS -m 10 http://127.0.0.1:8787/api-key | sed -E 's/.*"api_key":"([^"]+)".*/\1/')
echo "key=${K:0:10}..."
echo "--- episodes ---"
curl -sS -m 45 -H "X-API-Key: $K" "http://127.0.0.1:8787/episodes?series_id=7699477519551958040" -o ~/ep.json
head -c 300 ~/ep.json; echo
echo "--- 标题/集数 ---"
grep -oE '"title":"[^"]+"' ~/ep.json | head -1
grep -oE '"vid":"[0-9]+"' ~/ep.json | head -1
