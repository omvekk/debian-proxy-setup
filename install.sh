#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

fail() { printf '\n错误：%s\n' "$*" >&2; exit 1; }
trap 'printf "\n安装失败（第 %s 行）。查看日志：journalctl -u sing-box@dual -n 100 --no-pager\n" "$LINENO" >&2' ERR
[[ ${EUID} == 0 ]] || fail '请用 root 运行：sudo bash install.sh'
[[ -t 0 ]] || fail '请在 SSH 终端直接运行脚本，不要使用 curl | bash。'
. /etc/os-release
case "${ID:-}:${VERSION_ID:-}" in
  debian:12|debian:13|ubuntu:22.04|ubuntu:24.04) ;;
  *) fail '本脚本支持 Debian 12/13 和 Ubuntu 22.04/24.04。' ;;
esac
printf '检测到系统：%s\n' "${PRETTY_NAME:-${ID} ${VERSION_ID}}"
command -v systemctl >/dev/null || fail '需要 systemd。'
[[ ! -e /etc/sing-box/dual.json && ! -d /root/sing-box-dual ]] || fail '检测到已有 dual 配置或导出目录，拒绝覆盖。'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl openssl python3 qrencode iproute2
for spec in 'tcp 80' 'tcp 443' 'udp 443'; do
  read -r proto port <<<"$spec"
  if [[ $proto == tcp ]]; then flag=-t; else flag=-u; fi
  if [[ -n $(ss -H -l -n "$flag" "sport = :${port}") ]]; then
    ss -l -n -p "$flag" "sport = :${port}" >&2
    fail "$proto $port 已被占用，请先手动处理。"
  fi
done
printf '请确认 VPS 防火墙及云安全组开放 TCP 80、TCP 443、UDP 443。\n'
printf '自动检测伪装网站（从 VPS 出站连接）...\n'
candidates=(www.microsoft.com www.apple.com www.cloudflare.com)
reality=''
cover=''
for candidate in "${candidates[@]}"; do
  printf '  检测 %s ...\n' "$candidate"
  status=$(curl --noproxy '*' -sS -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 12 "https://${candidate}/") || status=''
  if [[ -z $reality ]]; then
    tls_probe=$(timeout 12 openssl s_client -connect "${candidate}:443" -servername "$candidate" -tls1_3 -alpn h2 -verify_hostname "$candidate" -verify_return_error </dev/null 2>/dev/null) || tls_probe=''
    if [[ $tls_probe == *'ALPN protocol: h2'* && $status == 200 ]]; then
      reality=$candidate
    fi
  fi
  if [[ -z $cover ]]; then
    if [[ $status == 200 ]]; then
      cover="https://${candidate}/"
    fi
  fi
  [[ -n $reality && -n $cover ]] && break
