#!/bin/sh
# =============================================================================
# kindle-footnote-noflash — apply.sh
# Runtime dynamic patcher for Kindle AwesomeWM (lab126_ligl.lua)
# - Zero modification to read-only rootfs (uses tmpfs + mount --bind)
# - Zero proprietary Amazon code shipped (patches stock file on-device)
# - Rebooting Kindle always restores 100% stock behavior
# =============================================================================

MODE="${1:-reagl}"
BASE="/mnt/us/extensions/footnote-noflash"
TARGET="/etc/xdg/awesome/lab126_ligl.lua"
RELOAD_SH="/tmp/footnote_noflash_reload.sh"
LOG="$BASE/run.log"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }

log "=== apply.sh start mode=$MODE ==="

case "$MODE" in
    reagl)
        LABEL="REAGL Flashless"
        ;;
    fast)
        LABEL="Fast Skip"
        ;;
    restore)
        LABEL="Stock Original"
        ;;
    *)
        log "ERROR: unknown mode $MODE"
        eips 0 38 "Footnote No-Flash: unknown mode $MODE          "
        exit 1
        ;;
esac

if [ ! -f "$TARGET" ] || ! grep -q "^function ligl_set_trigger(" "$TARGET"; then
    log "ERROR: $TARGET not found or missing ligl_set_trigger"
    eips 0 38 "Footnote No-Flash: unsupported firmware        "
    exit 1
fi

# Write detached reload + patch helper to /tmp so stopping lab126_gui/x will NOT kill it
cat > "$RELOAD_SH" << 'EOF'
#!/bin/sh
trap '' HUP TERM INT
MODE="$1"
BASE="/mnt/us/extensions/footnote-noflash"
TARGET="/etc/xdg/awesome/lab126_ligl.lua"
TMP_LUA="/tmp/footnote_noflash_ligl.lua"
STATE="$BASE/current_mode"
LOG="$BASE/run.log"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }

