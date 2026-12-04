#!/usr/bin/env bash
# Stub-based test of run.sh's data-disk format guard and image pull fallback.
# Runs without root: the two sections are cut from the template and executed
# against a file-backed "disk" with stub blkid/mkfs.ext4/head/docker/sleep/timeout.
# Stub bodies are single-quoted on purpose: they expand when the stub runs.
# shellcheck disable=SC2016
set -euo pipefail

TEMPLATE="$(cd "$(dirname "$0")/.." && pwd)/modules/tkt-vm/templates/run.sh.tftpl"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
STUBS=$WORK/stubs
LOG=$WORK/calls.log
REAL_HEAD=$(command -v head)
REAL_SLEEP=$(command -v sleep)
REAL_TIMEOUT=$(command -v timeout)
mkdir -p "$STUBS"

# Sections between fixed markers (start inclusive, end exclusive). Each marker
# must match exactly one line, start before end, so a renamed or duplicated
# marker fails instead of silently running to EOF. Sections must not contain
# template syntax, so the template text is exactly what renders into run.sh.
section() {
  local s e
  s=$(grep -n -- "$1" "$TEMPLATE" | cut -d: -f1 || true)
  e=$(grep -n -- "$2" "$TEMPLATE" | cut -d: -f1 || true)
  if ! [[ $s =~ ^[0-9]+$ && $e =~ ^[0-9]+$ ]] || [ "$s" -ge "$e" ]; then
    echo "FAIL: markers '$1'/'$2' not found exactly once, in order, in $TEMPLATE" >&2; exit 1
  fi
  sed -n "${s},$((e - 1))p" "$TEMPLATE"
}
for bad in "^# no such marker|^# COS keeps" "^# Format ONLY|^# no such marker" \
  "^# Format ONLY|^docker rm -f" "^# COS keeps|^# Format ONLY"; do
  if (section "${bad%|*}" "${bad#*|}") > /dev/null 2>&1; then
    echo "FAIL: section accepted bad markers '$bad'"; exit 1
  fi
done
DISK_SECTION=$(section '^# Format ONLY a disk proven blank' '^# COS keeps')
PULL_SECTION=$(section '^# Pull both images' '^# --- end of bootstrap')
for s in "$DISK_SECTION" "$PULL_SECTION"; do
  [ -n "$s" ] || { echo "FAIL: section markers not found in $TEMPLATE"; exit 1; }
  if grep -qE '[$%]\{' <<< "$s"; then
    echo "FAIL: extracted section contains template syntax"; exit 1
  fi
done

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$STUBS/$1"; chmod +x "$STUBS/$1"; }
stub blkid 'echo "blkid $*" >> "$LOG"; exit "${STUB_BLKID_RC:-2}"'
stub mkfs.ext4 'echo "mkfs.ext4 $*" >> "$LOG"'
stub head "[ \"\${STUB_HEAD_FAIL:-0}\" = 1 ] && exit 1; exec $REAL_HEAD \"\$@\""
stub sleep 'echo "sleep $*" >> "$LOG"'
# timeout: logs the production call, then enforces a 0.2 s limit instead.
stub timeout "echo \"timeout \$*\" >> \"\$LOG\"
while [[ \$1 == -* ]]; do shift; done
shift; exec $REAL_TIMEOUT 0.2 \"\$@\""
# STUB_CACHED: space-separated images that 'docker image inspect' finds.
stub docker 'echo "docker $*" >> "$LOG"
case "$1 $2" in
  "pull "*) [ "${STUB_PULL_HANG:-0}" = 1 ] && exec '"$REAL_SLEEP"' 30; exit "${STUB_PULL_RC:-0}" ;;
  "image inspect") case " ${STUB_CACHED:-} " in *" $3 "*) exit 0 ;; esac; exit 1 ;;
esac'

