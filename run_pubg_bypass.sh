#!/system/bin/sh
# Auto-fetch latest Lua from GitHub, launch PUBGM VNG (com.vng.pubgmobile), and inject libluapak_bypass.so
PKG="com.vng.pubgmobile"
PROJECT_DIR="/data/user/0/com.agy/files/Project/LuaPak"
PAKS_DIR="/storage/emulated/0/Android/data/${PKG}/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/puffer_temp"
API_RAW_URL="https://api.github.com/repos/Thaihadz18527/Injectluathaiha/contents/payload.pak?ref=main"
RAW_URL="https://raw.githubusercontent.com/Thaihadz18527/Injectluathaiha/main/payload.pak"

APK_PATH=$(pm path "${PKG}" | head -n 1 | sed 's/^package://')
APP_DIR=$(dirname "${APK_PATH}")
LIB_DIR="${APP_DIR}/lib/arm64"
APP_UID=$(stat -c '%u' "/data/user/0/${PKG}" 2>/dev/null || echo 10466)
APP_FILES="/data/user/0/${PKG}/files"
CACHE_DIR="/data/user/0/${PKG}/cache"
BYPASS_SO="${CACHE_DIR}/libluapak_bypass.so"
PAYLOAD_CACHE="${APP_FILES}/luapak_payload.pak"
LEGACY_PLAIN_CACHE="${APP_FILES}/luapak_payload.lua"

LOCAL_MODE=0
if [ "${1:-}" = "--local" ]; then
    LOCAL_MODE=1
fi
LOCAL_FLAG="${APP_FILES}/luapak_local_override"

echo "[*] Stopping ${PKG}..."
am force-stop "${PKG}"
rm -f "${PAKS_DIR}/game_patch_4.7.0.21832.pak"
rm -f "${APP_FILES}/luapak_anogs.log" "${APP_FILES}"/luapak_probe*
rm -f "${CACHE_DIR}"/libprobe*.so
rm -f "${LIB_DIR}/libluapak_bypass.so"
rm -f "${LOCAL_FLAG}" "${LEGACY_PLAIN_CACHE}"

mkdir -p "${APP_FILES}"
if [ "${LOCAL_MODE}" -eq 1 ] && [ -s "${PROJECT_DIR}/payload.lua" ]; then
    echo "[*] Packing local payload.lua -> output/payload.pak..."
    PYTHON_BIN="/data/user/0/com.agy/files/usr/bin/python3"
    if [ ! -x "${PYTHON_BIN}" ]; then PYTHON_BIN="python3"; fi
    LD_LIBRARY_PATH="/data/user/0/com.agy/files/usr/lib" "${PYTHON_BIN}" "${PROJECT_DIR}/pack_payload.py" "${PROJECT_DIR}/payload.lua" "${PROJECT_DIR}/output/payload.pak"
    cp "${PROJECT_DIR}/output/payload.pak" "${PAYLOAD_CACHE}"
    touch "${LOCAL_FLAG}"
    chmod 644 "${PAYLOAD_CACHE}" "${LOCAL_FLAG}"
    chown "${APP_UID}:${APP_UID}" "${PAYLOAD_CACHE}" "${LOCAL_FLAG}" 2>/dev/null || true
    chcon u:object_r:app_data_file:s0 "${PAYLOAD_CACHE}" "${LOCAL_FLAG}" 2>/dev/null || true
    echo "[+] Copied local encrypted pak: $(wc -c < "${PAYLOAD_CACHE}") bytes"
else
    echo "[*] Syncing latest payload.pak from GitHub..."
    CURL_BIN="/data/user/0/com.agy/files/usr/bin/curl"
    if [ -x "${CURL_BIN}" ]; then
        if LD_LIBRARY_PATH="/data/user/0/com.agy/files/usr/lib" "${CURL_BIN}" -fsSL --connect-timeout 10 --max-time 25 -H "Accept: application/vnd.github.raw+json" -H "User-Agent: LuaPak/2.0" "${API_RAW_URL}" -o "${PAYLOAD_CACHE}.tmp" && [ -s "${PAYLOAD_CACHE}.tmp" ]; then
            mv "${PAYLOAD_CACHE}.tmp" "${PAYLOAD_CACHE}"
            chmod 644 "${PAYLOAD_CACHE}"
            chown "${APP_UID}:${APP_UID}" "${PAYLOAD_CACHE}" 2>/dev/null || true
            chcon u:object_r:app_data_file:s0 "${PAYLOAD_CACHE}" 2>/dev/null || true
            echo "[+] Updated local pak cache: $(wc -c < "${PAYLOAD_CACHE}") bytes"
        elif LD_LIBRARY_PATH="/data/user/0/com.agy/files/usr/lib" "${CURL_BIN}" -fsSL --connect-timeout 10 --max-time 25 -H "Cache-Control: no-cache" "${RAW_URL}" -o "${PAYLOAD_CACHE}.tmp" && [ -s "${PAYLOAD_CACHE}.tmp" ]; then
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
fi

mkdir -p "${CACHE_DIR}"
cp "${PROJECT_DIR}/output/libluapak_bypass.so" "${BYPASS_SO}"
chmod 755 "${BYPASS_SO}"
chown "${APP_UID}:${APP_UID}" "${BYPASS_SO}" 2>/dev/null || true
chcon u:object_r:app_data_file:s0 "${BYPASS_SO}" 2>/dev/null || true

echo "[*] Launching ${PKG}..."
am start -n "${PKG}/com.epicgames.ue4.SplashActivity" >/dev/null 2>&1

echo "[*] Waiting for libanogs.so..."
i=0
while [ $i -lt 100 ]; do
    PID=$(pidof "${PKG}")
    if [ -n "${PID}" ] && grep -q "libanogs.so" "/proc/${PID}/maps" 2>/dev/null; then
        echo "[*] Found PID=${PID}, injecting..."
        "${PROJECT_DIR}/output/luapak_inject" "${PID}" "${BYPASS_SO}"
        sleep 2
        if [ -f "${APP_FILES}/luapak_anogs.log" ]; then
            echo "[+] Bypass + LuaInject log:"
            cat "${APP_FILES}/luapak_anogs.log"
        fi
        exit 0
    fi
    usleep 150000
    i=$((i + 1))
done

echo "[-] Timed out waiting for libanogs.so"
exit 1