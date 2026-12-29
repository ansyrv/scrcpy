#!/usr/bin/env zsh
set -u

SCRIPT_DIR="${0:A:h}"
export PATH="${SCRIPT_DIR}/scrcpy-bin:/opt/homebrew/bin:/usr/local/bin:${HOME}/Library/Android/sdk/platform-tools:$PATH"

CONFIG_FILE="${HOME}/.config/droiddeck-scrcpy.conf"

# Значения по умолчанию для DroidDeck
GAMEPAD_UHID=0
KEYBOARD_UHID=1
MOUSE_UHID=1
TURN_SCREEN_OFF=0
HIDE_NAV_BAR=0
FULLSCREEN=1
STAY_AWAKE=1
AUDIO=1
MAX_FPS="60"
BIT_RATE="12M"
VIDEO_CODEC="h264"
NEW_DISPLAY="wm16:10"
AUTO_WQHD=1
AUTO_START_APP=0
TARGET_SERIAL=""
SAVED_WM_SIZE=""
SAVED_FSG=""
SAVED_HIDE_GESTURE=""
SAVED_POINTER_SPEED=""

load_config() {
  if [[ -f "$CONFIG_FILE" ]]; then
    source "$CONFIG_FILE" 2>/dev/null || true
  fi
}

save_config() {
  mkdir -p "${CONFIG_FILE:h}"
  cat > "$CONFIG_FILE" <<EOF
GAMEPAD_UHID=${GAMEPAD_UHID}
KEYBOARD_UHID=${KEYBOARD_UHID}
MOUSE_UHID=${MOUSE_UHID}
TURN_SCREEN_OFF=${TURN_SCREEN_OFF}
HIDE_NAV_BAR=${HIDE_NAV_BAR}
FULLSCREEN=${FULLSCREEN}
STAY_AWAKE=${STAY_AWAKE}
AUDIO=${AUDIO}
MAX_FPS="${MAX_FPS}"
BIT_RATE="${BIT_RATE}"
VIDEO_CODEC="${VIDEO_CODEC}"
NEW_DISPLAY="${NEW_DISPLAY}"
AUTO_WQHD=${AUTO_WQHD}
AUTO_START_APP=${AUTO_START_APP}
TARGET_SERIAL="${TARGET_SERIAL}"
EOF
}

find_bins() {
  if [[ -x "${HOME}/Library/Android/sdk/platform-tools/adb" ]]; then
    export ADB="${HOME}/Library/Android/sdk/platform-tools/adb"
  elif command -v adb >/dev/null 2>&1; then
    export ADB="$(command -v adb)"
  else
    export ADB=""
  fi

  if command -v scrcpy >/dev/null 2>&1; then
    SCRCPY_BIN="$(command -v scrcpy)"
  else
    SCRCPY_BIN=""
  fi
}

flag_label() {
  if [[ "$1" == "1" ]]; then
    print -n "\e[32m[ВКЛ]\e[0m"
  else
    print -n "\e[90m[выкл]\e[0m"
  fi
}

toggle_var() {
  local name="$1"
  if [[ "${(P)name}" == "1" ]]; then
    typeset -g "$name=0"
  else
    typeset -g "$name=1"
  fi
}

cycle_fps() {
  case "$MAX_FPS" in
    60) MAX_FPS="90" ;;
    90) MAX_FPS="120" ;;
    120) MAX_FPS="30" ;;
    *) MAX_FPS="60" ;;
  esac
}

cycle_bitrate() {
  case "$BIT_RATE" in
    8M) BIT_RATE="12M" ;;
    12M) BIT_RATE="16M" ;;
    16M) BIT_RATE="24M" ;;
    24M) BIT_RATE="32M" ;;
    32M) BIT_RATE="40M" ;;
    40M) BIT_RATE="4M" ;;
    *) BIT_RATE="8M" ;;
  esac
}

cycle_codec() {
  if [[ "$VIDEO_CODEC" == "h265" ]]; then
    VIDEO_CODEC="h264"
  else
    VIDEO_CODEC="h265"
  fi
}

cycle_display() {
  case "$NEW_DISPLAY" in
    wm16:10) NEW_DISPLAY="off" ;;
    off) NEW_DISPLAY="crop16:10" ;;
    crop16:10) NEW_DISPLAY="1920x1200" ;;
    1920x1200) NEW_DISPLAY="2560x1600" ;;
    2560x1600) NEW_DISPLAY="1920x1080" ;;
    *) NEW_DISPLAY="wm16:10" ;;
  esac
}

