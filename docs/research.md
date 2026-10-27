# sing-box 双线路部署调研

调研日期：2026-10-28。以下以协议及项目的官方资料为依据；具体行为仍应在目标 VPS 与实际客户端版本上验证。

## 系统兼容性

- [sing-box 官方安装文档](https://sing-box.sagernet.org/installation/package-manager/)提供通用 Debian/APT 仓库和 systemd 管理方式，并没有对 Debian 12、Debian 13、Ubuntu 22.04、Ubuntu 24.04 逐一作兼容性认证。安装器针对这四个发行版版本使用该官方仓库；Ubuntu 24.04.1 属于 24.04 LTS。各系统上的实际安装与服务启动仍需实测，不能仅凭文档保证成功。
- 官方 Linux 构建配置包含 `with_quic` 和 `with_acme`；IP 证书依赖至少 sing-box 1.14.0，参见 [默认构建选项](https://github.com/SagerNet/sing-box/blob/testing/release/DEFAULT_BUILD_TAGS)和 [ACME 文档](https://sing-box.sagernet.org/configuration/shared/certificate-provider/acme/)。软件包能否安装还取决于官方仓库是否提供目标 CPU 架构的软件包。

## 安装与端口

- sing-box 官方提供 [Debian APT 仓库与 systemd 服务管理说明](https://sing-box.sagernet.org/installation/package-manager/)，应使用官方仓库而不是 Debian 发行版内版本或未经验证的二开程序。运行 `sing-box check` 检查配置，再启动并验证 systemd 服务。
- VLESS 监听 TCP 443，Hysteria2 监听 UDP 443；TCP 和 UDP 是不同传输协议，可同时使用相同数字端口。旧服务占用相应端口时会启动失败，安装程序应先检查并避免自动删除、停止或覆盖用户现有服务和配置。
- 如使用 HTTP-01 申请证书，公网 TCP 80 必须可达，签发和续期都需要验证通过；TCP 443 已被 REALITY 占用时不应依赖另一个进程的 TLS-ALPN-01。验证端口要求见 [Let's Encrypt 挑战类型](https://letsencrypt.org/docs/challenge-types/)。域名 A/AAAA 应指向可达的服务器；错误的 AAAA 记录会影响验证，参见 [Let's Encrypt IPv6 说明](https://letsencrypt.org/docs/ipv6-support/)。

## VLESS + REALITY

- [sing-box VLESS 入站](https://sing-box.sagernet.org/configuration/inbound/vless/) 配置用户 UUID 和可选 flow；客户端参数必须与服务端一致。`xtls-rprx-vision` 是可选 flow，需客户端支持。
- [sing-box TLS 文档](https://sing-box.sagernet.org/configuration/shared/tls/)列出了 REALITY 的握手目标、私钥和 short ID，可用 `sing-box generate reality-keypair` 生成密钥对。客户端需要对应公钥、short ID 和 SNI，私钥留在服务端。
- REALITY 的握手目标可以是第三方网站，并不要求用户拥有其域名。它与连接到 VPS 的地址不同。目标应从 VPS 可达，支持 TLS 1.3 和 HTTP/2，且 SNI 与目标匹配；[REALITY 项目](https://github.com/XTLS/REALITY/blob/main/README.en.md)提出了这些选址条件。目标站点可变，安装时应检查而非承诺永久可用。
- 更换官方程序并不必然解决现有 IP、端口、目标域名或协议被封的问题；需从用户的真实网络测试。

## Hysteria2、证书和 HTTP/3 伪装

- [sing-box Hysteria2 入站](https://sing-box.sagernet.org/configuration/inbound/hysteria2/)要求 TLS，并支持用户密码、可选带宽与 `masquerade`。1.11 起的 `masquerade` 可将认证失败的 HTTP/3 请求反向代理到指定 URL、提供文件或固定内容；不配置默认返回 404。
- HY2 的客户端应验证 VPS 提供的证书；建议使用用户控制、解析到 VPS 的域名和可信 CA 证书，客户端 SNI 与证书域名匹配，避免跳过证书验证。这个域名不同于 REALITY 目标域名。
- 为取得 HTTP/3 伪装，默认不启用 QUIC `salamander` 混淆；[Hysteria 官方文档](https://v2.hysteria.network/docs/advanced/Full-Server-Config/)明确说明启用混淆后不兼容标准 QUIC，不能继续表现为有效 HTTP/3 网站。伪装并不等于一定无法被识别，反代目标也需长期可达。
- 应考虑自动续期、续期后证书加载、密钥文件的访问权限以及 TCP 80/UDP 443 的系统防火墙与云防火墙。sing-box 1.14 文档已将旧版内联 `tls.acme` 标为弃用；版本相关变化参见 [TLS 文档](https://sing-box.sagernet.org/configuration/shared/tls/)。

### 不配置 VPS 域名的替代方案

- 以上建议使用域名并非硬性要求。Let's Encrypt 已提供公网 IP 地址证书，可用 IP 直接验证服务器身份，不需要 DNS；其有效期为 160 小时，必须可靠自动续期。参见 [Let's Encrypt IP 地址证书公告](https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability)。Certbot 支持 IP 证书及 standalone 模式，要求验证端口可达；具体客户端版本、Debian 13 安装方式、续期后 sing-box 重载以及两款客户端对 IP 证书的兼容性仍需实测，参见 [Certbot 官方说明](https://letsencrypt.org/2026/03/11/shorter-certs-certbot)。
- 也可使用自签名证书并在客户端固定证书 SHA-256 指纹。Hysteria 官方客户端和 URI 规范均支持这种方式，但分享链接的可选参数不保证所有第三方客户端都识别：应分别验证 OpenClash/Mihomo 和 Shadowrocket，不能只设置跳过验证就称为安全固定。证书更换后需要更新客户端指纹。参见 [Hysteria 客户端配置](https://v2.hysteria.network/docs/advanced/Full-Client-Config/) 和 [URI 规范](https://v2.hysteria.network/docs/developers/URI-Scheme/)。
- 无域名时 REALITY 仍须有可用的第三方握手目标；Hysteria2 的 HTTP/3 反代目标同样可以使用外部网站，但拥有 IP 证书不等于在证书层面伪装成该网站。

## 客户端与导出

- [Mihomo VLESS 文档](https://wiki.metacubex.one/en/config/proxies/vless/)列出 `uuid`、`flow`、`network` 和 `reality-opts`；[Mihomo TLS 文档](https://wiki.metacubex.one/en/config/proxies/tls/)定义 REALITY 公钥、short ID、TLS 指纹等；[Mihomo Hysteria2 文档](https://wiki.metacubex.one/en/config/proxies/hysteria2/)列出密码、SNI、证书验证和可选混淆字段。OpenClash 应使用支持这些功能的 Mihomo 内核，并按照其既有规则配置导入节点。
- [VLESS 分享链接提案](https://github.com/XTLS/Xray-core/discussions/716)定义 REALITY `pbk`、`sid` 等参数；[Hysteria2 URI 规范](https://v2.hysteria.network/docs/developers/URI-Scheme/)定义 `hysteria2://`、认证、SNI 和其他参数。链接或二维码包含客户端凭据，应仅保存在受限目录并通过可信渠道传递。
- [Shadowrocket App Store 更新记录](https://apps.apple.com/us/app/shadowrocket/id932747118)提到 VLESS、Hysteria 及 Hysteria2 YAML 修复，但未给出完整 URI/版本兼容保证；必须在实际 iOS 客户端验证两条链接和流量，无法仅根据服务端配置证明兼容。不同客户端版本、导入器对参数支持可能不同。
