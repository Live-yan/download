#!/usr/bin/env bash
# Run on a native Linux AArch64 runner. Use one isolated job per component.
set -euo pipefail
[[ "$(uname -m)" == aarch64 ]] || { echo "ARM64 runner required"; exit 1; }
component="$1"
out="$(realpath -m "$2")"
mkdir -p "$out"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
download() {
  curl --fail --location --retry 4 --retry-all-errors --connect-timeout 30 --max-time 1800 --output "$2" "$1"
}
sha256_check() { printf '%s  %s\n' "$1" "$2" | sha256sum -c -; }
arm_elf() { readelf -h "$1" | grep -E 'Machine:.*AArch64'; }
# The archives are left intact, including upstream notices and licenses.
fetch_sha() {
  local url="$1" name="$2" hash="$3"
  download "$url" "$out/$name"
  sha256_check "$hash" "$out/$name"
  printf '%s\t%s\t%s\n' "$name" "$url" "$hash" >> "$out/$component-sources.tsv"
}
split_large() {
  local f="$1"
  if (( $(stat -c %s "$f") >= 1900*1024*1024 )); then
    (cd "$out"; sha256sum "$(basename "$f")" > "$(basename "$f").complete.sha256")
    split -b 1800M -d -a 3 "$f" "$f.part-"
    rm -f "$f"
  fi
}
save_image() {
  local upstream="$1" expected="$2" image stem="$component-linux-arm64" ref actual
  image="$upstream"
  if [[ $# -ge 3 ]]; then image="$3"; fi
  ref="$upstream"
  if [[ -n "$expected" ]]; then ref="$upstream@$expected"; fi
  docker pull --platform linux/arm64 "$ref"
  docker tag "$ref" "$image"
  actual="$(docker image inspect "$image" --format '{{.Os}}/{{.Architecture}}')"
  [[ "$actual" == linux/arm64 ]]
  docker image inspect "$image" > "$out/$stem-image-info.json"
  docker image inspect "$image" --format 'image={{json .RepoTags}} digests={{json .RepoDigests}} platform={{.Os}}/{{.Architecture}}' | tee "$out/$stem-image.txt"
  printf 'source=%s\n' "$ref" >> "$out/$stem-image.txt"
  if docker save --help | grep -q -- --platform; then
    docker save --platform linux/arm64 "$image" | gzip -1 > "$out/$stem.tar.gz"
  else
    docker save "$image" | gzip -1 > "$out/$stem.tar.gz"
  fi
  gzip -t "$out/$stem.tar.gz"
  # Verify actual saved config rather than assuming the tag/platform is sufficient.
  python3 - "$out/$stem.tar.gz" "$image" <<'PY'
import json, sys, tarfile
with tarfile.open(sys.argv[1], 'r:gz') as t:
    manifests=json.load(t.extractfile('manifest.json'))
    assert len(manifests)==1, manifests
    m=manifests[0]
    assert sys.argv[2] in m['RepoTags'], m
    c=json.load(t.extractfile(m['Config']))
    assert c['os']=='linux' and c['architecture']=='arm64', c
PY
  split_large "$out/$stem.tar.gz"
}
case "$component" in
  gitlab-ce) save_image gitlab/gitlab-ce:19.7.0-ce.0 sha256:c11e60b349443d059c91536e00e0bce7ab8f983229f9adb95719bf3555a9e513 ;;
  mysql) save_image mysql:8.4.13.1 sha256:9383fe8488eed253a405b250b4bd621c7e9ad868b62002d71a310ee94feac17f ;;
  redis)
    save_image arm64v8/redis:8.8.6-trixie sha256:1019029324bac1c8e340c0f7cc2d2341c53834660990379dd2ab684f3e6af3ca redis:8.8.6
    fetch_sha https://github.com/redis/redis/archive/refs/tags/8.8.6.tar.gz redis-8.8.6-source.tar.gz fb917ac532b3d50a688f1b2f7adb1821d506d81b94b7b6b5d925a17b338290d8
    ;;
  nacos) save_image nacos/nacos-server:v3.3.1 sha256:dd14cc902434eca3707a7f98991b73a594313ea3cc505f8345082e08dfc3be2f ;;
  kafka) save_image apache/kafka:4.3.2 sha256:46381c24a695b004d4f0a3a1ca7e5f5de20b3e406b95ab31c05d33327f21339e ;;
  nginx) save_image nginx:1.30.9 sha256:3365b0811db5367912f2591c660ec6b4ec3795f3a9e02f675104d1bd25bbb652 ;;
  jdk)
    f=amazon-corretto-21.0.13.1.2-linux-aarch64.tar.gz
    fetch_sha "https://corretto.aws/downloads/resources/21.0.13.1.2/$f" "$f" 55751c47c7e3be3b33af43ccdcf3a6f4814d308390b7400477594d421bd16a53
    mkdir extract; tar -xzf "$out/$f" -C extract --strip-components=1
    arm_elf extract/bin/java; extract/bin/java -version
    download https://github.com/corretto/corretto-21/archive/refs/tags/21.0.13.1.2.tar.gz "$out/jdk-corretto-21.0.13.1.2-source.tar.gz"
    ;;
  nodejs)
    f=node-v22.24.0-linux-arm64.tar.xz
    fetch_sha "https://nodejs.org/dist/v22.24.0/$f" "$f" 2c80687029b236cb3db838be270e061391b6cee0bf32ac9aa303a3f15c405152
    mkdir extract; tar -xJf "$out/$f" -C extract --strip-components=1
    arm_elf extract/bin/node; extract/bin/node --version; PATH="$work/extract/bin:$PATH" extract/bin/npm --version
    ;;
  maven)
    f=apache-maven-3.9.16-bin.tar.gz
    url="https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/3.9.16/$f"
    # Central and ASF CDN host the same version; keep the pinned official SHA512.
    if ! curl --fail --location --retry 1 --connect-timeout 15 --max-time 120 --output "$out/$f" "$url"; then
      url="https://dlcdn.apache.org/maven/maven-3/3.9.16/binaries/$f"
      if ! curl --fail --location --retry 1 --connect-timeout 15 --max-time 120 --output "$out/$f" "$url"; then
        url="https://archive.apache.org/dist/maven/maven-3/3.9.16/binaries/$f"
        download "$url" "$out/$f"
      fi
    fi
    printf '%s  %s\n' 831a8591fe20c8243b1dbe7d71e3244f31d1665b0804b2e825e38cbbe5ce0cafb8338851f90780735568773e0a6cd07bbec107cda0b896b008b861075358b6f6 "$out/$f" | sha512sum -c -
    printf '%s\t%s\t%s\n' "$f" "$url" "official SHA512 verified" > "$out/$component-sources.tsv"
    mkdir extract; tar -xzf "$out/$f" -C extract --strip-components=1; extract/bin/mvn -version
    ;;
  docker)
    f=docker-29.10.2.tgz
    url="https://download.docker.com/linux/static/stable/aarch64/$f"
    download "$url.sha256" checksum
    hash="$(awk 'NR==1 {print $1}' checksum)"
    [[ "$hash" =~ ^[0-9a-fA-F]{64}$ ]]
    fetch_sha "$url" "$f" "$hash"
    mkdir extract; tar -xzf "$out/$f" -C extract
    for bin in docker dockerd containerd containerd-shim-runc-v2 runc; do arm_elf "extract/docker/$bin"; done
    extract/docker/docker --version
    ;;
  compose)
    f=docker-compose-linux-aarch64
    fetch_sha "https://github.com/docker/compose/releases/download/v5.8.1/$f" "$f" e169103deb35aa6633a78eca0a2a0658275d573dd689a33c839c71badfa00cce
    chmod +x "$out/$f"; arm_elf "$out/$f"; "$out/$f" version
    ;;
  minio)
    # The upstream CE project stopped publishing binaries and has been archived.
    # Build the last named security release, not a vulnerable older official image.
    version=RELEASE.2025-10-15T17-29-55Z
    git clone --depth 1 --branch "$version" https://github.com/minio/minio.git source
    cd source
    git rev-parse HEAD | tee "$out/minio-commit.txt"
    export GOTOOLCHAIN=go1.24.8 GOOS=linux GOARCH=arm64 CGO_ENABLED=0
    go version
    go mod download
    go mod verify
    go mod vendor
    flags="$(MINIO_RELEASE=RELEASE MINIO_HOTFIX=offline-repack go run -mod=vendor buildscripts/gen-ldflags.go 2025-10-15T17:29:55Z)"
    go build -mod=vendor -tags kqueue -trimpath -ldflags "$flags" -o "$work/minio" .
    arm_elf "$work/minio"; "$work/minio" --version
    cp LICENSE "$work/"
    tar -czf "$out/minio-$version-linux-arm64.tar.gz" -C "$work" minio LICENSE
    # Preserve the tag, all source and build-time dependency sources, with build instructions.
    printf '%s\n' "GOTOOLCHAIN=go1.24.8 CGO_ENABLED=0 GOARCH=arm64 GOOS=linux go build -mod=vendor -tags kqueue -trimpath -ldflags '$flags' -o minio ." > OFFLINE-BUILD.txt
    tar --exclude=.git -czf "$out/minio-$version-corresponding-source.tar.gz" -C "$work" source
    split_large "$out/minio-$version-corresponding-source.tar.gz"
    ;;
  *) exit 2 ;;
esac
cd "$out"
# Unique manifest per component; checksum complete contents and every split part.
find . -maxdepth 1 -type f ! -name '*-SHA256SUMS' -printf '%f\0' | sort -z | xargs -0 -r sha256sum > "$component-SHA256SUMS"
sha256sum -c "$component-SHA256SUMS"
