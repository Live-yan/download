# 飞腾 / 麒麟 V11 ARM64 Docker 离线合集
适用目标：PVE ARM64 上的 Kylin-Desktop-V11-2603-Release-20260228-ARM64.iso 虚拟机。不是麒麟厂商认证包；需在目标虚拟机验证。安装前确认 `uname -m` 为 aarch64、内核支持 cgroups、overlayfs、网络桥和 iptables/nftables，系统目录可写，勿关闭麒麟安全保护。缺少依赖用同版麒麟官方离线软件源补齐，不混装其他发行版包。

## 1. 下载解包
下载本 Release 全部 .tar.part-*，放入同一目录。
```bash
cat Kylin-V11-ARM64-Docker-offline.tar.part-* | tar -xf -
cd Kylin-V11-ARM64-Docker
```
images/ 中每个文件是独立 docker save 归档，host/ 中是虚拟机安装 Docker Engine 29.10.2 及 Compose 5.8.1 所需原生包；sources/ 保存相关来源源码。不是把 Docker daemon 本身放入 Docker 容器。

| 软件 | 镜像标签 |
|---|---|
| GitLab CE | gitlab/gitlab-ce:19.7.0-ce.0 |
| MySQL | mysql:8.4.13.1 |
| Redis | redis:8.8.6 |
| Nacos | nacos/nacos-server:v3.3.1 |
| MinIO CE | local/minio:RELEASE.2025-10-15T17-29-55Z |
| Kafka | apache/kafka:4.3.2 |
| Nginx | nginx:1.30.9 |
| JDK | amazoncorretto:21.0.13 |
| Maven | maven:3.9.16-amazoncorretto-21 |
| Node.js | node:22.24.0-bookworm-slim |

MinIO 为自构建镜像（上游仓库已归档），仅作隔离开发/评估，不当作仍受维护的生产版。镜像用最后命名安全修复标签的 ARM64 二进制构建。

## 2. 虚拟机中离线安装 Docker
若系统已安装 Docker、containerd，请先验证版本和数据路径，不直接覆盖。新装测试机：
```bash
tar -xzf host/docker-29.10.2.tgz
file docker/docker docker/dockerd docker/containerd
sudo install -m 0755 docker/* /usr/local/bin/
sudo install -d /usr/local/lib/docker/cli-plugins
sudo install -m 0755 host/docker-compose-linux-aarch64 /usr/local/lib/docker/cli-plugins/docker-compose
sudo /usr/local/bin/docker --version
sudo /usr/local/bin/docker compose version
sudo /usr/local/bin/dockerd
```
另一个终端执行 `sudo docker info`，成功后根据系统策略建立 systemd 服务管理。Docker socket 相当于 root 权限，不向公网开放或随意授权。具体参考 https://docs.docker.com/engine/install/binaries/ 。

## 3. 离线导入镜像
```bash
for f in images/*-linux-arm64.tar.gz; do sudo docker load -i "$f" || break; done
sudo docker image ls
sudo docker image inspect mysql:8.4.13.1 --format '{{.Os}}/{{.Architecture}}'
sudo docker run --rm --pull=never --network none amazoncorretto:21.0.13 java -version
sudo docker run --rm --pull=never --network none maven:3.9.16-amazoncorretto-21 mvn -v
sudo docker run --rm --pull=never --network none node:22.24.0-bookworm-slim node -v
```
每个服务使用单独容器和持久化卷；Compose 使用确切标签并设置 `pull_policy: never`。使用 `docker compose up -d --pull never --no-build`，不要执行 compose pull。GitLab、MySQL、Redis、Nacos、Kafka、MinIO、Nginx 启动参数、凭据和绑定地址请按实际网络配置，JDK/Maven/Node.js 属于命令型开发工具，通常按任务运行而非长期后台运行。Maven/npm 的项目依赖还需另行提前下载。

原始六个服务镜像、Docker/Compose 和源包从已验证的 [原 Release](https://github.com/Live-yan/download/releases/tag/kylin-v11-arm64-52545186366) 复用。其余镜像在原生 ARM64 Actions 上校验，包括 Docker save 的平台字段；MinIO 对应源码及 Dockerfile 在 sources/。保留原包的许可证和 notices。未在飞腾麒麟真机进行完整服务部署验收。
