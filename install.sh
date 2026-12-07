#!/bin/bash
# Osta 맥 설치 스크립트
#   curl -fsSL https://raw.githubusercontent.com/Lab-Dawn/osta-releases/main/install.sh | bash
#
# 브라우저로 받으면 macOS 가 격리 표시(quarantine)를 붙여, 응용 프로그램 폴더로
# 옮기지 않고 열면 자동 업데이트가 실패한다. curl 로 받으면 표시가 붙지 않는다.
# 스크립트 전체를 main 함수로 감싸, 덜 받아진 채 실행되는 일이 없게 한다.
set -euo pipefail

main() {
  local REPO="https://github.com/Lab-Dawn/osta-releases/releases/latest/download"

  if [ "$(uname -s)" != "Darwin" ]; then
    echo "이 스크립트는 맥 전용입니다. 윈도우는 https://github.com/Lab-Dawn/osta-releases/releases/latest 에서 exe 를 받으세요." >&2
    exit 1
  fi

  local ARCH
  if [ "$(uname -m)" = "arm64" ] || [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = "1" ]; then
    ARCH=arm64
  else
    ARCH=x64
  fi

  echo "▶ 최신 버전을 확인합니다…"
  local VERSION
  VERSION=$(curl -fsSL "$REPO/latest-mac.yml" | awk '/^version:/ {print $2; exit}')
  if [ -z "$VERSION" ]; then
    echo "최신 버전을 찾지 못했습니다. 인터넷 연결을 확인해 주세요." >&2
    exit 1
  fi
  echo "  Osta $VERSION ($ARCH)"

  local DEST="${OSTA_INSTALL_DIR:-}"
  if [ -z "$DEST" ]; then
    if [ -w /Applications ]; then DEST=/Applications; else DEST="$HOME/Applications"; fi
  fi

  # 설치할 자리의 Osta 가 켜져 있으면 바꿀 수 없다. 다른 곳에 있는 Osta 는 상관없다.
  local pid
  for pid in $(pgrep -x Osta || true); do
    if [ "$(ps -o comm= -p "$pid" 2>/dev/null)" = "$DEST/Osta.app/Contents/MacOS/Osta" ]; then
      echo "Osta 가 켜져 있습니다. Osta 를 끄고(⌘Q) 이 명령을 다시 실행해 주세요." >&2
      exit 1
    fi
  done

  OSTA_TMP=$(mktemp -d /tmp/osta-install.XXXXXX)
  trap 'rm -rf "$OSTA_TMP"' EXIT
  local TMP="$OSTA_TMP"

  echo "▶ 내려받습니다…"
  curl -fL --progress-bar -o "$TMP/osta.zip" "$REPO/Osta-$VERSION-$ARCH-mac.zip"
  ditto -x -k "$TMP/osta.zip" "$TMP/x"
  local APP="$TMP/x/Osta.app"
  if [ ! -d "$APP" ]; then
    echo "받은 파일에 Osta.app 이 없습니다." >&2
    exit 1
  fi

  echo "▶ 서명을 확인합니다…"
  # Osta 서명 인증서(CN=Osta Code Signing, O=Lab-Dawn)로 서명한 앱만 받는다.
  local REQ='identifier "dev.labdawn.osta" and certificate root = H"790e7c27a2ea3220f742e1a4e1b63e70ad215c68"'
  if ! codesign --verify --deep --strict -R="$REQ" "$APP" 2>/dev/null; then
    echo "서명이 맞지 않아 설치를 멈춥니다." >&2
    exit 1
  fi

  mkdir -p "$DEST"
  echo "▶ $DEST 에 설치합니다…"
  rm -rf "$DEST/Osta.app"
  ditto "$APP" "$DEST/Osta.app"
  xattr -dr com.apple.quarantine "$DEST/Osta.app" 2>/dev/null || true

  echo "✓ 설치했습니다: $DEST/Osta.app"
  if [ -z "${OSTA_NO_OPEN:-}" ]; then
    open "$DEST/Osta.app"
    echo "  Osta 를 켰습니다. 다음부터는 Launchpad 나 Spotlight(⌘Space)에서 Osta 를 찾아 켜세요."
  fi
}

main "$@"
