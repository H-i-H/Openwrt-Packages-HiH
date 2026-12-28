#!/usr/bin/env bash
# 本地与 GitHub Actions 共用的编译环境准备脚本
set -euo pipefail
if [ "$(id -u)" -ne 0 ]; then SUDO=sudo; else SUDO=""; fi
$SUDO apt-get update
$SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y \
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
  gettext git libncurses-dev libssl-dev rsync unzip zlib1g-dev file \
  wget curl zstd xsltproc python3 python3-setuptools time zip
echo "编译环境 OK"