patch_ligl_lua() {
    _mode="$1"
    _src="$2"
    _dst="$3"
    awk -v mode="$_mode" '
    {
        print $0
        if (!patched && $0 ~ /^function ligl_set_trigger\(/) {
            patched = 1
            if (mode == "reagl") {
                print "    -- [footnote-noflash:reagl] downgrade KPPMainApp footnote/bottom-sheet FAST_FULL (1) to REAGL (19)"
                print "    if win and win.c and win.c.name and string.find(win.c.name, \"ID:com.lab126.krpp\", 1, true)"
                print "        and triggerType == TRIGGER_TYPE_CLIENT_NEXT_DRAW"
                print "        and flashFid == 1"
                print "        and (flags == nil or flags == 0)"
                print "    then"
                print "        log_info(\"footnote-noflash[reagl]: downgrade flashFid 1 -> 19 for %s\", win.c.name)"
                print "        flashFid = 19"
                print "    end"
            } else if (mode == "fast") {
                print "    -- [footnote-noflash:fast] skip KPPMainApp footnote/bottom-sheet FAST_FULL (1) trigger (no pause/flash)"
                print "    if win and win.c and win.c.name and string.find(win.c.name, \"ID:com.lab126.krpp\", 1, true)"
                print "        and triggerType == TRIGGER_TYPE_CLIENT_NEXT_DRAW"
                print "        and flashFid == 1"
                print "        and (flags == nil or flags == 0)"
                print "    then"
                print "        log_info(\"footnote-noflash[fast]: skip flashFid 1 trigger for %s\", win.c.name)"
                print "        return"
                print "    end"
            }
        }
    }
    END {
        if (!patched) exit 2
    }
    ' "$_src" > "$_dst"
}

sleep 1
PID_BEFORE="$(pidof awesome 2>/dev/null)"
log "detached reload start mode=$MODE awesome_pid_before=$PID_BEFORE"

# 1. Stop upper GUI framework (cvm / KPPMainApp / pillowd)
stop lab126_gui >> "$LOG" 2>&1
log "stop lab126_gui rc=$?"
sleep 1

# 2. Stop X / awesome so awesome truly reloads lab126_ligl.lua
STOPPED_X=0
if stop x >> "$LOG" 2>&1; then
    STOPPED_X=1
    log "stop x OK"
    sleep 1
else
    log "stop x non-zero, will reload awesome while lab126_gui is stopped"
fi

# 3. Always unmount any previous bind mount first so we read the true stock file
if grep -q " $TARGET " /proc/mounts 2>/dev/null; then
    umount "$TARGET" >> "$LOG" 2>&1
    log "umount old bind rc=$?"
fi

if [ "$MODE" = "restore" ]; then
    rm -f "$STATE" "$TMP_LUA"
    log "restored to stock original"
else
    # Dynamically patch stock lab126_ligl.lua into tmpfs (/tmp)
    if patch_ligl_lua "$MODE" "$TARGET" "$TMP_LUA" >> "$LOG" 2>&1; then
        chmod 644 "$TMP_LUA" 2>/dev/null
        SYNTAX_OK=1
        if [ -x /mnt/us/koreader/luajit ]; then
            if ! /mnt/us/koreader/luajit -e "local f,err=loadfile('$TMP_LUA'); if not f then io.stderr:write(tostring(err)..'\n'); os.exit(1) end" >> "$LOG" 2>&1; then
                SYNTAX_OK=0
                log "ERROR: lua loadfile syntax check FAILED, skipping bind mount"
                rm -f "$TMP_LUA"
            else
                log "lua loadfile syntax check OK"
            fi
        fi
        if [ "$SYNTAX_OK" -eq 1 ]; then
            if mount --bind "$TMP_LUA" "$TARGET" >> "$LOG" 2>&1; then
                echo "$MODE" > "$STATE"
                log "mount --bind OK ($TMP_LUA -> $TARGET)"
            else
                log "ERROR: mount --bind FAILED"
                rm -f "$STATE"
            fi
        fi
    else
        log "ERROR: dynamic awk patch failed rc=$?"
        rm -f "$TMP_LUA" "$STATE"
    fi
fi
sync

# 4. Restart X / awesome BEFORE starting lab126_gui
if [ "$STOPPED_X" -eq 1 ]; then
    start x >> "$LOG" 2>&1
    log "start x rc=$?"
else
    killall -HUP awesome >> "$LOG" 2>&1
    log "killall -HUP awesome (under stopped lab126_gui) rc=$?"
fi

# Wait for awesome process to come up (up to 10s)
i=0
while [ $i -lt 10 ]; do
    PID_AFTER="$(pidof awesome 2>/dev/null)"
    if [ -n "$PID_AFTER" ]; then
        break
    fi
    sleep 1
    i=$((i + 1))
done
log "awesome_pid_after=$PID_AFTER (waited ${i}s)"

# Wait for winmgr LIPC ready (up to 5s)
i=0
while [ $i -lt 5 ]; do
    if lipc-get-prop com.lab126.winmgr winmgrReady >/dev/null 2>&1; then
        break
    fi
    sleep 1
    i=$((i + 1))
done
log "winmgrReady check done (${i}s)"

# 5. Start upper GUI framework cleanly on top of reloaded awesome
start lab126_gui >> "$LOG" 2>&1
log "start lab126_gui rc=$?"

# 6. Wait for UI to initialize, explicitly unpause winmgr, and bring Home screen up
sleep 3
i=0
HOME_OK=0
while [ $i -lt 12 ]; do
    lipc-set-prop com.lab126.winmgr liglPause 0 >/dev/null 2>&1
    lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home >/dev/null 2>&1
    ACTIVE="$(lipc-get-prop com.lab126.winmgr getActiveAppTitle 2>/dev/null)"
    if [ -n "$ACTIVE" ]; then
        log "active app detected: $ACTIVE (round $i)"
        HOME_OK=1
        break
    fi
    sleep 2
    i=$((i + 1))
done

# Final unpause + redraw so screen never stays blank white
sleep 1
lipc-set-prop com.lab126.winmgr liglPause 0 >/dev/null 2>&1
lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home >/dev/null 2>&1
sleep 1
lipc-set-prop com.lab126.winmgr liglFlash "full" >/dev/null 2>&1
eips -f >/dev/null 2>&1
log "=== detached reload done home_ok=$HOME_OK ==="
EOF
chmod 755 "$RELOAD_SH" 2>/dev/null

eips 0 38 "Applying [$LABEL], reloading UI (~15s)...      "
sync

# Launch detached from KUAL/lab126_gui process group
if command -v setsid >/dev/null 2>&1; then
    setsid sh "$RELOAD_SH" "$MODE" >/dev/null 2>&1 </dev/null &
else
    nohup sh "$RELOAD_SH" "$MODE" >/dev/null 2>&1 </dev/null &
fi

exit 0
