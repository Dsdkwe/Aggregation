#!/system/bin/sh
# Read-only Android device fact collector for Operit / local shell / Termux.
# POSIX sh compatible (works with Android toybox sh, no bash arrays).
# Usage:
#   sh android_device_probe.sh [--probe-root] [--out /path/report.json]
# Notes:
# - By default NEVER invokes `su`, so KSU will not pop up unexpectedly.
# - Pass --probe-root only when you explicitly want to trigger the KernelSU prompt.
# - Distinguishes Android Bionic native shell from Operit Ubuntu PRoot (glibc).

PROBE_ROOT=0
OUT_FILE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --probe-root) PROBE_ROOT=1; shift ;;
        --out) OUT_FILE="$2"; shift 2 ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

json_escape() {
    printf '%s' "$1" | tr '\\' '/' | sed 's/"/\\"/g'
}

prop() {
    if command -v getprop >/dev/null 2>&1; then
        getprop "$1" 2>/dev/null
    fi
}

HAS_ANDROID_SH=0
if [ -x /system/bin/sh ] && [ -e /system/lib64/libc.so ]; then
    HAS_ANDROID_SH=1
fi

UNAME_O=$(uname -o 2>/dev/null || uname -s 2>/dev/null)
case "$UNAME_O" in
    *Android*) EXEC_ENV="ANDROID_NATIVE" ;;
    *) EXEC_ENV="LINUX_USERLAND_CHECK_MOUNTS" ;;
esac

SDK=$(prop ro.build.version.sdk)
REL=$(prop ro.build.version.release)
MODEL=$(prop ro.product.model)
DEVICE=$(prop ro.product.device)
ABI=$(prop ro.product.cpu.abi)
SOC=$(prop ro.soc.model)
ROM=$(prop ro.build.version.oplusrom)
if [ -z "$ROM" ]; then ROM=$(prop ro.vivo.os.version); fi
if [ -z "$ROM" ]; then ROM=$(prop ro.build.version.magic); fi

PAGE_SIZE=$(getconf PAGE_SIZE 2>/dev/null || getconf PAGESIZE 2>/dev/null || echo unknown)
MEM_TOTAL=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
MEM_AVAIL=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
SELINUX=$(getenforce 2>/dev/null || echo unknown)

ROOT_OK="false"
ROOT_UID=""
if [ "$PROBE_ROOT" -eq 1 ] && command -v su >/dev/null 2>&1; then
    ID_OUT=$(su -c id 2>/dev/null || true)
    case "$ID_OUT" in
        *uid=0*) ROOT_OK="true"; ROOT_UID="$ID_OUT" ;;
    esac
fi

if [ -n "$OUT_FILE" ]; then
    mkdir -p "$(dirname "$OUT_FILE")" 2>/dev/null
fi
TMP_OUT="${OUT_FILE:-/tmp/android_device_probe_$$.json}.tmp.$$"
cat > "$TMP_OUT" <<EOF
{
  "schemaVersion": 1,
  "executionEnvironment": "$EXEC_ENV",
  "androidShellMounted": $([ "$HAS_ANDROID_SH" -eq 1 ] && echo true || echo false),
  "unameMachine": "$(json_escape "$(uname -m 2>/dev/null)")",
  "unameOs": "$(json_escape "$UNAME_O")",
  "androidSdk": "$(json_escape "$SDK")",
  "androidRelease": "$(json_escape "$REL")",
  "model": "$(json_escape "$MODEL")",
  "device": "$(json_escape "$DEVICE")",
  "cpuAbi": "$(json_escape "$ABI")",
  "socModel": "$(json_escape "$SOC")",
  "customRomVersion": "$(json_escape "$ROM")",
  "pageSizeBytes": "$(json_escape "$PAGE_SIZE")",
  "memTotalKb": "$(json_escape "$MEM_TOTAL")",
  "memAvailableKb": "$(json_escape "$MEM_AVAIL")",
  "selinux": "$(json_escape "$SELINUX")",
  "rootProbeRequested": $([ "$PROBE_ROOT" -eq 1 ] && echo true || echo false),
  "rootAvailable": $ROOT_OK
}
EOF

if [ -n "$OUT_FILE" ]; then
    mkdir -p "$(dirname "$OUT_FILE")" 2>/dev/null
    mv "$TMP_OUT" "$OUT_FILE"
    echo "WROTE $OUT_FILE"
else
    cat "$TMP_OUT"
    rm -f "$TMP_OUT"
fi
