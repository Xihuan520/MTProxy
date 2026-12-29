# MTProxy · 开源完整镜像说明

- **上游仓库**：https://github.com/TelegramMessenger/MTProxy
- **本镜像**：https://github.com/Xihuan520/MTProxy
- **镜像方式**：`git clone --mirror` + 全引用推送（只增不减，不做 `--prune`，不 `--force` 改写历史）
- **许可与署名**：上游为 GPLv2 / LGPLv2（仓库内 `GPLv2`、`LGPLv2` 原样保留），本镜像仅做完整归档，版权归 Telegram 与原作者；未修改任何上游许可证文本。
- **镜像时间**：2026-12-30（上游 master 快照 `96cfd2f`，2026-11-17）

## 已完整保留的内容

| 对象 | 上游 | 本镜像 |
| --- | --- | --- |
| 分支 | `master`（1 个） | `master`（1 个；顶端叠加纯新增文档提交，上游历史仍是祖先） |
| 标签 | `v1` | `v1`（指向上游同一提交 `f9158e3`） |
| 提交历史 | 67 个提交 | 67 个提交全量保留（+1 个文档提交） |
| PR 引用 | `refs/pull/*` 共 138 条（head/merge） | 逐一映射为分支 `pr/<编号>`、`pr/<编号>-merge` |
| Issues / PR 元数据 | 538 个 issue、76 个 PR | `meta/` 离线归档（含逐条评论、PR 评审） |
| Wiki | 已启用但无任何页面（`.wiki.git` 返回 Repository not found） | 如实记录于 `meta/WIKI-STATUS.txt` |
| Release 附件 | `v1` 发布无任何附件（API 校验 `assets` 长度为 0） | 本仓库 Release 补齐：离线归档、bundle、元数据、源码快照、自编译二进制、校验文件 |
| 子模块 | 无 `.gitmodules` | 无需处理 |

> 说明：`master` 顶端叠加的提交只新增 `MIRROR.md`、`mirror/sync-mtproxy-mirror.sh`、`mirror/fetch-required-files.sh` 三个文件，**不删除、不改写任何上游文件**；上游 `master` 始终是本地 `master` 的祖先（脚本每次同步都先合并上游再叠加文档）。需要与上游严格一致的代码请使用标签 `v1`（`f9158e3`）或 `git checkout 96cfd2f`。

## 目录结构

```
MIRROR.md                         本说明
mirror/sync-mtproxy-mirror.sh     幂等同步脚本（fetch / push / meta / docs / archive / release / verify）
mirror/fetch-required-files.sh    在可直连 Telegram 的机器上拉取 proxy-secret / proxy-multi.conf
（其余为上游原始文件，未改动）
```

## 一键重跑（幂等，不会删除任何引用或资产）

```bash
cd /home/user/Doubao/chats/38413320531861797/MTProxy
./sync-mtproxy-mirror.sh              # 全流程
STAGE=fetch ./sync-mtproxy-mirror.sh  # 只同步上游新提交
STAGE=verify ./sync-mtproxy-mirror.sh # 只做完整性校验
```

脚本行为约定：

1. 拉取上游 `refs/heads/*`、`refs/tags/*`、`refs/pull/*`，**不使用 `--prune`**，上游删掉的引用也继续保留在归档里；
2. 推送只做快进（不加 `--force`），已归档的历史不会被改写；
3. Release 上传统一 `gh release upload --clobber`，同名覆盖、异名保留，**任何情况下不删除已有资产**。

## 离线恢复

```bash
# 方式一：解包裸仓库
tar -xzf MTProxy-git-full-2026-12-30.tar.gz
git clone mtproxy.git MTProxy-restored && cd MTProxy-restored && git log --oneline -1

# 方式二：bundle
git clone MTProxy-full-2026-12-30.bundle MTProxy-restored

# 方式三：元数据
tar -xzf MTProxy-meta-2026-12-30.tar.gz && jq 'length' meta/issues.json
```

## 构建与运行（上游 README 摘要）

```bash
apt install -y build-essential libssl-dev zlib1g-dev
make -j"$(nproc)"          # 产物: objs/bin/mtproto-proxy
curl -s https://core.telegram.org/getProxySecret -o proxy-secret
curl -s https://core.telegram.org/getProxyConfig -o proxy-multi.conf
head -c 16 /dev/urandom | xxd -ps     # 生成自己的连接密钥
./objs/bin/mtproto-proxy -u nobody -p 8888 -H 443 -S <secret> \
    --aes-pwd proxy-secret proxy-multi.conf -M 1
```

本次在 Ubuntu 22.04 / gcc 11.4 / OpenSSL 3.0.2 / zlib 1.2.11 环境下 `make` 一次通过，产物 `mtproto-proxy` 已验证可运行（`-h` 正常输出 `mtproxy-0.02` 与提交号 `96cfd2f`）。

## 运行期文件为什么没放进仓库

`proxy-secret` 与 `proxy-multi.conf` 属于 Telegram 服务端的运行期配置，官方要求随用随取、建议每日更新，固化在仓库里会过期失效。本镜像的两个网络环境（云主机国内出口、本机 Windows）都访问不到 `core.telegram.org`（云主机 503、本机超时），抓取记录见 Release 内 `MTProxy-meta-*.tar.gz` 的 `meta/RUNTIME-FILES-STATUS.txt`。部署时请在可直连网络执行：

```bash
./mirror/fetch-required-files.sh .
```

## 合规提示

本镜像仅用于源码归档与技术研究，请遵守 GPLv2/LGPLv2 条款、所在国家/地区法律法规及 Telegram 服务条款；不得用于规避网络管理或任何违法用途。运行代理需自行承担网络与账号风险。
