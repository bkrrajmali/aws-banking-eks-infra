#!/usr/bin/env bash
# Shared helpers. Source from other scripts: . "$(dirname "$0")/lib.sh"
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Git Bash / MSYS2 on Windows: terraform.exe and kubectl don't understand /c/... paths
# inside options like -chdir=, so use the C:/... form.
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*)
    if command -v cygpath >/dev/null 2>&1; then
      ROOT="$(cygpath -m "$ROOT")"
    else
      ROOT="$(printf '%s' "$ROOT" | sed -E 's#^/([a-zA-Z])/#\U\1:/#')"   # /j/dir -> J:/dir
    fi
    ;;
esac
TF_DIR="$ROOT/terraform"

c_red=$'\e[31m'; c_grn=$'\e[32m'; c_ylw=$'\e[33m'; c_blu=$'\e[36m'; c_off=$'\e[0m'
info() { printf '%s==>%s %s\n' "$c_blu" "$c_off" "$*"; }
warn() { printf '%sWARN%s %s\n' "$c_ylw" "$c_off" "$*" >&2; }
die()  { printf '%sERROR%s %s\n' "$c_red" "$c_off" "$*" >&2; exit 1; }

PASS=0; FAIL=0
pass() { PASS=$((PASS+1)); printf '  %sPASS%s %s\n' "$c_grn" "$c_off" "$*"; }
fail() { FAIL=$((FAIL+1)); printf '  %sFAIL%s %s\n' "$c_red" "$c_off" "$*"; }
summary() { echo; info "Summary: $PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]; }

need() { for t in "$@"; do command -v "$t" >/dev/null 2>&1 || die "missing tool: $t"; done; }

tf_out() { terraform -chdir="$TF_DIR" output -raw "$1"; }

load_env() {
  AWS_REGION="$(tf_out region)" || die "no Terraform outputs yet: run scripts/01-deploy.sh first"
  export AWS_REGION AWS_DEFAULT_REGION="$AWS_REGION"
  CLUSTER="$(tf_out cluster_name)"
  export CLUSTER
}
