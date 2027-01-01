#!/system/bin/sh
# Portable launcher & injector for PUBGM (VNG / GL / KR / TW / BGMI)
# Works from any directory (no dependency on /data/user/0/com.agy).

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

LOCAL_MODE=0
NO_BYPASS_MODE=0
LOGS_MODE=0
REQ_SERVER=""
for arg in "$@"; do
    case "${arg}" in
        --local) LOCAL_MODE=1 ;;
        --no-bypass) NO_BYPASS_MODE=1 ;;
        --logs) LOGS_MODE=1 ;;
        --pkg=*) REQ_SERVER="${arg#--pkg=}" ;;
        --server=*) REQ_SERVER="${arg#--server=}" ;;
    esac
done

# Supported PUBGM servers (package:label)
SUPPORTED_SERVERS="com.vng.pubgmobile:VNG
com.tencent.ig:GL
com.pubg.krmobile:KR
com.rekoo.pubgm:TW
com.pubg.imobile:BGMI"

echo "[*] Checking installed PUBGM servers..."
INSTALLED_LIST=$(pm list packages 2>/dev/null || true)

FOUND_SERVERS=""
FOUND_COUNT=0
FIRST_PKG=""
FIRST_LABEL=""

OLD_IFS="${IFS}"
IFS='
'
for entry in ${SUPPORTED_SERVERS}; do
    cand_pkg="${entry%%:*}"
    cand_label="${entry#*:}"
    is_installed=0
    if [ -n "${INSTALLED_LIST}" ]; then
        if printf '%s\n' "${INSTALLED_LIST}" | grep -qx "package:${cand_pkg}"; then
            is_installed=1
        fi
    else
        if pm path "${cand_pkg}" >/dev/null 2>&1; then
            is_installed=1
        fi
    fi

    if [ "${is_installed}" -eq 1 ]; then
        FOUND_COUNT=$((FOUND_COUNT + 1))
        if [ "${FOUND_COUNT}" -eq 1 ]; then
            FIRST_PKG="${cand_pkg}"
            FIRST_LABEL="${cand_label}"
            FOUND_SERVERS="${entry}"
        else
            FOUND_SERVERS="${FOUND_SERVERS}
${entry}"
        fi
    fi
done
IFS="${OLD_IFS}"

PKG=""
SERVER_LABEL=""

if [ "${FOUND_COUNT}" -eq 0 ]; then
    echo "[-] No supported PUBGM server found (VNG/GL/KR/TW/BGMI)."
    exit 1
elif [ "${FOUND_COUNT}" -eq 1 ]; then
    PKG="${FIRST_PKG}"
    SERVER_LABEL="${FIRST_LABEL}"
    echo "[*] Auto-selected server: ${SERVER_LABEL} (${PKG})"
else
    if [ -n "${REQ_SERVER}" ]; then
        req_upper=$(printf '%s' "${REQ_SERVER}" | tr '[:lower:]' '[:upper:]')
        OLD_IFS="${IFS}"
        IFS='
'
        for entry in ${FOUND_SERVERS}; do
            cand_pkg="${entry%%:*}"
            cand_label="${entry#*:}"
            if [ "${REQ_SERVER}" = "${cand_pkg}" ] || [ "${req_upper}" = "${cand_label}" ]; then
                PKG="${cand_pkg}"
                SERVER_LABEL="${cand_label}"
                break
            fi
        done
        IFS="${OLD_IFS}"
        if [ -n "${PKG}" ]; then
            echo "[*] Selected server from argument: ${SERVER_LABEL} (${PKG})"
        else
            echo "[!] Requested server '${REQ_SERVER}' is not installed."
        fi
    fi

    if [ -z "${PKG}" ]; then
        echo "[*] Detected ${FOUND_COUNT} PUBGM servers:"
        idx=1
        OLD_IFS="${IFS}"
        IFS='