done
[[ -n $reality ]] || fail '没有找到通过 TLS 1.3、证书、HTTP/2 和 HTTP 200 检查的 REALITY 目标，请检查 VPS 出站网络后重试。'
[[ -n $cover ]] || fail '所有 Hysteria2 伪装网站均未返回 HTTP 200，请检查 VPS 出站网络后重试。'
printf 'REALITY 目标：%s\nHysteria2 伪装网站：%s\n' "$reality" "$cover"
read -r -p '公网 IPv4（留空自动检测）：' public_ip
if [[ -z $public_ip ]]; then
  public_ip=$(curl -4fsS --max-time 10 https://api.ipify.org) || fail '无法检测公网 IPv4，请重新运行并手动输入。'
fi
python3 - "$public_ip" <<'PY' || fail '需要一个可公开路由的 IPv4 地址。'
import ipaddress, sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
    assert ip.version == 4 and ip.is_global
except (ValueError, AssertionError):
    raise SystemExit(1)
PY
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://sing-box.app/gpg.key -o /etc/apt/keyrings/sagernet.asc
chmod 0644 /etc/apt/keyrings/sagernet.asc
cat > /etc/apt/sources.list.d/sagernet.sources <<'SOURCES'
Types: deb
URIs: https://deb.sagernet.org/
Suites: *
Components: *
Enabled: yes
Signed-By: /etc/apt/keyrings/sagernet.asc
SOURCES
apt-get update
apt-get install -y sing-box
version=$(sing-box version | head -n 1 | awk '{print $3}')
python3 - "$version" <<'PY' || fail '官方稳定版 sing-box 必须为 1.14.0 或更高版本，且不接受预发行版本。'
import re, sys
m = re.fullmatch(r'v?(\d+)\.(\d+)\.(\d+)', sys.argv[1])
if not m or tuple(map(int, m.groups())) < (1, 14, 0):
    raise SystemExit(1)
PY
keys=$(sing-box generate reality-keypair)
private_key=$(awk '/PrivateKey/ {print $2}' <<<"$keys")
public_key=$(awk '/PublicKey/ {print $2}' <<<"$keys")
[[ -n $private_key && -n $public_key ]] || fail 'REALITY 密钥生成失败。'
uuid=$(sing-box generate uuid)
short_id=$(openssl rand -hex 8)
password=$(openssl rand -hex 24)
export public_ip reality cover private_key public_key uuid short_id password
install -d -m 0755 /etc/sing-box
install -d -m 0700 /root/sing-box-dual
python3 <<'PY'
import json, os, pathlib, urllib.parse
v = os.environ
out = pathlib.Path('/root/sing-box-dual')
config = {
 'log': {'level': 'info', 'timestamp': True},
 'certificate_providers': [{'type':'acme','tag':'ip-cert','domain':[v['public_ip']], 'default_server_name':v['public_ip'], 'disable_tls_alpn_challenge':True}],
 'inbounds': [
  {'type':'vless','tag':'vless','listen':'::','listen_port':443,
   'users':[{'uuid':v['uuid'],'flow':'xtls-rprx-vision'}],
   'tls':{'enabled':True,'server_name':v['reality'],'reality':{'enabled':True,'handshake':{'server':v['reality'],'server_port':443},'private_key':v['private_key'],'short_id':[v['short_id']]}}},
  {'type':'hysteria2','tag':'hy2','listen':'::','listen_port':443,
   'users':[{'password':v['password']}], 'tls':{'enabled':True,'certificate_provider':'ip-cert'},
   'masquerade':{'type':'proxy','url':v['cover'],'rewrite_host':True}}
 ], 'outbounds':[{'type':'direct','tag':'direct'}]}
pathlib.Path('/etc/sing-box/dual.json').write_text(json.dumps(config, indent=2)+'\n')
q=urllib.parse.urlencode({'type':'tcp','security':'reality','sni':v['reality'],'fp':'chrome','pbk':v['public_key'],'sid':v['short_id'],'flow':'xtls-rprx-vision','encryption':'none'})
vless=f"vless://{v['uuid']}@{v['public_ip']}:443?{q}#VLESS-REALITY"
hy2=f"hysteria2://{v['password']}@{v['public_ip']}:443/#Hysteria2"
(out/'links.txt').write_text(vless+'\n'+hy2+'\n')
# JSON strings are valid YAML scalar strings.
s=lambda key: json.dumps(v[key])
yaml=f'''proxies:
  - name: "VLESS-REALITY"
    type: vless
    server: {s('public_ip')}
    port: 443
    uuid: {s('uuid')}
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    servername: {s('reality')}
    client-fingerprint: chrome
    reality-opts:
      public-key: {s('public_key')}
      short-id: {s('short_id')}
  - name: "Hysteria2"
    type: hysteria2
    server: {s('public_ip')}
    port: 443
    password: {s('password')}
    skip-cert-verify: false
'''
(out/'openclash-proxies.yaml').write_text(yaml)
PY
service_user=$(systemctl show --property=User --value sing-box@dual)
service_user=${service_user:-root}
if [[ $service_user == root ]]; then
  chown root:root /etc/sing-box/dual.json
  chmod 0600 /etc/sing-box/dual.json
else
  id "$service_user" >/dev/null || fail "sing-box 服务用户 $service_user 不存在。"
  service_group=$(systemctl show --property=Group --value sing-box@dual)
  service_group=${service_group:-$(id -gn "$service_user")}
  chown "root:$service_group" /etc/sing-box/dual.json
  chmod 0640 /etc/sing-box/dual.json
fi
sing-box check -c /etc/sing-box/dual.json
systemctl enable --now sing-box@dual
sleep 3
if ! systemctl is-active --quiet sing-box@dual; then
  journalctl -u sing-box@dual -n 80 --no-pager >&2
  fail '服务未启动，请检查日志及 TCP 80 公网可达性。'
fi
mapfile -t links < /root/sing-box-dual/links.txt
qrencode -o /root/sing-box-dual/vless.png "${links[0]}"
qrencode -o /root/sing-box-dual/hysteria2.png "${links[1]}"
printf '\n安装流程已执行。请检查证书签发日志及从客户端进行连接测试。\n'
printf '节点配置：/root/sing-box-dual/openclash-proxies.yaml\n链接：/root/sing-box-dual/links.txt\n二维码：/root/sing-box-dual/vless.png 和 hysteria2.png\n'
printf '实时日志：journalctl -u sing-box@dual -f\n'
printf '以上文件包含代理凭据，请勿公开分享。\n\n'
printf 'VLESS 分享二维码：\n'
qrencode -t ANSIUTF8 "${links[0]}"
printf '\nHysteria2 分享二维码：\n'
qrencode -t ANSIUTF8 "${links[1]}"
