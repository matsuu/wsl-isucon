# wsl-isucon/isucon2026-docker

## Overview

ISUCON2026の3リージョンのアプリケーション、DB、Routerを公式Docker Compose設定で単一WSL2ディストリビューションへ構築します。

## Usage

PowerShellでこのディレクトリへ移動して実行します。

```powershell
Set-ExecutionPolicy -Scope Process Bypass
./build.ps1 -Distro isucon2026-docker -InstallLocation "$env:LOCALAPPDATA\WSL\isucon2026-docker"
wsl.exe -d isucon2026-docker -u isucon
```

Windowsのブラウザでは `http://app.127.0.0.1.nip.io:18090/` へアクセスできます。

## Bench

WSL内で以下を実行します。

```sh
cd /home/isucon
./bench -target http://127.0.0.1:18090
```

動作確認用に負荷を下げる場合:

```sh
./bench -target http://127.0.0.1:18090 -duration 25s -users 1
```

結果をJSONファイルへ保存する場合:

```sh
./bench -target http://127.0.0.1:18090 > result.json
```

## Management

```sh
cd /home/isucon/isucon2026-docker
docker compose ps
docker compose logs --tail=100
docker compose down
docker compose up -d --wait
```

## 本来の設定と異なるところ

* 競技時の複数台構成を単一WSL環境へ集約しています
* 初期データは開発用の `small` です。競技時の `large` はDBだけで約18GBあります
* Routerの待受ポートはHTTP `18090` で、HTTPSは無効です

## Related

* [ISUCON2026 当日マニュアル](https://github.com/isucon/isucon2026/blob/main/docs/manual.md)
* [ISUCON2026 リポジトリ](https://github.com/isucon/isucon2026)
* [matsuu/cloud-init-isucon/isucon2026-docker](https://github.com/matsuu/cloud-init-isucon/tree/main/isucon2026-docker)