'
        for entry in ${FOUND_SERVERS}; do
            cand_pkg="${entry%%:*}"
            cand_label="${entry#*:}"
            echo "    ${idx}) ${cand_label} (${cand_pkg})"
            idx=$((idx + 1))
        done
        IFS="${OLD_IFS}"

        while true; do
            printf "Select server [1-%d]: " "${FOUND_COUNT}"
            if ! read -r choice; then
                echo ""
                echo "[-] No selection made."
                exit 1
            fi
            case "${choice}" in
                ''|*[!0-9]*)
                    echo "[-] Invalid choice. Enter a number from 1 to ${FOUND_COUNT}."
                    continue
                    ;;
            esac
            if [ "${choice}" -lt 1 ] || [ "${choice}" -gt "${FOUND_COUNT}" ]; then
                echo "[-] Out of range. Enter a number from 1 to ${FOUND_COUNT}."
                continue
            fi

            idx=1
            OLD_IFS="${IFS}"
            IFS='
'
            for entry in ${FOUND_SERVERS}; do
                if [ "${idx}" -eq "${choice}" ]; then
                    PKG="${entry%%:*}"
                    SERVER_LABEL="${entry#*:}"
                    break
                fi
                idx=$((idx + 1))
            done
            IFS="${OLD_IFS}"
            break
        done
        echo "[*] Selected server: ${SERVER_LABEL} (${PKG})"
    fi
fi

PAKS_DIR="/storage/emulated/0/Android/data/${PKG}/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/puffer_temp"

GH_OWNER_REPO="Thaihadz18527/Injectluathaiha"
GH_BRANCH="main"
API_BASE="https://api.github.com/repos/${GH_OWNER_REPO}/contents"
RAW_BASE="https://raw.githubusercontent.com/${GH_OWNER_REPO}/${GH_BRANCH}"
API_RAW_URL="${API_BASE}/payload.pak?ref=${GH_BRANCH}"
RAW_URL="${RAW_BASE}/payload.pak"

APK_PATH=$(pm path "${PKG}" | head -n 1 | sed 's/^package://')
if [ -z "${APK_PATH}" ]; then
    echo "[-] Package ${PKG} not found"
    exit 1
fi
APP_DIR=$(dirname "${APK_PATH}")
LIB_DIR="${APP_DIR}/lib/arm64"
APP_UID=$(stat -c '%u' "/data/user/0/${PKG}" 2>/dev/null || echo 10466)
APP_FILES="/data/user/0/${PKG}/files"
CACHE_DIR="/data/user/0/${PKG}/cache"
BYPASS_SO="${CACHE_DIR}/libluapak_bypass.so"
PAYLOAD_CACHE="${APP_FILES}/luapak_payload.pak"
LEGACY_PLAIN_CACHE="${APP_FILES}/luapak_payload.lua"
WORK_TMP="/data/local/tmp/luapak_run"
INJECT_BIN="${WORK_TMP}/luapak_inject"

LOCAL_FLAG="${APP_FILES}/luapak_local_override"
NO_BYPASS_FLAG="${APP_FILES}/luapak_no_bypass"

