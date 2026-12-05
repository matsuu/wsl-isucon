# wsl-isucon/isucon2026-standalone

## Overview

ISUCON2026の3リージョンのアプリケーション、PostgreSQL、Router、HAProxyをDockerを使わず単一WSL2ディストリビューションへ構築します。全言語のソースコードと実行環境を導入します。

## 必要な環境

* WSL2を利用できるWindows
* 4CPU・8GB以上のメモリーを推奨
* 全言語環境をソースからビルドするため時間とディスク容量が必要です

## Usage

PowerShellでこのディレクトリへ移動し、ディストリビューション名とインストール先を指定して実行します。

```powershell
Set-ExecutionPolicy -Scope Process Bypass
./build.ps1 -Distro isucon2026-standalone -InstallLocation "$env:LOCALAPPDATA\WSL\isucon2026-standalone"
wsl.exe -d isucon2026-standalone -u isucon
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

初期データは開発用の `small` のため、`-scale` は変更しません。

## 本来の設定と異なるところ

* 競技時のapp3台、DB1台、Router1台を単一WSL環境へ集約しています
* 初期データは開発用の `small` です。競技時の `large` はDBだけで約18GBあります
* 地域間の通信遅延や帯域制限は競技環境どおりには再現されません
* Routerの待受ポートはHTTP `18090` で、HTTPSは無効です

## Manual

* [ISUCON2026 当日マニュアル](https://github.com/isucon/isucon2026/blob/main/docs/manual.md)
* [ISUCON2026 リポジトリ](https://github.com/isucon/isucon2026)

## Related

* [ISUCON](https://isucon.net/)
* [matsuu/cloud-init-isucon/isucon2026-standalone](https://github.com/matsuu/cloud-init-isucon/tree/main/isucon2026-standalone)
