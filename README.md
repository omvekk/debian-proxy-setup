# Debian / Ubuntu sing-box 双线路

为全新 Debian 12、Debian 13、Ubuntu 22.04 LTS 或 Ubuntu 24.04 LTS（包括 24.04.1）VPS 安装官方稳定版 sing-box，提供 VLESS + REALITY（TCP 443）和 Hysteria2（UDP 443）。不需要自己的域名：Hysteria2 使用 Let's Encrypt 公网 IPv4 证书；REALITY 使用可访问的第三方网站作为握手目标。安装器要求官方 sing-box 1.14.0 或更新的稳定版、APT 和 systemd。官方文档提供通用 Debian/APT 仓库，但没有逐一列出这些发行版的认证；尚需在目标系统实机验证。

## 运行前

1. 确认 VPS 有可直接访问的公网 IPv4，云防火墙和系统防火墙允许 TCP 80、TCP 443、UDP 443；TCP 80 用于证书签发和续期。
2. 在 VPS 的 SSH 交互终端安装 `curl` 后，以 root 运行。安装脚本从公开仓库 `https://github.com/omvekk/debian-proxy-setup.git` 的 `main` 分支获取：

   ```bash
   apt-get update && apt-get install -y curl ca-certificates
   script=$(curl -fsSL https://raw.githubusercontent.com/omvekk/debian-proxy-setup/main/install.sh) && bash -c "$script"
   ```

   普通用户可将第二行的 `bash -c` 改为 `sudo bash -c`。下载失败时不会执行脚本。也可以克隆该仓库后运行 `sudo bash install.sh`。不要用 `curl | bash`，脚本需要读取你的输入。
3. 脚本自动检测候选网站并选择 REALITY 目标和 Hysteria2 HTTP/3 伪装网站，无需手动选择；公网 IPv4 自动检测失败时可输入地址。候选网站均不可用时脚本会停止。

脚本安装软件包，检查端口、生成密钥、配置官方 systemd 实例和自动证书，并导出配置。它不修改防火墙，不会覆盖已存在的本脚本配置。失败后请先查看日志和保留文件；不能直接重复安装以免意外覆盖。

## 客户端

- `/root/sing-box-dual/openclash-proxies.yaml` 包含两个 Mihomo `proxies` 节点片段，可合并到现有 OpenClash 配置，或作为兼容格式的节点提供者使用。它不是完整的分流配置。请使用支持 REALITY 和 Hysteria2 的 Mihomo 内核。
- `/root/sing-box-dual/links.txt` 含两个分享链接；`vless.png` 和 `hysteria2.png` 是二维码。安装完成时也会在终端打印二维码。小火箭导入后请分别测试；分享链接和 IP 证书的支持依赖客户端版本。
- 以上文件包含代理凭据，请仅通过可信渠道传输。配置文件为 `/etc/sing-box/dual.json`。

服务状态：`systemctl status sing-box@dual`；日志：`journalctl -u sing-box@dual -f`。IP 证书有效期仅约 6 天，由 sing-box 自动续期；长期保持 TCP 80 可达。安装脚本的服务状态检查不等同于从外网验证节点，请在两款客户端实际测试证书、导入及流量。若 VPS IP 变化，需要重新配置证书和客户端。

默认不开启 Salamander，以保留标准 HTTP/3 伪装。换用官方程序和伪装目标不能保证已有 IP 或协议在受限网络上可用。更多背景和官方来源见 [调研笔记](docs/research.md)。

网站检测从 VPS 出站进行：REALITY 检查 TLS 1.3、证书、HTTP/2 和首页 HTTP 200；Hysteria2 伪装站检查 HTTPS 证书及首页 HTTP 200。这些检查不能保证客户端网络对目标的可达性或 REALITY 握手在所有客户端上成功，且第三方网站可能随时改变。
