#!/usr/bin/env bash
set -euo pipefail

# Remote Deploy API helper for phatphap (and compatible sites on the deploy server).
# Reads API_DEPLOY_URL and DEPLOY_API_TOKEN from environment variables (e.g. Antigravity Network Secrets).
# NEVER prints or logs DEPLOY_API_TOKEN.

ACTION="stream"
SITE_ID="${DEPLOY_SITE_ID:-phatphap}"
BASE_URL="${API_DEPLOY_URL:-}"

usage() {
  cat <<'EOF'
Usage: deploy_api.sh [OPTIONS]

Options:
  -d, --deploy, --stream   Run deploy stream (default)
  -s, --status             Check site & server status
      --site=<id>          Target site_id (default: phatphap)
      --url=<url>          Override API_DEPLOY_URL
  -h, --help               Show this help

Environment variables:
  API_DEPLOY_URL           Deploy API base URL (e.g. https://qts-home.duckdns.org/dpl/)
  DEPLOY_API_TOKEN         Bearer token (from Network Secrets; never printed)
  DEPLOY_SITE_ID           Optional default site_id (defaults to phatphap)
EOF
}

for arg in "$@"; do
  case "$arg" in
    -s|--status)
      ACTION="status"
      ;;
    -d|--deploy|--stream)
      ACTION="stream"
      ;;
    --site=*)
      SITE_ID="${arg#--site=}"
      ;;
    --url=*)
      BASE_URL="${arg#--url=}"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${BASE_URL}" ]]; then
  echo "ERROR: API_DEPLOY_URL is not set." >&2
  exit 1
fi

if [[ -z "${DEPLOY_API_TOKEN:-}" ]]; then
  echo "ERROR: DEPLOY_API_TOKEN is not set." >&2
  exit 1
fi

ENDPOINT="${BASE_URL%/}/deploy_action.php?action=${ACTION}&site_id=${SITE_ID}"

if [[ "${ACTION}" == "status" ]]; then
  TMP_BODY=$(mktemp)
  trap 'rm -f "${TMP_BODY}"' EXIT
  HTTP_CODE=$(curl -sS -o "${TMP_BODY}" -w "%{http_code}" \
    -H "Authorization: Bearer ${DEPLOY_API_TOKEN}" \
    "${ENDPOINT}")
  cat "${TMP_BODY}"
  echo
  if [[ "${HTTP_CODE}" -ge 400 ]]; then
    echo "ERROR: Deploy status API returned HTTP ${HTTP_CODE}" >&2
    exit 1
  fi
  exit 0
fi

# Stream mode: call once, print progress lines cleanly and verify final done event
TMP_HDR=$(mktemp)
TMP_BODY=$(mktemp)
trap 'rm -f "${TMP_HDR}" "${TMP_BODY}"' EXIT

curl -sS -N -D "${TMP_HDR}" \
  -H "Authorization: Bearer ${DEPLOY_API_TOKEN}" \
  "${ENDPOINT}" | tee "${TMP_BODY}"

HTTP_STATUS=$(awk 'NR==1{print $2}' "${TMP_HDR}" | tr -d '\r')
if [[ -n "${HTTP_STATUS}" && "${HTTP_STATUS}" -ge 400 ]]; then
  echo "ERROR: Deploy API returned HTTP ${HTTP_STATUS}" >&2
  exit 1
fi

if grep -q '"type":"done"' "${TMP_BODY}"; then
  if grep -q '"type":"done","success":true' "${TMP_BODY}"; then
    exit 0
  else
    echo "ERROR: Remote deploy reported failure." >&2
    exit 1
  fi
fi

exit 0
