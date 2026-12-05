Param(
  [parameter(mandatory=$true)][string]$Distro,
  [parameter(mandatory=$true)][string]$InstallLocation
)

$ErrorActionPreference = "Stop"

#$uri = "http://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.4-base-amd64.tar.gz"
$uri = "http://ftp.jaist.ac.jp/pub/Linux/ubuntu-cdimage/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.4-base-amd64.tar.gz"
$sha256sum = "C1E67EF7B17A6300E136118BD1DC04725009CB376C1AAD10ABCF8CD453628D58"
$tarball = Join-Path $PSScriptRoot ([System.IO.Path]::GetFileName($uri))

If (![System.IO.File]::Exists($tarball)) {
  Invoke-WebRequest -Uri $uri -OutFile $tarball
}

$hash = (Get-FileHash $tarball -Algorithm SHA256).Hash
If ($hash -ne $sha256sum) {
  Write-Error "Checksum failed. Please delete $tarball manually."
}

wsl.exe --import $Distro $InstallLocation $tarball --version 2
wsl.exe -d $Distro apt update
wsl.exe -d $Distro env DEBIAN_FRONTEND=noninteractive apt install -y ubuntu-wsl
wsl.exe -d $Distro /bin/bash -c "( echo [boot]; echo systemd=true; echo [interop]; echo enabled=false; echo appendWindowsPath=false ) >> /etc/wsl.conf"
wsl.exe -t $Distro

$scriptsdir = Join-Path $PSScriptRoot "scripts"
Get-ChildItem $scriptsdir -Filter *.sh | Sort-Object -Property FullName | Foreach-Object {
  # Copy the script into the distro and run it from a file rather than piping it
  # to bash's stdin: any command in the script that reads stdin (npm, apt, ...)
  # otherwise swallows the rest of the script, so the remaining steps are
  # skipped silently.
  ((Get-Content $_.FullName) -replace "`r", "") -join "`n" | wsl.exe -d $Distro /bin/bash -c "tr -d '\r' > /root/provision.sh"
  If ($LASTEXITCODE -ne 0) { Write-Error "Failed to copy $($_.Name) into $Distro." }
  wsl.exe -d $Distro --cd /root /bin/bash -l /root/provision.sh
  If ($LASTEXITCODE -ne 0) { Write-Error "$($_.Name) failed with exit code $LASTEXITCODE." }
  wsl.exe -d $Distro rm -f /root/provision.sh
}

wsl.exe -t $Distro

# CIのbenchは別のWSL起動として実行されるため、再起動後のservice readinessを確認する
# haproxyのconfigは起動時（ExecStartPre）にrouterの状態から生成されるため、
# routerのsnapshot適用を待ってからhaproxyを再起動し、configを再生成させる。
# あわせて各試行のHTTPステータスをログに残し、失敗時に切り分けできるようにする
wsl.exe -d $Distro -u root -- /bin/bash -c 'for i in {1..60}; do journalctl -u isureal-router --no-pager 2>/dev/null | grep -q "Router snapshot applied" && break; sleep 1; done; systemctl restart isureal-haproxy; for i in {1..60}; do code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:18090/api/me || true); echo "readiness attempt $i: HTTP $code"; if [ "$code" = 401 ]; then exit 0; fi; sleep 1; done; systemctl --no-pager --full status isureal-go@asia isureal-router isureal-haproxy postgresql nginx; journalctl --no-pager -n 100 -u isureal-go@asia -u isureal-router -u isureal-haproxy; exit 1'
If ($LASTEXITCODE -ne 0) { Write-Error "ISUReal did not become ready after WSL restart." }

Remove-Item $tarball
#