FAILURES=0
# run_case <name> <expected exit code|nonzero> <section> [VAR=value...]
run_case() {
  local name=$1 want=$2 body=$3 rc=0
  shift 3
  : > "$LOG"
  "$REAL_TIMEOUT" 20 env "$@" LOG="$LOG" PATH="$STUBS:$PATH" DATA_DISK="$WORK/disk.img" \
    TKT_IMAGE=tkt:test CADDY_IMAGE=caddy:test TKT_DATA_DIR=/t CADDY_DATA_DIR=/c CADDY_CONFIG_FILE=/f \
    bash -c "set -euo pipefail; $body" > /dev/null 2>&1 || rc=$?
  if { [ "$want" = nonzero ] && [ "$rc" -eq 0 ]; } || { [ "$want" != nonzero ] && [ "$rc" -ne "$want" ]; }; then
    echo "FAIL: $name (exit $rc, want $want)"; FAILURES=$((FAILURES + 1))
  fi
}
expect_log() { grep -qE "$2" "$LOG" || { echo "FAIL: $1: no call matching '$2'"; FAILURES=$((FAILURES + 1)); }; }
reject_log() { ! grep -qE "$2" "$LOG" || { echo "FAIL: $1: unexpected call matching '$2'"; FAILURES=$((FAILURES + 1)); }; }

blank_disk() { truncate -s 0 "$WORK/disk.img"; truncate -s 4M "$WORK/disk.img"; }

# --- format guard ------------------------------------------------------------
blank_disk
run_case blank_formats 0 "$DISK_SECTION" && expect_log blank_formats '^mkfs\.ext4 -q .*disk\.img$'

blank_disk
if command -v mkfs.ext4 > /dev/null; then
  mkfs.ext4 -q -F "$WORK/disk.img" > /dev/null
else
  printf '\123\357' | dd of="$WORK/disk.img" bs=1 seek=1080 conv=notrunc status=none
fi
run_case ext4_blkid2_refuses 1 "$DISK_SECTION" STUB_BLKID_RC=2
reject_log ext4_blkid2_refuses '^mkfs'

blank_disk
printf 'x' | dd of="$WORK/disk.img" bs=1 seek=1048575 conv=notrunc status=none
run_case nonzero_mib_refuses 1 "$DISK_SECTION" STUB_BLKID_RC=2
reject_log nonzero_mib_refuses '^mkfs'

blank_disk
run_case blkid8_refuses 1 "$DISK_SECTION" STUB_BLKID_RC=8
reject_log blkid8_refuses '^mkfs'

run_case head_failure_refuses 1 "$DISK_SECTION" STUB_HEAD_FAIL=1
reject_log head_failure_refuses '^mkfs'

run_case existing_fs_keeps 0 "$DISK_SECTION" STUB_BLKID_RC=0
reject_log existing_fs_keeps '^mkfs'

# --- pull fallback -------------------------------------------------------------
run_case cached_image_continues 0 "$PULL_SECTION" STUB_PULL_RC=1 STUB_CACHED="tkt:test caddy:test"
expect_log cached_image_continues '^docker rm -f tkt'
expect_log cached_image_continues '^timeout .* docker pull caddy:test$'
[ "$(grep -c '^sleep' "$LOG")" -eq "$(($(grep -c '^docker pull caddy' "$LOG") * 2 - 2))" ] ||
  { echo "FAIL: cached_image_continues: sleep after the last pull attempt"; FAILURES=$((FAILURES + 1)); }

run_case uncached_image_aborts nonzero "$PULL_SECTION" STUB_PULL_RC=1
reject_log uncached_image_aborts '^docker (rm|run|network)'

run_case caddy_uncached_aborts nonzero "$PULL_SECTION" STUB_PULL_RC=1 STUB_CACHED=tkt:test
expect_log caddy_uncached_aborts '^docker image inspect caddy:test'
reject_log caddy_uncached_aborts '^docker (rm|run|network)'

run_case hanging_pull_uses_cache 0 "$PULL_SECTION" STUB_PULL_HANG=1 STUB_CACHED="tkt:test caddy:test"
expect_log hanging_pull_uses_cache '^docker image inspect caddy:test'
expect_log hanging_pull_uses_cache '^docker run .*--name caddy'

run_case pull_ok_recreates 0 "$PULL_SECTION"
reject_log pull_ok_recreates '^(sleep|docker image inspect)'
for c in 'rm -f tkt' 'rm -f caddy' 'run .*--name tkt' 'run .*--name caddy'; do
  expect_log pull_ok_recreates "^docker $c"
done

if [ "$FAILURES" -ne 0 ]; then
  echo "bootstrap_guard: $FAILURES failure(s)"; exit 1
fi
echo "bootstrap_guard: all cases passed"