# Locate curl across standard Android, Termux, and AGY environments
CURL_BIN=""
CURL_LD=""
for cand in "$(command -v curl 2>/dev/null)" \
            "/data/data/com.termux/files/usr/bin/curl" \
            "/data/user/0/com.agy/files/usr/bin/curl" \
            "/system/bin/curl"; do
    if [ -n "${cand}" ] && [ -x "${cand}" ]; then
        CURL_BIN="${cand}"
        case "${cand}" in
            /data/data/com.termux/*|/data/user/0/com.agy/*)
                cand_lib="$(dirname "$(dirname "${cand}")")/lib"
                if [ -d "${cand_lib}" ]; then
                    CURL_LD="${cand_lib}"
                fi
                ;;
        esac
        break
    fi
done

# Locate wget or busybox as fallback when curl is unavailable or fails
WGET_BIN=""
BUSYBOX_BIN=""
for cand in "$(command -v wget 2>/dev/null)" \
            "/data/data/com.termux/files/usr/bin/wget" \
            "/system/bin/wget"; do
    if [ -n "${cand}" ] && [ -x "${cand}" ]; then
        WGET_BIN="${cand}"
        break
    fi
done
if [ -z "${WGET_BIN}" ]; then
    for cand in "$(command -v busybox 2>/dev/null)" \
                "/data/adb/ksu/bin/busybox" \
                "/data/adb/magisk/busybox" \
                "/data/adb/ap/bin/busybox"; do
        if [ -n "${cand}" ] && [ -x "${cand}" ]; then
            BUSYBOX_BIN="${cand}"
            break
        fi
    done
fi

# Locate python3 (only needed for --local packing from payload.lua)
PYTHON_BIN=""
PYTHON_LD=""
for cand in "$(command -v python3 2>/dev/null)" \
            "/data/data/com.termux/files/usr/bin/python3" \
            "/data/user/0/com.agy/files/usr/bin/python3"; do
    if [ -n "${cand}" ] && [ -x "${cand}" ]; then
        PYTHON_BIN="${cand}"
        cand_lib="$(dirname "$(dirname "${cand}")")/lib"
        if [ -d "${cand_lib}" ]; then
            PYTHON_LD="${cand_lib}"
        fi
        break
    fi
done

fetch_url() {
    url="$1"
    out="$2"
    hdr="${3:-}"
    if [ -n "${CURL_BIN}" ]; then
        if [ -n "${hdr}" ]; then
            if [ -n "${CURL_LD}" ]; then
                LD_LIBRARY_PATH="${CURL_LD}" "${CURL_BIN}" -fsSL --connect-timeout 10 --max-time 25 \
                    -H "${hdr}" -H "User-Agent: LuaPak/2.0" "${url}" -o "${out}" && return 0
            else
                "${CURL_BIN}" -fsSL --connect-timeout 10 --max-time 25 \
                    -H "${hdr}" -H "User-Agent: LuaPak/2.0" "${url}" -o "${out}" && return 0
            fi
        else
            if [ -n "${CURL_LD}" ]; then
                LD_LIBRARY_PATH="${CURL_LD}" "${CURL_BIN}" -fsSL --connect-timeout 10 --max-time 25 \
                    -H "Cache-Control: no-cache" "${url}" -o "${out}" && return 0
            else
                "${CURL_BIN}" -fsSL --connect-timeout 10 --max-time 25 \
                    -H "Cache-Control: no-cache" "${url}" -o "${out}" && return 0
            fi
        fi
    fi
    if [ -n "${WGET_BIN}" ]; then
        "${WGET_BIN}" -q -O "${out}" --no-check-certificate "${url}" && return 0
    fi
    if [ -n "${BUSYBOX_BIN}" ]; then
        "${BUSYBOX_BIN}" wget -q -O "${out}" --no-check-certificate "${url}" && return 0
    fi
    return 1
}

find_local_asset() {
    name="$1"
    for p in "${SCRIPT_DIR}/${name}" "${SCRIPT_DIR}/output/${name}"; do
        if [ -s "${p}" ]; then
            echo "${p}"
            return 0
        fi
    done
    return 1
}

if [ "${LOGS_MODE}" -eq 1 ]; then
    BAN_TRACE="/storage/emulated/0/Android/data/${PKG}/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/luapak_ban_trace.log"
    for lf in "${APP_FILES}/luapak_anogs.log" "${APP_FILES}/luapak_anogs.prev.log" "${BAN_TRACE}"; do
        echo "=== ${lf} ==="
        if [ -f "${lf}" ]; then
            tail -n 120 "${lf}"
        else
            echo "(not found)"
        fi
    done
    exit 0
fi

echo "[*] Stopping ${PKG}..."
am force-stop "${PKG}"
rm -f "${PAKS_DIR}/game_patch_4.7.0.21832.pak"
if [ -f "${APP_FILES}/luapak_anogs.log" ]; then
    mv -f "${APP_FILES}/luapak_anogs.log" "${APP_FILES}/luapak_anogs.prev.log"
fi
rm -f "${APP_FILES}"/luapak_probe*
rm -f "${CACHE_DIR}"/libprobe*.so
rm -f "${LIB_DIR}/libluapak_bypass.so"
rm -f "${LOCAL_FLAG}" "${NO_BYPASS_FLAG}" "${LEGACY_PLAIN_CACHE}"

mkdir -p "${APP_FILES}" "${CACHE_DIR}" "${WORK_TMP}"

if [ "${NO_BYPASS_MODE}" -eq 1 ]; then
    touch "${NO_BYPASS_FLAG}"
    chmod 644 "${NO_BYPASS_FLAG}"
    chown "${APP_UID}:${APP_UID}" "${NO_BYPASS_FLAG}" 2>/dev/null || true
    chcon u:object_r:app_data_file:s0 "${NO_BYPASS_FLAG}" 2>/dev/null || true
    echo "[*] No-bypass mode enabled (LuaPak inject only, anogs untouched)"
fi

if [ "${LOCAL_MODE}" -eq 1 ]; then
    LOCAL_LUA=$(find_local_asset "payload.lua" || true)
    LOCAL_PAK=$(find_local_asset "payload.pak" || true)
    if [ -n "${LOCAL_LUA}" ] && [ -n "${PYTHON_BIN}" ] && [ -s "${SCRIPT_DIR}/pack_payload.py" ]; then
        echo "[*] Packing local payload.lua -> output/payload.pak..."
        LD_LIBRARY_PATH="${PYTHON_LD}" "${PYTHON_BIN}" "${SCRIPT_DIR}/pack_payload.py" "${LOCAL_LUA}" "${SCRIPT_DIR}/output/payload.pak"
        LOCAL_PAK="${SCRIPT_DIR}/output/payload.pak"
    fi
    if [ -n "${LOCAL_PAK}" ] && [ -s "${LOCAL_PAK}" ]; then
        cp "${LOCAL_PAK}" "${PAYLOAD_CACHE}"
        touch "${LOCAL_FLAG}"
        chmod 644 "${PAYLOAD_CACHE}" "${LOCAL_FLAG}"
        chown "${APP_UID}:${APP_UID}" "${PAYLOAD_CACHE}" "${LOCAL_FLAG}" 2>/dev/null || true
        chcon u:object_r:app_data_file:s0 "${PAYLOAD_CACHE}" "${LOCAL_FLAG}" 2>/dev/null || true
        echo "[+] Copied local encrypted pak: $(wc -c < "${PAYLOAD_CACHE}") bytes"
    else
        echo "[-] --local requested but no local payload.pak or packable payload.lua found"
        exit 1
    fi
else
    echo "[*] Checking latest version on GitHub (${GH_OWNER_REPO}@${GH_BRANCH})..."
    GH_VER=""
    GH_UPDATED=""
    GH_COMMIT=""
    if fetch_url "${API_BASE}/version.txt?ref=${GH_BRANCH}" "${WORK_TMP}/version.txt" "Accept: application/vnd.github.raw+json" && [ -s "${WORK_TMP}/version.txt" ]; then
        GH_VER=$(sed -n 's/^version=//p' "${WORK_TMP}/version.txt" | head -n 1 | tr -d '\r')
    elif fetch_url "${RAW_BASE}/version.txt" "${WORK_TMP}/version.txt" "" && [ -s "${WORK_TMP}/version.txt" ]; then
        GH_VER=$(sed -n 's/^version=//p' "${WORK_TMP}/version.txt" | head -n 1 | tr -d '\r')
    fi
    if fetch_url "https://api.github.com/repos/${GH_OWNER_REPO}/commits?path=payload.pak&sha=${GH_BRANCH}&per_page=1" "${WORK_TMP}/commit.json" "" && [ -s "${WORK_TMP}/commit.json" ]; then
        GH_COMMIT=$(sed -n 's/.*"sha":[[:space:]]*"\([0-9a-f]\{7\}\).*/\1/p' "${WORK_TMP}/commit.json" | head -n 1)
        GH_UPDATED=$(sed -n 's/.*"date":[[:space:]]*"\([0-9T:\-]*Z\)".*/\1/p' "${WORK_TMP}/commit.json" | head -n 1 | sed 's/T/ /; s/Z/ UTC/')
    fi
    if [ -n "${GH_VER}" ] || [ -n "${GH_UPDATED}" ]; then
        echo "[+] GitHub version: v${GH_VER:-unknown} | Updated: ${GH_UPDATED:-unknown}${GH_COMMIT:+ (commit ${GH_COMMIT})}"
    fi
    echo "[*] Syncing latest payload.pak from GitHub..."
    if fetch_url "${API_RAW_URL}" "${PAYLOAD_CACHE}.tmp" "Accept: application/vnd.github.raw+json" && [ -s "${PAYLOAD_CACHE}.tmp" ]; then
        mv "${PAYLOAD_CACHE}.tmp" "${PAYLOAD_CACHE}"
        chmod 644 "${PAYLOAD_CACHE}"
        chown "${APP_UID}:${APP_UID}" "${PAYLOAD_CACHE}" 2>/dev/null || true
        chcon u:object_r:app_data_file:s0 "${PAYLOAD_CACHE}" 2>/dev/null || true
        echo "[+] Updated local pak cache: $(wc -c < "${PAYLOAD_CACHE}") bytes"
    elif fetch_url "${RAW_URL}" "${PAYLOAD_CACHE}.tmp" "" && [ -s "${PAYLOAD_CACHE}.tmp" ]; then
        mv "${PAYLOAD_CACHE}.tmp" "${PAYLOAD_CACHE}"
        chmod 644 "${PAYLOAD_CACHE}"
        chown "${APP_UID}:${APP_UID}" "${PAYLOAD_CACHE}" 2>/dev/null || true
        chcon u:object_r:app_data_file:s0 "${PAYLOAD_CACHE}" 2>/dev/null || true
        echo "[+] Updated local pak cache: $(wc -c < "${PAYLOAD_CACHE}") bytes"
    else
        rm -f "${PAYLOAD_CACHE}.tmp"
        echo "[!] Pre-fetch skipped/failed (libluapak_bypass.so will fetch online via JNI)"
    fi
