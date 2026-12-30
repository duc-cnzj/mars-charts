# mars helm charts

mars 是一个 devops 工具的 Helm Chart，提供 standalone（单机）与 cluster（集群）两种部署模式。

- [xuanji golang version](https://github.com/DuC-cnZj/xuanji)

## 快速开始

```bash
# 1. 添加仓库
helm repo add mars-charts https://duc-cnzj.github.io/mars-charts/

# 2. 查看可安装版本
helm search repo mars-charts

# 3. 安装（默认 standalone 模式）
helm upgrade --install mars mars-charts/mars -n mars --create-namespace \
  -f values.yaml
```

安装完成后按 `helm status mars -n mars` 或 `kubectl get pods -n mars` 查看访问方式。

## 部署模式

| 模式 | 说明 | 关键配置 |
|------|------|----------|
| `standalone`（默认） | 单机，内置 sqlite | `mode: "standalone"`，`standalone_conf` 填单机配置 |
| `cluster` | 集群，依赖 redis + mysql | `mode: "cluster"`，`cluster_conf` 填集群配置 |

- `mars/standalone_values.yaml` 单机部署示例
- `mars/cluster_values.yaml` 集群部署示例

```bash
# 集群模式需要 redis（chart 内置依赖，condition: redis.enabled）
redis:
  enabled: true
  master:
    persistence:
      enabled: false
  auth:
    password: "mars-redis-password"
  replica:
    replicaCount: 0
```

## 参数说明

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `image.repository` | `registry.cn-hangzhou.aliyuncs.com/duc-cnzj/mars` | 镜像仓库 |
| `image.tag` | `latest` | 镜像版本 |
| `mode` | `standalone` | 部署模式，`standalone` 或 `cluster` |
| `standalone_conf` / `cluster_conf` | 空 | 应用配置（db / gitlab / oidc / 私钥等）；v6.7.0+ 必须配置 `admin_password` 或 OIDC 及 `private_key`，空配置无法启动 |
| `metrics.enabled` | `true` | 是否开启 Prometheus metrics（端口 9091） |
| `persistent.enabled` | `false` | 持久化，使用 S3 时可不开 |
| `persistent.storage` | `10Gi` | PVC 容量 |
| `ingress.enabled` | `false` | 开启 HTTP Ingress |
| `service.type` | `ClusterIP` | 服务类型，可改 `NodePort`/`LoadBalancer` |
| `grpc.enabled` | `false` | 开启 gRPC Service/Ingress（端口 50000） |
| `canary.enabled` | `false` | 开启金丝雀发布（v1.9.0+） |

完整参数见 `mars/values.yaml`。

### 应用配置要点（v6.7.0+ / v6.8.0+）

- `admin_password`：必填，除非至少启用一个 OIDC；支持明文 / bcrypt / Argon2 PHC 哈希，`123456` 会触发启动告警；留空且未启用 OIDC 时启动失败（内置密码登录在仅 OIDC 模式下自动禁用）。v6.8.0+ 可用 `app encrypt-password` 输入明文后同时生成 bcrypt / argon2id / argon2i 密文。
- `private_key`：必填，JWT 签发/验签用 RSA 私钥 PEM，建议 ≥ 2048 位（`openssl genrsa -out key.pem 2048`）；弱于 2048 位启动告警。
- `auth_access_token_ttl`：v6.8.0+ 会话 access token（JWT）有效期，默认 `30m`；过期后前端用 refresh token 无感换发。
- `auth_refresh_token_ttl`：v6.8.0+ refresh token 有效期，默认 `4h`；每次轮换按新签发的 token 重新起算（滑动续期）。
- `auth_session_max_ttl`：v6.8.0+ 登录会话（refresh token 登录链）绝对寿命上限，默认 `168h`（7 天），超过后需重新登录。
- `trusted_proxy_cidrs`：部署在 Ingress / nginx 之后须配置代理网段（CIDR），否则审计与登录失败限流按代理 IP 计数。
- `cors_allowed_origins`：默认仅允许同源；需要跨域时列白名单，`"*"` 恢复允许任意来源。
- `cache_driver`：cluster 多副本请用 `"db"`，否则登录失败计数只在单副本内生效。
- `db_auto_migrate`：v6.7.0 新增 `files.owner_email` 列、v6.8.0 新增 `refresh_tokens` 表，设为 `true` 启动时自动迁移，或手工执行迁移 SQL：`ALTER TABLE files ADD COLUMN owner_email varchar(255) NOT NULL DEFAULT '' AFTER username`；`refresh_tokens` 见下方升级说明。

## 升级到 v6.8.0 注意

- 新增 `refresh_tokens` 表：设 `db_auto_migrate: true`，或手工执行：

```sql
CREATE TABLE `refresh_tokens` (
  `id` bigint NOT NULL AUTO_INCREMENT,
  `created_at` datetime NOT NULL,
  `updated_at` datetime NOT NULL,
  `token_hash` varchar(64) NOT NULL,
  `family_id` varchar(64) NOT NULL,
  `email` varchar(255) NOT NULL DEFAULT "",
  `user_info` json NULL,
  `expired_at` datetime NOT NULL,
  `family_expires_at` datetime NOT NULL,
  `used_at` datetime NULL,
  `revoked_at` datetime NULL,
  PRIMARY KEY (`id`),
  INDEX `refreshtoken_family_id` (`family_id`),
  INDEX `refreshtoken_expired_at` (`expired_at`),
  UNIQUE INDEX `token_hash` (`token_hash`)
) CHARSET utf8mb4 COLLATE utf8mb4_bin;
```

- 前后端建议同批发布：新前端自动续期依赖 `/api/auth/refresh`；旧前端在 access token 过期（默认 30m）后需重新登录一次。发版前签发的 12h JWT 在各自 exp 前仍有效。
- 镜像版本建议显式固定 `image.tag: "v6.8.0"`（默认 `latest` 会拉最新镜像）。

## 升级到 v6.7.0 注意

- 旧示例里的 `admin_password: "123456"` 与 1024 位示例 RSA `private_key` 必须更换：新版启动会对两者告警，共享私钥也不应继续使用。
- `standalone_conf` / `cluster_conf` 为空、缺少 `admin_password`（且未启用 OIDC）或缺少 `private_key` 将无法启动。
- Ingress 后部署请补 `trusted_proxy_cidrs`（如 nginx-ingress 网段）；cluster 多副本请补 `cache_driver: "db"`。
- 确保 `files.owner_email` 迁移已执行（`db_auto_migrate: true` 或手工执行上述 ALTER），否则旧库查询 files 表会因缺列失败。
- 镜像版本建议显式固定 `image.tag: "v6.7.0"`（默认 `latest` 会拉最新镜像）。

## 金丝雀发布（v1.9.0+）

依赖 `nginx-ingress` controller，按 **cookie** 或 **header** 将命中流量转发到新版本。

> 分流规则**写死在 chart 模板里，不是 values 旋钮**：
> - `canary-by-cookie: "mars_gray"` 与 `canary-by-header: "mars_gray"`，两者值恰为 `always` 才算命中
>   （`always`/`never` 是 ingress 的协议字面量，只识别这两个，其余值一律回落稳定版）。
> - **求值顺序：`canary-by-header` > `canary-by-cookie` > `canary-by-weight`**（ingress 官方文档
>   "Canary rules are evaluated in order of precedence"）。即：带了 `mars_gray` header 就只看 header，
>   没带（或值非 `always`/`never`）才回落看 cookie。副产品：`-H "mars_gray: never"` 可**强制**回稳定版，
>   连 cookie 是 `always` 也压不住 —— 这正是运维临时改通道要的语义。
> - cookie 名/header 名与前端 `src/hooks/useGrayChannel.ts` 的 `GRAY_COOKIE` 逐字一致。前端只写 cookie：
>   浏览器无法给「文档请求」附加自定义 header，header 通道留给 curl / 网关 / 运维手动用。
> - 不提供 header-pattern / header-value / weight 入口 —— 多一维多一处歧义；weight 还会让「谁在灰度」
>   从可审计的名单退化成随机比例。

**工作原理**

- 新版本镜像跑在独立的 `*-canary` Deployment 上，与 stable Deployment 共存
- canary 资源 selector 带 `app.kubernetes.io/component: canary`；stable 资源（Deployment/Service）selector 统一用 `{name, instance, component: stable}`，与 canary 完全不相交（Deployment/ReplicaSet 层零重叠），stable Service 精确选中 stable pod，天然排除 canary pod（`Service.spec.selector` 只支持 `map[string]string`，不能像 Deployment 那样用 `matchExpressions`）
- stable Deployment 的 selector 恒定 `{name, instance, component: stable}`（不随 `canary.enabled` 变化），所以开关 canary 不会触发 `field is immutable` 报错
- canary Ingress 通过 nginx 注解把匹配的流量转发到 `*-canary` Service

**前提**

- `ingress.enabled: true`（需要主 Ingress 存在，canary 规则必须与主 Ingress 的 host/path 一致）
- 集群安装的是 nginx-ingress controller

**开启方式**

```yaml
ingress:
  enabled: true
  className: nginx
  hosts:
    - host: mars.k8s.local
      paths:
        - path: /
          pathType: Prefix

canary:
  enabled: true
  image:
    tag: "v2.0.0"        # 金丝雀新版本
  replicas: 1
```

**验证**

```bash
# 正常请求走 stable
curl -H "Host: mars.k8s.local" http://<ingress-ip>/
# 带 cookie 的请求走 canary（值必须恰为 always；never 或其它值一律回落 stable）
curl -H "Host: mars.k8s.local" -H "Cookie: mars_gray=always" http://<ingress-ip>/
# 带 header 的请求同样走 canary
curl -H "Host: mars.k8s.local" -H "mars_gray: always" http://<ingress-ip>/
# header 优先级高于 cookie：即使 cookie=always，header=never 也会强制回 stable
curl -H "Host: mars.k8s.local" -H "Cookie: mars_gray=always" -H "mars_gray: never" http://<ingress-ip>/
```

验证通过后，把新版本提升为正式版本，关闭 canary：

```yaml
image:
  tag: "v2.0.0"
canary:
  enabled: false
```

> **旧版本升级注意**：
> - **v1.9.0 已开启过 canary 的集群**：stable selector 本就是 `{name, instance, component: stable}`，
>   与本版本一致，**无需 `--force`，直接 `helm upgrade`（零停机）**。
> - **v1.9.0 未开启过 canary / v1.8.x 及更早的集群**：旧 selector 是 `{name, instance}`，升级后变为
>   `{name, instance, component: stable}`。K8s 不允许修改 Deployment 的 selector，直接 `helm upgrade`
>   会报 `spec.selector: field is immutable`，需一次性 `helm upgrade --install mars ... --force`
>   （会删除并重建资源，有短暂重启）对齐新 selector。
> - **v1.9.1 是坏版本**：它在 stable Service selector 里错误地用了 `matchExpressions`
>   （Service 不支持），`helm upgrade` 会报 `cannot unmarshal array into ServiceSpec.spec.selector`。
>   不要使用 v1.9.1，直接用 v1.9.2+。

## 发布新版本

```bash
./publish.sh
```

`publish.sh` 会执行 `helm package` + `helm repo index`，生成 `docs/mars-<version>.tgz` 并更新 `docs/index.yaml`。推送后 GitHub Pages 仓库即可生效。

## 项目结构

```
mars/                 # chart 源码
  templates/
    deployment.yaml   # 主 Deployment
    canary-deployment.yaml  # 金丝雀 Deployment（canary.enabled 时渲染）
    canary-service.yaml     # 金丝雀 Service
    canary-ingress.yaml     # 金丝雀 Ingress（nginx canary 注解）
  values.yaml         # 默认参数
  standalone_values.yaml    # 单机部署示例
  cluster_values.yaml       # 集群部署示例
docs/                 # GitHub Pages：index.yaml + 各版本 .tgz
publish.sh            # 打包并更新 repo index
```
