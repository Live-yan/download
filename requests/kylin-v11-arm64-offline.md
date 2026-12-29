# 银河麒麟桌面 V11 ARM64（飞腾）离线安装包

目标 ISO：Kylin-Desktop-V11-2603-Release-20260228-ARM64.iso。这里是 Linux AArch64/ARM64 通用软件包，不代表厂商对具体飞腾 CPU 或该 ISO 的兼容性认证。GitHub ARM64 runner 用于架构、校验和部分版本启动检查；麒麟真机仍需验证。以下均为离线安装/导入说明，不是生产上线或自动安装脚本。

## 清单

| 软件 | 版本 | 交付类型 |
|---|---|---|
| GitLab CE | 19.7.0-ce.0 | Linux ARM64 Docker 镜像 |
| MySQL | 8.4.13.1 LTS | Linux ARM64 Docker 镜像 |
| Redis | 8.8.6 | ARM64 Debian trixie 官方镜像（恢复标签 redis:8.8.6） |
| Nacos | 3.3.1 | Linux ARM64 Docker 镜像 |
| MinIO CE | RELEASE.2025-10-15T17-29-55Z | 根据上游标签自编译 ARM64 原生程序、完整对应构建源码及依赖 |
| Kafka | 4.3.2 | Linux ARM64 Docker 镜像，KRaft 模式无需 ZooKeeper |
| Nginx | 1.30.9 | Linux ARM64 Docker 镜像 |
| JDK | Amazon Corretto 21.0.13.1.2 LTS | Linux AArch64 tar.gz |
| Maven | 3.9.16 | 通用 tar.gz，需要 JDK |
| Node.js | 22.24.0 LTS | Linux ARM64 tar.xz，含 npm |
| Docker Engine | 29.10.2 | 官方 Linux AArch64 静态 tgz |
| Docker Compose | v5.8.1 | AArch64 CLI 插件 |

MinIO 社区仓库已归档，官方停止发布新版预编译包；此包为基于最后命名安全修复标签的自构建归档，仅供评估/迁移，不能视为仍受维护的安全生产版本。不要把旧官方镜像当作已修补的新版本。详见 https://github.com/minio/minio/releases/tag/RELEASE.2025-10-15T17-29-55Z 。

## 一、目标机预检与校验

先将同一次 Release 的所有需要的软件包、校验清单和安装指南复制到一个空目录。分片和对应校验文件必须来自同一个 Release。不要在已有运行实例上直接覆盖。

```bash
uname -m                       # 必须 aarch64
uname -r
cat /etc/os-release
getconf GNU_LIBC_VERSION
stat -fc %T /sys/fs/cgroup
command -v iptables
command -v tar gzip xz sha256sum
df -h
for f in *-SHA256SUMS; do sha256sum -c "$f" || exit 1; done
```

Node.js 22 上游 Linux ARM64 可执行文件要求 glibc >= 2.28、内核 >= 4.18，并需要兼容 libstdc++。Docker 静态发行包需要系统支持 cgroup、namespaces、overlayfs、iptables/nftables、网络桥等；如果宿主缺少依赖，优先从对应 V11 ARM64 官方安装介质/软件源提前取得匹配的依赖 DEB，不能直接混用 Ubuntu 或其他版本的包，也不要为运行容器关闭麒麟安全机制。按现场策略检查只读系统目录/磐石保护。

## 二、JDK / Maven / Node.js 原生工具

例：新建自己的工具目录，不覆盖系统自带的 Java/Node。

```bash
mkdir -p "$HOME/offline-tools/java" "$HOME/offline-tools/maven" "$HOME/offline-tools/node"
tar -xzf amazon-corretto-21.0.13.1.2-linux-aarch64.tar.gz -C "$HOME/offline-tools/java" --strip-components=1
tar -xzf apache-maven-3.9.16-bin.tar.gz -C "$HOME/offline-tools/maven" --strip-components=1
tar -xJf node-v22.24.0-linux-arm64.tar.xz -C "$HOME/offline-tools/node" --strip-components=1
export JAVA_HOME="$HOME/offline-tools/java"
export MAVEN_HOME="$HOME/offline-tools/maven"
export PATH="$JAVA_HOME/bin:$MAVEN_HOME/bin:$HOME/offline-tools/node/bin:$PATH"
java -version
mvn -v
node -v
npm -v
```

确认成功后可自行将 export 追加到 shell 配置。通用 Maven、Node.js 离线包仅包含工具；项目依赖需根据实际 pom.xml、package-lock.json 等提前缓存，离线环境不能临时下载包。

## 三、Docker Engine / Docker Compose（新装测试机）

如果已经安装 Docker/containerd，请先确认现有版本和数据路径，勿直接覆盖。官方静态 Docker 适合未受支持系统的测试/离线场景，需要自行维护安全更新。