fi

# Resolve libluapak_bypass.so (local first, else download from GitHub)
SRC_SO=$(find_local_asset "libluapak_bypass.so" || true)
if [ -z "${SRC_SO}" ]; then
    echo "[*] Fetching libluapak_bypass.so from GitHub..."
    if fetch_url "${RAW_BASE}/libluapak_bypass.so" "${WORK_TMP}/libluapak_bypass.so" ""; then
        SRC_SO="${WORK_TMP}/libluapak_bypass.so"
    else
        echo "[-] Missing libluapak_bypass.so and download failed"
        exit 1
    fi
fi
cp "${SRC_SO}" "${BYPASS_SO}"
chmod 755 "${BYPASS_SO}"
chown "${APP_UID}:${APP_UID}" "${BYPASS_SO}" 2>/dev/null || true
chcon u:object_r:app_data_file:s0 "${BYPASS_SO}" 2>/dev/null || true

# Resolve luapak_inject (copy to /data/local/tmp so it works even if script is on noexec /sdcard)
SRC_INJ=$(find_local_asset "luapak_inject" || true)
if [ -z "${SRC_INJ}" ]; then
    echo "[*] Fetching luapak_inject from GitHub..."
    if fetch_url "${RAW_BASE}/luapak_inject" "${INJECT_BIN}" ""; then
        SRC_INJ="${INJECT_BIN}"
    else
        echo "[-] Missing luapak_inject and download failed"
        exit 1
    fi
fi
if [ "${SRC_INJ}" != "${INJECT_BIN}" ]; then
    cp "${SRC_INJ}" "${INJECT_BIN}"
fi
chmod 755 "${INJECT_BIN}"

echo "[*] Launching ${PKG}..."
am start -n "${PKG}/com.epicgames.ue4.SplashActivity" >/dev/null 2>&1

echo "[*] Waiting for libanogs.so..."
i=0
while [ $i -lt 100 ]; do
    for PID in $(pidof "${PKG}"); do
        if [ -n "${PID}" ] && grep -q "libanogs.so" "/proc/${PID}/maps" 2>/dev/null; then
            echo "[*] Found PID=${PID}, injecting..."
            "${INJECT_BIN}" "${PID}" "${BYPASS_SO}"
            sleep 2
            if [ -f "${APP_FILES}/luapak_anogs.log" ]; then
                echo "[+] Bypass + LuaInject log:"
                cat "${APP_FILES}/luapak_anogs.log"
            fi
            exit 0
        fi
    done
    usleep 150000 2>/dev/null || sleep 1
    i=$((i + 1))
done

echo "[-] Timed out waiting for libanogs.so"
exit 1