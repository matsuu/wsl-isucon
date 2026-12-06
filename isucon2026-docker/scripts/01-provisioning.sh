#!/bin/bash
set -ex

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends curl docker-compose-v2 docker.io git make snapd sudo
id isucon >/dev/null 2>&1 || useradd -m -s /bin/bash isucon
usermod -aG docker,sudo isucon
echo 'isucon ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-isucon
chmod 440 /etc/sudoers.d/90-isucon

set -ex

export HOME="/root"
GITDIR="/home/isucon/isucon2026-docker"

systemctl enable --now docker
# Docker network間およびRouterのforwardをWSLでも有効にする
sysctl -w net.ipv4.ip_forward=1
systemctl restart docker

# OrbStack環境では1回目は失敗するので最大2回実施する
snap install go --channel=1.26/stable --classic || snap install go --channel=1.26/stable --classic
. /etc/profile.d/apps-bin-path.sh

rm -rf ${GITDIR}
git clone --depth=1 https://github.com/isucon/isucon2026.git ${GITDIR}

# 開発用小規模データを生成する（本番のlargeはDBだけで約18GB）
go -C ${GITDIR}/webapp/datagen run . -scale small

# WSL2ではDocker bridge間forwardが機能しないため、appをpeer/DB networkへ直接接続する
sed -i -e '1a\exit 0' ${GITDIR}/deploy/dev/routes.sh
install -D -m 0644 /dev/stdin ${GITDIR}/compose.wsl.yaml <<'YAML'
services:
  # buildとbenchは別のWSL起動で実行され、その間にディストロが再起動する。
  # upstreamでrestartポリシーがないサービスは再起動後に戻ってこないため、
  # benchの入口であるrouterを含め、すべて自動で起動し直すようにする
  router:
    restart: unless-stopped
  router-control:
    restart: unless-stopped
  haproxy:
    restart: unless-stopped
  digest:
    restart: unless-stopped
  app-asia:
    networks:
      app-europe_net:
      app-america_net:
      db-asia_net:
  app-europe:
    networks:
      app-asia_net:
      app-america_net:
      db-asia_net:
  app-america:
    networks:
      app-asia_net:
      app-europe_net:
      db-asia_net:
YAML
export COMPOSE_FILE=${GITDIR}/compose.yaml:${GITDIR}/compose.wsl.yaml

# VMの外からもアクセスできるようにする
sed -i -e 's/- 127\.0\.0\.1:${ISUREAL_HTTP_PORT:-18090}:8080/- ${ISUREAL_HTTP_PORT:-18090}:8080/' ${GITDIR}/compose.yaml

(
  cd ${GITDIR}
  # 3サービスが同じイメージを並列exportすると失敗するため先に1回だけビルドする
  docker compose build app-asia
  docker compose up -d --wait
) || {
  cd ${GITDIR}
  docker compose ps
  docker inspect --format '{{.Name}} {{json .State.Health}}' $(docker compose ps -q app-asia app-europe app-america)
  docker compose exec -T app-asia sh -c 'ps -ef; ip route; ss -lntp; ss -tnp; pg_isready -h 172.29.4.10 -U isureal -d isureal; timeout 5 psql postgres://isureal:local-development-only@172.29.4.10/isureal -c "select 1"; cat /var/log/nginx/error.log; curl -v --max-time 5 http://127.0.0.1:8080/healthz; curl -v --max-time 5 http://127.0.0.1:80/healthz' || true
  docker compose logs --tail=100
  exit 1
}

go -C ${GITDIR}/bench build -buildvcs=false -ldflags "-s -w" -o /home/isucon/bench .
chown -R isucon:isucon ${GITDIR} /home/isucon/bench

# benchはbuildとは別のWSL起動で実行される。再起動でコンテナが自動起動
# し直すのを待ち、入口が応答してからbenchを実行する。
# 引数経由のbash -cでは$変数や$(...)が途中で展開されてしまうため、
# provisioning scriptsと同様にファイルとして配置する
install -D -m 0755 /dev/stdin /home/isucon/run-bench.sh <<'EOS'
#!/bin/bash
set -u
for i in $(seq 1 60); do
  docker info >/dev/null 2>&1 && break
  sleep 1
done
cd /home/isucon/isucon2026-docker
export COMPOSE_FILE=compose.yaml:compose.wsl.yaml
code=""
for i in $(seq 1 150); do
  code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:18090/api/me || true)
  echo "readiness attempt $i: HTTP $code"
  if [ "$code" = 401 ]; then
    break
  fi
  # 待っても応答しない場合は、network_mode: service:router の従属
  # コンテナ（haproxy等）がrouterの再起動に追随できていない可能性が
  # あるため、compose upで作り直す
  if [ $((i % 30)) -eq 0 ]; then
    docker compose up -d --wait --wait-timeout 90 || true
  fi
  # compose upでも直らない場合は、旧コンテナの固定IP割り当てが
  # dockerd内に残っている可能性があるため、ネットワークごと
  # 解放してから作り直す
  if [ "$i" -eq 75 ]; then
    docker compose down || true
    docker compose up -d --wait --wait-timeout 120 || true
  fi
  sleep 1
done
if [ "$code" != 401 ]; then
  docker compose ps -a
  docker inspect --format '{{.Name}} status={{.State.Status}} exit={{.State.ExitCode}} oom={{.State.OOMKilled}} restarts={{.RestartCount}}' $(docker compose ps -aq) || true
  docker compose logs --tail=100
  exit 1
fi
cd ~
exec ./bench -target http://127.0.0.1:18090 -duration 25s -users 1
EOS
chown isucon:isucon /home/isucon/run-bench.sh

snap remove go

echo ok