compute_crop_16_10() {
  if [[ -z "$ADB" ]]; then
    return
  fi
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
  local wm_out
  wm_out="$("${adb_cmd[@]}" shell wm size 2>/dev/null | tr -d '\r')"
  local size_line
  size_line="$(echo "$wm_out" | grep -i "Override size:" | tail -n1)"
  [[ -z "$size_line" ]] && size_line="$(echo "$wm_out" | grep -i "Physical size:" | tail -n1)"
  local dims="${size_line##*: }"
  local w="${dims%x*}"
  local h="${dims#*x}"
  if [[ "$w" =~ ^[0-9]+$ && "$h" =~ ^[0-9]+$ ]] && (( h > w )); then
    local crop_h=$(( w * 16 / 10 ))
    if (( crop_h < h )); then
      local offset_y=$(( (h - crop_h) / 2 ))
      echo "${w}:${crop_h}:0:${offset_y}"
    fi
  fi
}

list_adb_devices() {
  if [[ -z "$ADB" ]]; then
    return
  fi
  "$ADB" devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1}'
}

select_device() {
  clear
  echo "=== Подключённые ADB-устройства ==="
  if [[ -z "$ADB" ]]; then
    echo "adb не найден."
    read -k1 "?Нажмите любую клавишу..."
    return
  fi
  local -a devs
  devs=(${(f)"$(list_adb_devices)"})
  if (( ${#devs[@]} == 0 )); then
    echo "Нет активных устройств. Подключите телефон по USB или Wi-Fi (adb connect)."
    TARGET_SERIAL=""
    read -k1 "?Нажмите любую клавишу..."
    return
  fi

  echo "0) Авто (если устройство одно)"
  local i=1
  for d in "${devs[@]}"; do
    echo "${i}) ${d}"
    ((i++))
  done
  echo ""
  read "choice?Выберите номер: "
  if [[ "$choice" == "0" || -z "$choice" ]]; then
    TARGET_SERIAL=""
  elif [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#devs[@]} )); then
    TARGET_SERIAL="${devs[$choice]}"
  fi
}

build_args() {
  SCRCPY_ARGS=()
  [[ -n "$TARGET_SERIAL" ]] && SCRCPY_ARGS+=("-s" "$TARGET_SERIAL")
  [[ "$GAMEPAD_UHID" == "1" ]] && SCRCPY_ARGS+=("--gamepad=uhid")
  [[ "$KEYBOARD_UHID" == "1" ]] && SCRCPY_ARGS+=("--keyboard=uhid")
  if [[ "$MOUSE_UHID" == "1" ]]; then
    SCRCPY_ARGS+=("--mouse=uhid")
  else
    SCRCPY_ARGS+=("--mouse=sdk" "--mouse-bind=++++:bhsn")
  fi
  [[ "$TURN_SCREEN_OFF" == "1" ]] && SCRCPY_ARGS+=("--turn-screen-off")
  [[ "$FULLSCREEN" == "1" ]] && SCRCPY_ARGS+=("--fullscreen")
  [[ "$STAY_AWAKE" == "1" ]] && SCRCPY_ARGS+=("--stay-awake")
  [[ "$AUDIO" == "0" ]] && SCRCPY_ARGS+=("--no-audio")
  if [[ "$NEW_DISPLAY" == "wm16:10" ]]; then
    # Основной экран displayId=0 уже переводится в 16:10 через wm size — без --crop и --new-display
    :
  elif [[ "$NEW_DISPLAY" == "crop16:10" ]]; then
    local crop_val="$(compute_crop_16_10)"
    [[ -n "$crop_val" ]] && SCRCPY_ARGS+=("--crop=${crop_val}")
  elif [[ "$NEW_DISPLAY" != "off" ]]; then
    SCRCPY_ARGS+=("--new-display=${NEW_DISPLAY}" "--no-vd-system-decorations")
  fi
  [[ "$AUTO_START_APP" == "1" ]] && SCRCPY_ARGS+=("--start-app=+com.droiddeck.launcher")
  SCRCPY_ARGS+=("--max-fps=${MAX_FPS}" "--video-bit-rate=${BIT_RATE}" "--video-codec=${VIDEO_CODEC}")
}

RESTORING=0

stop_stray_server() {
  local -a adb_cmd=("$@")
  "${adb_cmd[@]}" shell 'for p in $(ps -A -o PID,ARGS 2>/dev/null | grep "[c]om\.genymobile\.scrcpy\.Server" | while read pid rest; do echo "$pid"; done); do kill "$p" 2>/dev/null || true; done' >/dev/null 2>&1 || true
}

stop_watchdog() {
  local -a adb_cmd=("$@")
  "${adb_cmd[@]}" shell 'if [ -f /data/local/tmp/droiddeck_watchdog.pid ]; then wp=$(cat /data/local/tmp/droiddeck_watchdog.pid 2>/dev/null); [ -n "$wp" ] && kill "$wp" 2>/dev/null || true; rm -f /data/local/tmp/droiddeck_watchdog.pid; fi' >/dev/null 2>&1 || true
}

start_phone_watchdog() {
  [[ -z "$ADB" ]] && return
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")

  # Если ни одна настройка не менялась — watchdog не нужен
  if [[ -z "$SAVED_WM_SIZE" && -z "$SAVED_FSG" && -z "$SAVED_HIDE_GESTURE" && -z "$SAVED_POINTER_SPEED" && "$STAY_AWAKE" != "1" ]]; then
    return
  fi

  local stay_flag="0"
  [[ "$STAY_AWAKE" == "1" ]] && stay_flag="1"

  # Записываем исходное состояние и watchdog прямо на телефон:
  # даже если Mac уснёт, закроют Terminal (SIGHUP) или оборвётся Wi-Fi — телефон сам всё вернёт
  "${adb_cmd[@]}" shell "cat > /data/local/tmp/droiddeck_state <<'EOF'
ORIG_WM=${SAVED_WM_SIZE}
ORIG_FSG=${SAVED_FSG}
ORIG_HIDE=${SAVED_HIDE_GESTURE}
ORIG_PTR=${SAVED_POINTER_SPEED}
STAY_ON=${stay_flag}
EOF
cat > /data/local/tmp/droiddeck_watchdog.sh <<'EOF'
#!/system/bin/sh
STATE=/data/local/tmp/droiddeck_state
PIDFILE=/data/local/tmp/droiddeck_watchdog.pid
echo \$\$ > \"\$PIDFILE\"
is_scrcpy_up() {
  ps -A -o PID,ARGS 2>/dev/null | grep -q '[c]om\.genymobile\.scrcpy\.Server'
}
restore_now() {
  [ -f \"\$STATE\" ] || return 0
  . \"\$STATE\"
  if [ -n \"\$ORIG_FSG\" ]; then settings put global force_fsg_nav_bar \"\$ORIG_FSG\" >/dev/null 2>&1; fi
  if [ -n \"\$ORIG_HIDE\" ]; then settings put global hide_gesture_line \"\$ORIG_HIDE\" >/dev/null 2>&1; fi
  if [ -n \"\$ORIG_PTR\" ]; then settings put system pointer_speed \"\$ORIG_PTR\" >/dev/null 2>&1; fi
  if [ \"\$ORIG_WM\" = \"reset\" ]; then
    wm size reset >/dev/null 2>&1
  elif [ -n \"\$ORIG_WM\" ]; then
    wm size \"\$ORIG_WM\" >/dev/null 2>&1
  fi
  if [ \"\$STAY_ON\" = \"1\" ]; then svc power stayon false >/dev/null 2>&1; fi
  rm -f \"\$STATE\"
}
# Ждём старта scrcpy-server до 20 секунд
seen=0
i=0
while [ \$i -lt 20 ]; do
  if is_scrcpy_up; then
    seen=1
    break
  fi
  sleep 1
  i=\$((i + 1))
done
if [ \$seen -eq 1 ]; then
  while is_scrcpy_up; do
    sleep 1
  done
fi
restore_now
if [ \"\$(cat \"\$PIDFILE\" 2>/dev/null)\" = \"\$\$\" ]; then
  rm -f \"\$PIDFILE\"
fi
EOF
chmod 755 /data/local/tmp/droiddeck_watchdog.sh
if [ -f /data/local/tmp/droiddeck_watchdog.pid ]; then
  wp=\$(cat /data/local/tmp/droiddeck_watchdog.pid 2>/dev/null)
  [ -n \"\$wp\" ] && kill \"\$wp\" 2>/dev/null || true
fi
setsid /system/bin/sh /data/local/tmp/droiddeck_watchdog.sh </dev/null >/dev/null 2>&1 &" >/dev/null 2>&1 || true
}

restore_from_device_state() {
  [[ -z "$ADB" ]] && return
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
  stop_stray_server "${adb_cmd[@]}"
  stop_watchdog "${adb_cmd[@]}"
  "${adb_cmd[@]}" shell '
    if [ -f /data/local/tmp/droiddeck_state ]; then
      . /data/local/tmp/droiddeck_state
      [ -n "$ORIG_FSG" ] && settings put global force_fsg_nav_bar "$ORIG_FSG" >/dev/null 2>&1 || settings put global force_fsg_nav_bar 0 >/dev/null 2>&1
      [ -n "$ORIG_HIDE" ] && settings put global hide_gesture_line "$ORIG_HIDE" >/dev/null 2>&1 || settings put global hide_gesture_line 0 >/dev/null 2>&1
      [ -n "$ORIG_PTR" ] && settings put system pointer_speed "$ORIG_PTR" >/dev/null 2>&1 || settings put system pointer_speed 0 >/dev/null 2>&1
      if [ "$ORIG_WM" = "reset" ]; then
        wm size reset >/dev/null 2>&1
      elif [ -n "$ORIG_WM" ]; then
        wm size "$ORIG_WM" >/dev/null 2>&1
      fi
      rm -f /data/local/tmp/droiddeck_state
    else
      settings put global force_fsg_nav_bar 0 >/dev/null 2>&1
      settings put global hide_gesture_line 0 >/dev/null 2>&1
    fi
    svc power stayon false >/dev/null 2>&1
  ' >/dev/null 2>&1 || true
}

restore_all() {
  (( RESTORING == 1 )) && return
  RESTORING=1
  if [[ -n "$ADB" && ( -n "$SAVED_WM_SIZE" || -n "$SAVED_FSG" || -n "$SAVED_HIDE_GESTURE" || -n "$SAVED_POINTER_SPEED" ) ]]; then
    local -a adb_cmd=("$ADB")
    [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
    stop_stray_server "${adb_cmd[@]}"
    stop_watchdog "${adb_cmd[@]}"
    restore_pointer_speed
    restore_navbar
    restore_wm_size
    "${adb_cmd[@]}" shell 'svc power stayon false; rm -f /data/local/tmp/droiddeck_state' >/dev/null 2>&1 || true
  fi
  RESTORING=0
}

restore_pointer_speed() {
  if [[ -n "$ADB" && -n "$SAVED_POINTER_SPEED" ]]; then
    local -a adb_cmd=("$ADB")
    [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
    "${adb_cmd[@]}" shell settings put system pointer_speed "$SAVED_POINTER_SPEED" >/dev/null 2>&1 || true
    SAVED_POINTER_SPEED=""
  fi
}

tune_pointer_speed_if_needed() {
  SAVED_POINTER_SPEED=""
  [[ "$MOUSE_UHID" != "1" || -z "$ADB" ]] && return
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
  local cur_ptr
  cur_ptr="$("${adb_cmd[@]}" shell settings get system pointer_speed 2>/dev/null | tr -d '\r')"
  [[ "$cur_ptr" == "null" || -z "$cur_ptr" ]] && cur_ptr="0"
  if [[ "$cur_ptr" != "-4" ]]; then
    if "${adb_cmd[@]}" shell settings put system pointer_speed -4 >/dev/null 2>&1; then
      SAVED_POINTER_SPEED="$cur_ptr"
    fi
  fi
}

restore_navbar() {
  if [[ -n "$ADB" && ( -n "$SAVED_FSG" || -n "$SAVED_HIDE_GESTURE" ) ]]; then
    local -a adb_cmd=("$ADB")
    [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
    [[ -n "$SAVED_FSG" ]] && "${adb_cmd[@]}" shell settings put global force_fsg_nav_bar "$SAVED_FSG" >/dev/null 2>&1 || true
    [[ -n "$SAVED_HIDE_GESTURE" ]] && "${adb_cmd[@]}" shell settings put global hide_gesture_line "$SAVED_HIDE_GESTURE" >/dev/null 2>&1 || true
    SAVED_FSG=""
    SAVED_HIDE_GESTURE=""
  fi
}

hide_navbar_if_needed() {
  SAVED_FSG=""
  SAVED_HIDE_GESTURE=""
  [[ "$HIDE_NAV_BAR" != "1" || -z "$ADB" ]] && return
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
  local cur_fsg cur_hide
  cur_fsg="$("${adb_cmd[@]}" shell settings get global force_fsg_nav_bar 2>/dev/null | tr -d '\r')"
  cur_hide="$("${adb_cmd[@]}" shell settings get global hide_gesture_line 2>/dev/null | tr -d '\r')"
  if [[ "$cur_fsg" != "1" || "$cur_hide" != "1" ]]; then
    [[ "$cur_fsg" == "null" || -z "$cur_fsg" ]] && cur_fsg="0"
    [[ "$cur_hide" == "null" || -z "$cur_hide" ]] && cur_hide="0"
    if "${adb_cmd[@]}" shell "settings put global force_fsg_nav_bar 1; settings put global hide_gesture_line 1" >/dev/null 2>&1; then
      SAVED_FSG="$cur_fsg"
      SAVED_HIDE_GESTURE="$cur_hide"
    fi
  fi
}

restore_wm_size() {
  if [[ -n "$SAVED_WM_SIZE" && -n "$ADB" ]]; then
    local -a adb_cmd=("$ADB")
    [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
    if [[ "$SAVED_WM_SIZE" == "reset" ]]; then
      "${adb_cmd[@]}" shell wm size reset >/dev/null 2>&1 || true
    else
      "${adb_cmd[@]}" shell wm size "$SAVED_WM_SIZE" >/dev/null 2>&1 || true
    fi
    SAVED_WM_SIZE=""
  fi
}

enable_wqhd_if_needed() {
  SAVED_WM_SIZE=""
  [[ -z "$ADB" ]] && return
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
  local wm_out
  wm_out="$("${adb_cmd[@]}" shell wm size 2>/dev/null | tr -d '\r')"
  local override_line phys_line prev_size="" phys_dims="" cur_dims=""
  override_line="$(echo "$wm_out" | grep -i "Override size:" | tail -n1)"
  phys_line="$(echo "$wm_out" | grep -i "Physical size:" | tail -n1)"
  [[ -n "$override_line" ]] && prev_size="${override_line##*: }"
  [[ -n "$phys_line" ]] && phys_dims="${phys_line##*: }"
  cur_dims="${prev_size:-$phys_dims}"

  if [[ "$NEW_DISPLAY" == "wm16:10" ]]; then
    local phys_w="${phys_dims%x*}"
    local phys_h="${phys_dims#*x}"
    if [[ "$phys_w" =~ ^[0-9]+$ && "$phys_h" =~ ^[0-9]+$ ]] && (( phys_h > phys_w )); then
      local target_h=$(( phys_w * 16 / 10 ))
      local target_dims="${phys_w}x${target_h}"
      if [[ "$cur_dims" != "$target_dims" ]]; then
        if "${adb_cmd[@]}" shell wm size "$target_dims" >/dev/null 2>&1; then
          SAVED_WM_SIZE="${prev_size:-reset}"
          sleep 0.5
        else
          echo "Предупреждение: не удалось переключить экран в 16:10 (${target_dims}) через ADB."
        fi
      fi
    fi
    return
  fi

  [[ "$AUTO_WQHD" != "1" ]] && return
  if [[ -n "$override_line" ]]; then
    if "${adb_cmd[@]}" shell wm size reset >/dev/null 2>&1; then
      SAVED_WM_SIZE="$prev_size"
      sleep 0.5
    else
      echo "Предупреждение: не удалось переключить WQHD+ через ADB (на Xiaomi включите «Отладка по USB (Настройки безопасности)»)."
    fi
  fi
}

launch_scrcpy() {
  save_config
  clear
  if [[ -z "$SCRCPY_BIN" ]]; then
    echo "Ошибка: scrcpy не найден. Установите его в scrcpy-bin или через Homebrew."
    read -k1 "?Нажмите любую клавишу..."
    return
  fi

  local -a devs
  devs=(${(f)"$(list_adb_devices)"})
  if (( ${#devs[@]} == 0 )); then
    echo "Ошибка: нет подключённых ADB-устройств."
    echo "Проверьте USB-отладку или подключение по Wi-Fi."
    read -k1 "?Нажмите любую клавишу для возврата в меню..."
    return
  fi

  # Если осталась незакрытая прошлая сессия без сервера — сначала вернём исходное состояние телефона
  if [[ -n "$ADB" ]]; then
    local -a pre_cmd=("$ADB")
    [[ -n "$TARGET_SERIAL" ]] && pre_cmd+=("-s" "$TARGET_SERIAL")
    local has_state
    has_state="$("${pre_cmd[@]}" shell '[ -f /data/local/tmp/droiddeck_state ] && ! (ps -A -o PID,ARGS 2>/dev/null | grep -q "[c]om\.genymobile\.scrcpy\.Server") && echo STALE || echo OK' 2>/dev/null | tr -d '\r')"
    if [[ "$has_state" == "STALE" ]]; then
      restore_from_device_state
      sleep 0.4
    fi
  fi

  enable_wqhd_if_needed
  hide_navbar_if_needed
  tune_pointer_speed_if_needed
  start_phone_watchdog
  build_args
  echo "Запуск: scrcpy ${SCRCPY_ARGS[*]}"
  if [[ -n "$SAVED_WM_SIZE" ]]; then
    if [[ "$NEW_DISPLAY" == "wm16:10" ]]; then
      echo "Разрешение телефона: 16:10 (при выходе вернётся ${SAVED_WM_SIZE})"
    else
      echo "Разрешение телефона изменено (при выходе вернётся ${SAVED_WM_SIZE})"
    fi
  fi
  [[ -n "$SAVED_FSG" || -n "$SAVED_HIDE_GESTURE" ]] && echo "Кнопки навигации справа скрыты (при выходе вернутся)"
  [[ -n "$SAVED_POINTER_SPEED" ]] && echo "Скорость UHID-мыши: -4 (при выходе вернётся ${SAVED_POINTER_SPEED})"
  echo "Автосброс экрана/кнопок на телефоне активен (watchdog)."
  echo "Для выхода из полного экрана: Cmd+F | Выход: закройте окно scrcpy."
  echo ""
  "$SCRCPY_BIN" "${SCRCPY_ARGS[@]}"
  local rc=$?
  restore_all
  if (( rc != 0 )); then
    echo ""
    echo "scrcpy завершился с кодом $rc."
    read -k1 "?Нажмите любую клавишу для возврата в меню..."
  fi
}

print_row() {
  local idx="$1"
  local cur="$2"
  local text="$3"
  if (( idx == cur )); then
    print -r -- $'\e[7m > '"${text}"$' \e[0m'
  else
    print -r -- "   ${text}"
  fi
}

read_key() {
  local k1="" k2="" k3=""
  IFS= read -rs -k1 k1
  if [[ "$k1" == $'\e' ]]; then
    if IFS= read -rs -k1 -t 0.05 k2; then
      if [[ "$k2" == "[" || "$k2" == "O" ]]; then
        IFS= read -rs -k1 -t 0.05 k3
        case "$k3" in
          A) REPLY="UP"; return ;;
          B) REPLY="DOWN"; return ;;
          C) REPLY="RIGHT"; return ;;
          D) REPLY="LEFT"; return ;;
        esac
      fi
    fi
    REPLY="ESC"
    return
  fi
  case "$k1" in
    $'\n'|$'\r') REPLY="ENTER" ;;
    " ") REPLY="SPACE" ;;
    w|W|k|K) REPLY="UP" ;;
    s|S|j|J) REPLY="DOWN" ;;
    a|A|h|H) REPLY="LEFT" ;;
    d|D|l|L) REPLY="RIGHT" ;;
    r|R) REPLY="RUN" ;;
    q|Q) REPLY="QUIT" ;;
    *) REPLY="$k1" ;;
  esac
}

activate_item() {
  local idx="$1"
  case "$idx" in
    0) launch_scrcpy ;;
    1) toggle_var GAMEPAD_UHID ;;
    2) toggle_var KEYBOARD_UHID ;;
    3) toggle_var MOUSE_UHID ;;
    4) toggle_var TURN_SCREEN_OFF ;;
    5) toggle_var FULLSCREEN ;;
    6) toggle_var STAY_AWAKE ;;
    7) toggle_var AUDIO ;;
    8) cycle_fps ;;
    9) cycle_bitrate ;;
    10) cycle_codec ;;
    11) cycle_display ;;
    12) toggle_var AUTO_WQHD ;;
    13) toggle_var AUTO_START_APP ;;
    14) toggle_var HIDE_NAV_BAR ;;
    15) select_device ;;
    16)
      restore_from_device_state
      echo "Экран, кнопки навигации и scrcpy-server сброшены."
      sleep 1
      ;;
    17) save_config; exit 0 ;;
  esac
}

