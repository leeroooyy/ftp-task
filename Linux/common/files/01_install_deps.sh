#!/bin/bash
set -euo pipefail

if   command -v apt-get >/dev/null; then PM=apt
elif command -v dnf     >/dev/null; then PM=dnf
elif command -v zypper  >/dev/null; then PM=zypper
else echo "Unsupported package manager"; exit 1
fi
echo "Package manager: $PM"

case "$PM" in
  apt)
    export DEBIAN_FRONTEND=noninteractive
    APT="apt-get -y -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
    PKGS=(ca-certificates curl jq tar gzip openssl build-essential libssl-dev libpam0g-dev libcap-dev libcrypt-dev)
    for i in 1 2 3 4 5; do
      if $APT update && $APT full-upgrade && $APT install "${PKGS[@]}"; then break; fi
      if [ "$i" -eq 5 ]; then echo "apt failed 5 times"; exit 1; fi
      echo "apt failed (mirror sync?), retry $i/5 in 60s"
      sleep 60
    done
    ;;

  dnf)
    dnf -y install dnf-plugins-core || true
    for repo in $(dnf repolist --all 2>/dev/null | awk '{print $1}' | grep -E '^(crb|codeready-builder.*rpms)$' || true); do
      echo "Enabling repo $repo"
      dnf config-manager --set-enabled "$repo" || dnf config-manager setopt "$repo.enabled=1" || true
    done
    dnf -y upgrade
    dnf -y install ca-certificates jq tar gzip openssl gcc make openssl-devel pam-devel libcap-devel libxcrypt-devel
    if ! curl -V | grep -qw ftps; then
      dnf -y swap curl-minimal curl || dnf -y install --allowerasing curl
    fi
    ;;

  zypper)
    for i in $(seq 1 60); do
      zypper --non-interactive lr >/dev/null 2>&1 && break
      echo "Waiting for SUSE repositories... ($i/60)"
      sleep 10
    done
    zypper --non-interactive --gpg-auto-import-keys refresh
    zypper --non-interactive update
    zypper --non-interactive install ca-certificates curl jq tar gzip openssl gcc make libopenssl-devel pam-devel libcap-devel
    if zypper --non-interactive search -x libxcrypt-devel >/dev/null 2>&1; then
      zypper --non-interactive install libxcrypt-devel
    fi
    ;;
esac

gcc --version | head -n 1
openssl version
curl -V | grep -E '^Protocols:'
curl -V | grep -qw ftps || { echo "curl without FTPS support"; exit 1; }
