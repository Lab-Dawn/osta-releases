#!/bin/sh
# Osta macOS 원클릭 설치 스크립트 (Gatekeeper quarantine 경고 없이 설치 · 이후 앱 내 자동 업데이트 지원)
#
# 사용법:
#   curl -fsSL https://raw.githubusercontent.com/Lab-Dawn/osta-releases/main/install.sh | sh
#
# 선택 환경 변수:
#   OSTA_VERSION=0.1.356      특정 버전 지정 (기본값: 최신 릴리즈)
#   OSTA_INSTALL_DIR=<경로>    설치 폴더 지정 (기본값: /Applications, 쓰기 불가 시 ~/Applications)
#   OSTA_NO_LAUNCH=1          설치 후 자동 실행 건너뛰기
set -eu

REPO="${OSTA_RELEASE_REPO:-Lab-Dawn/osta-releases}"
BASE_URL="${OSTA_DOWNLOAD_BASE:-https://github.com/${REPO}/releases/latest/download}"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "이 스크립트는 macOS 전용입니다." >&2
  exit 1
fi

# Apple Silicon 맥에서 Rosetta 2 터미널로 실행했더라도 네이티브 arm64 판을 받는다.
RAW_ARCH="$(uname -m)"
if [ "$RAW_ARCH" = "x86_64" ] && [ "$(sysctl -in sysctl.proc_translated 2>/dev/null || echo 0)" = "1" ]; then
  ARCH="arm64"
elif [ "$RAW_ARCH" = "arm64" ]; then
  ARCH="arm64"
else
  ARCH="x64"
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/osta-install.XXXXXX")"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

if [ -n "${OSTA_VERSION:-}" ]; then
  VER="${OSTA_VERSION#v}"
  ZIP_NAME="Osta-${VER}-${ARCH}-mac.zip"
  ZIP_URL="https://github.com/${REPO}/releases/download/v${VER}/${ZIP_NAME}"
else
  YML_FILE="${TMP_DIR}/latest-mac.yml"
  echo "Osta 최신 버전을 확인하는 중... (${ARCH})"
  curl -fsSL "${BASE_URL}/latest-mac.yml" -o "$YML_FILE"
  VER="$(awk -F': *' '/^version:/ { gsub(/["'\''\r]/, "", $2); print $2; exit }' "$YML_FILE")"
  ZIP_NAME="$(awk -v arch="-${ARCH}-mac.zip" '
    /url:/ {
      sub(/^.*url:[[:space:]]*/, "");
      gsub(/["'\''\r]/, "");
      if (index($0, arch) > 0) { print $0; exit }
    }
  ' "$YML_FILE")"
  if [ -z "$ZIP_NAME" ] && [ -n "$VER" ]; then
    ZIP_NAME="Osta-${VER}-${ARCH}-mac.zip"
  fi
  if [ -z "$ZIP_NAME" ]; then
    echo "최신 macOS 설치 파일 정보를 찾지 못했습니다." >&2
    exit 1
  fi
  ZIP_URL="${BASE_URL}/${ZIP_NAME}"
fi

ZIP_PATH="${TMP_DIR}/${ZIP_NAME}"
echo "다운로드 중: ${ZIP_NAME}"
curl -fL --progress-bar "$ZIP_URL" -o "$ZIP_PATH"

STAGE_DIR="${TMP_DIR}/extract"
mkdir -p "$STAGE_DIR"
echo "압축 해제 중..."
# ditto 를 써야 macOS 심볼릭 링크와 중첩 프레임워크 코드 서명이 손상되지 않아 자동 업데이트가 정상 동작한다.
ditto -x -k "$ZIP_PATH" "$STAGE_DIR"

APP_SRC="${STAGE_DIR}/Osta.app"
if [ ! -d "$APP_SRC" ]; then
  echo "압축 파일에서 Osta.app 을 찾지 못했습니다." >&2
  exit 1
fi

# 혹시 모를 확장 속성(quarantine 등)을 방어적으로 제거한다.
xattr -cr "$APP_SRC" 2>/dev/null || true

# 자동 업데이트(Squirrel.Mac)용 Osta 서명 무결성 검증
if ! codesign --verify --deep --strict "$APP_SRC" 2>/dev/null; then
  echo "경고: 앱 서명 검증에 실패했습니다. 네트워크 상태를 확인 후 다시 시도해 주세요." >&2
  exit 1
fi

# 설치 경로 결정 (/Applications 우선, 쓰기 권한이 없으면 ~/Applications)
if [ -n "${OSTA_INSTALL_DIR:-}" ]; then
  INSTALL_DIR="$OSTA_INSTALL_DIR"
  mkdir -p "$INSTALL_DIR"
elif [ -w "/Applications" ]; then
  INSTALL_DIR="/Applications"
else
  INSTALL_DIR="${HOME}/Applications"
  mkdir -p "$INSTALL_DIR"
fi

DEST="${INSTALL_DIR}/Osta.app"

# 기본 설치(/Applications) 교체 시 실행 중인 Osta 가 있으면 안전 종료
if [ -z "${OSTA_INSTALL_DIR:-}" ] && pgrep -x "Osta" >/dev/null 2>&1; then
  echo "실행 중인 Osta 를 종료하는 중..."
  osascript -e 'tell application "Osta" to quit' >/dev/null 2>&1 || true
  i=0
  while [ "$i" -lt 15 ] && pgrep -x "Osta" >/dev/null 2>&1; do
    sleep 0.3
    i=$((i + 1))
  done
  if pgrep -x "Osta" >/dev/null 2>&1; then
    pkill -x "Osta" >/dev/null 2>&1 || true
    sleep 0.5
  fi
fi

rm -rf "$DEST"
mv "$APP_SRC" "$DEST"
xattr -cr "$DEST" 2>/dev/null || true

echo ""
echo "✓ Osta ${VER:+v${VER} }설치 완료: ${DEST}"
echo "  이후 새 버전 업데이트는 Osta 앱 안에서 자동으로 진행됩니다."

if [ "${OSTA_NO_LAUNCH:-0}" != "1" ]; then
  open -a "$DEST"
fi