```bash
command -v docker || true
command -v dockerd || true
tar -xzf docker-29.10.2.tgz
file docker/docker docker/dockerd docker/containerd
# 确认以上架构均为 aarch64，且不存在需保留的同名系统程序。
sudo install -m 0755 docker/* /usr/local/bin/
sudo mkdir -p /usr/local/lib/docker/cli-plugins
sudo install -m 0755 docker-compose-linux-aarch64 /usr/local/lib/docker/cli-plugins/docker-compose
/usr/local/bin/docker --version
/usr/local/bin/docker compose version
# 新装测试机先前台启动。不要同时运行现有的 dockerd。
sudo /usr/local/bin/dockerd
```

在另一个终端验证 `sudo /usr/local/bin/docker info`，确认运行正常后使用适合实际系统的 systemd 服务管理。若 /usr/local 不可写或安全策略禁止，使用厂商支持的安装路径和包，不强制解除保护。不开放 TCP Docker daemon，不将普通用户随意加入 docker 组。官方说明 https://docs.docker.com/engine/install/binaries/ 。

## 四、容器镜像离线导入

先校验已下载的组件文件。常规文件可以直接 `docker load -i`；如果 Release 中出现 .part-000 等分片，使用下例重组并校验完整文件。例（gitlab-ce，只有分片时使用）：

```bash
cat gitlab-ce-linux-arm64.tar.gz.part-* > gitlab-ce-linux-arm64.tar.gz
sha256sum -c gitlab-ce-linux-arm64.tar.gz.complete.sha256
```

依次导入需要的镜像：

```bash
sudo docker load -i gitlab-ce-linux-arm64.tar.gz
sudo docker load -i mysql-linux-arm64.tar.gz
sudo docker load -i redis-linux-arm64.tar.gz
sudo docker load -i nacos-linux-arm64.tar.gz
sudo docker load -i kafka-linux-arm64.tar.gz
sudo docker load -i nginx-linux-arm64.tar.gz
sudo docker image ls
sudo docker image inspect mysql:8.4.13.1 --format '{{.Os}}/{{.Architecture}}'
sudo docker run --rm --pull=never --network none nginx:1.30.9 nginx -v
```

镜像导入后使用原始标签（详见上表和每个 image-info.json），后续 compose 配置可用 image 及 pull_policy: never，避免联网。Nacos 单机/集群、MySQL 数据卷、GitLab external_url/内存、Kafka KRaft 监听地址、Nginx 站点配置由实际环境决定；务必配置独立强密码、持久数据目录及网络访问范围。导入镜像不是生产实例启动验收。

## 五、MinIO（不需要 Docker）

```bash
mkdir -p "$HOME/offline-tools/minio"
tar -xzf minio-RELEASE.2025-10-15T17-29-55Z-linux-arm64.tar.gz -C "$HOME/offline-tools/minio"
"$HOME/offline-tools/minio/minio" --version
# 仅本机测试；预先在安全环境设置 MINIO_ROOT_USER、MINIO_ROOT_PASSWORD。
mkdir -p "$HOME/minio-test-data"
"$HOME/offline-tools/minio/minio" server "$HOME/minio-test-data" --address 127.0.0.1:9000 --console-address 127.0.0.1:9001
```

源代码和依赖另附 *-corresponding-source.tar.gz；如分片则同样重组且校验。使用 AGPLv3，并保留上游 LICENSE。来源清单及镜像内容保留许可证与版权，不删除原始 notices。

## 六、上游来源与许可证

这些发行物是上游开放源代码分发或明确标识的自构建版本，不是麒麟官方适配包。镜像 digest/实际平台和二进制下载来源、校验详见各附件。应用、基础镜像和依赖各自许可证仍适用，原包保持不变；对应源码、构建脚本和许可信息可在以下上游取得：

- GitLab CE: https://gitlab.com/gitlab-org/gitlab-foss ; Omnibus https://gitlab.com/gitlab-org/omnibus-gitlab ; https://docs.gitlab.com/administration/package_information/licensing/
- MySQL: https://dev.mysql.com/downloads/mysql/ ; https://github.com/mysql/mysql-server ; 官方容器 https://github.com/docker-library/mysql
- Redis: 同版源包附 Release，https://github.com/redis/redis/tree/8.8.6 ; https://github.com/docker-library/redis
- Nacos: https://github.com/alibaba/nacos/tree/3.3.1 ; https://github.com/nacos-group/nacos-docker
- Kafka: https://archive.apache.org/dist/kafka/4.3.2/ ; https://github.com/apache/kafka/tree/4.3.2
- Nginx: https://nginx.org/download/ ; https://github.com/nginx/docker-nginx
- Corretto: 同版源包附 Release，https://github.com/corretto/corretto-21/tree/21.0.13.1.2
- Maven: https://archive.apache.org/dist/maven/maven-3/3.9.16/source/
- Node.js: https://nodejs.org/dist/v22.24.0/
- Docker Engine: https://github.com/moby/moby ; https://github.com/docker/cli ; https://github.com/containerd/containerd ; https://github.com/opencontainers/runc
- Compose: https://github.com/docker/compose/tree/v5.8.1
- MinIO：上游标签及对应构建源码另附，https://github.com/minio/minio/tree/RELEASE.2025-10-15T17-29-55Z