main() {
  if [[ "${1:-}" == "--restore" ]]; then
    load_config
    find_bins
    restore_from_device_state
    echo "Экран, кнопки навигации и scrcpy-server сброшены."
    exit 0
  fi

  if [[ "${1:-}" == "--run" ]]; then
    load_config
    find_bins
    trap 'restore_all' EXIT INT TERM HUP QUIT
    launch_scrcpy
    exit $?
  fi

  load_config
  find_bins
  local cur=0
  local max_idx=17

  # Скрываем курсор на время меню и возвращаем при выходе
  tput civis 2>/dev/null || true
  trap 'restore_all; tput cnorm 2>/dev/null || true' EXIT INT TERM HUP QUIT

  while true; do
    build_args
    local -a devs
    devs=(${(f)"$(list_adb_devices)"})

    clear
    echo "=========================================="
    echo "       DroidDeck Scrcpy Launcher"
    echo "=========================================="
    if (( ${#devs[@]} == 0 )); then
      echo "ADB-устройство: \e[31mне найдено\e[0m"
    elif [[ -n "$TARGET_SERIAL" ]]; then
      echo "ADB-устройство: \e[32m${TARGET_SERIAL}\e[0m"
    else
      echo "ADB-устройство: \e[32m${devs[1]}\e[0m (всего: ${#devs[@]})"
    fi
    echo "------------------------------------------"

    print_row 0  $cur $'\e[1;32m▶ ЗАПУСТИТЬ scrcpy\e[0m'
    print_row 1  $cur "Геймпад UHID          $(flag_label $GAMEPAD_UHID)"
    print_row 2  $cur "Клавиатура UHID       $(flag_label $KEYBOARD_UHID)"
    print_row 3  $cur "Мышь UHID (выкл=Mac)  $(flag_label $MOUSE_UHID)"
    print_row 4  $cur "Выкл. экран телефона  $(flag_label $TURN_SCREEN_OFF)"
    print_row 5  $cur "Полный экран          $(flag_label $FULLSCREEN)"
    print_row 6  $cur "Не усыплять телефон   $(flag_label $STAY_AWAKE)"
    print_row 7  $cur "Звук                  $(flag_label $AUDIO)"
    print_row 8  $cur "Макс. FPS             "$'\e[36m'"${MAX_FPS}"$'\e[0m'
    print_row 9  $cur "Битрейт видео         "$'\e[36m'"${BIT_RATE}"$'\e[0m'
    print_row 10 $cur "Видеокодек            "$'\e[36m'"${VIDEO_CODEC}"$'\e[0m'
    print_row 11 $cur "Режим экрана (16:10)  "$'\e[36m'"${NEW_DISPLAY}"$'\e[0m'
    print_row 12 $cur "Авто WQHD+ на игру    $(flag_label $AUTO_WQHD)"
    print_row 13 $cur "Автостарт DroidDeck   $(flag_label $AUTO_START_APP)"
    print_row 14 $cur "Скрывать кнопки нав.  $(flag_label $HIDE_NAV_BAR)"
    print_row 15 $cur "Выбрать устройство ADB"
    print_row 16 $cur "Сбросить экран и кнопки"
    print_row 17 $cur "Выход"

    echo "------------------------------------------"
    echo "↑/↓ — выбор | Enter/Space — перекл./запуск | r — старт | q — выход"
    echo "Команда: scrcpy ${SCRCPY_ARGS[*]}"

    read_key
    case "$REPLY" in
      UP)
        (( cur = (cur - 1 + max_idx + 1) % (max_idx + 1) ))
        ;;
      DOWN)
        (( cur = (cur + 1) % (max_idx + 1) ))
        ;;
      ENTER|SPACE)
        activate_item "$cur"
        ;;
      LEFT|RIGHT)
        if (( cur >= 1 && cur <= 14 )); then
          activate_item "$cur"
        fi
        ;;
      RUN)
        launch_scrcpy
        ;;
      QUIT|ESC)
        save_config
        exit 0
        ;;
    esac
  done
}

main "$@"
