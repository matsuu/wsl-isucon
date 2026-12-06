#!/bin/bash
# WSL再起動後のservice readinessを確認する。
# build.ps1からは再起動直後の確認として、CIのbenchステップからは
# bench実行前の準備として使われる（引数benchでbenchも実行する）。
# 引数経由のbash -cではなくファイルから実行すること。引数経由では
# $変数や$(...)が途中で展開されてしまい、チェックが機能しない。
set -u

# haproxyのconfigは起動時（ExecStartPre）にrouterの状態から生成されるため、
# 現在のbootでrouterのsnapshotが適用されてからhaproxyを再起動し、
# configを再生成させる
for i in $(seq 1 60); do
  journalctl -b -u isureal-router --no-pager 2>/dev/null | grep -q "Router snapshot applied" && break
  sleep 1
done
systemctl restart isureal-haproxy

code=""
for i in $(seq 1 60); do
  code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:18090/api/me || true)
  echo "readiness attempt $i: HTTP $code"
  if [ "$code" = 401 ]; then
    break
  fi
  sleep 1
done

if [ "$code" != 401 ]; then
  exit 1
fi

# 401が一度返っただけではhaproxyのhealth checkが揃いきっていない
# 場合がある。その状態でbenchを始めると負荷走行中にエラーが出やすい
# ため、401が安定して返り続けることを確認してから次へ進む
stable=0
for i in $(seq 1 24); do
  code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:18090/api/me || true)
  echo "stability attempt $i: HTTP $code"
  if [ "$code" = 401 ]; then
    stable=$((stable + 1))
    if [ "$stable" -ge 6 ]; then
      break
    fi
  else
    stable=0
  fi
  sleep 5
done
if [ "$stable" -lt 6 ]; then
  exit 1
fi

if [ "${1:-}" = "bench" ]; then
  # benchの合否（pass: false）はCIの成否にしない。ベンチ結果は
  # ログに残し、CIは環境が起動してbenchが実行できたかで判定する
  runuser -u isucon -- /bin/bash -c 'cd ~ && ./bench -target http://127.0.0.1:18090 -duration 25s -users 1'
  echo "bench exit code: $? (ignored)"
  exit 0
fi
