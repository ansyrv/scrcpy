#!/usr/bin/env zsh
set -u

SCRIPT_DIR="${0:A:h}"
export PATH="${SCRIPT_DIR}/scrcpy-bin:/opt/homebrew/bin:/usr/local/bin:${HOME}/Library/Android/sdk/platform-tools:$PATH"

CONFIG_FILE="${HOME}/.config/droiddeck-scrcpy.conf"

# Значения по умолчанию для DroidDeck
GAMEPAD_UHID=1
KEYBOARD_UHID=0
MOUSE_UHID=0
TURN_SCREEN_OFF=1
FULLSCREEN=1
STAY_AWAKE=1
AUDIO=1
MAX_FPS="60"
BIT_RATE="32M"
VIDEO_CODEC="h265"
NEW_DISPLAY="crop16:10"
AUTO_WQHD=1
AUTO_START_APP=0
TARGET_SERIAL=""
SAVED_WM_SIZE=""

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
    crop16:10) NEW_DISPLAY="off" ;;
    off) NEW_DISPLAY="1920x1200" ;;
    1920x1200) NEW_DISPLAY="2560x1600" ;;
    2560x1600) NEW_DISPLAY="1920x1080" ;;
    *) NEW_DISPLAY="crop16:10" ;;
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
  [[ "$MOUSE_UHID" == "1" ]] && SCRCPY_ARGS+=("--mouse=uhid")
  [[ "$TURN_SCREEN_OFF" == "1" ]] && SCRCPY_ARGS+=("--turn-screen-off")
  [[ "$FULLSCREEN" == "1" ]] && SCRCPY_ARGS+=("--fullscreen")
  [[ "$STAY_AWAKE" == "1" ]] && SCRCPY_ARGS+=("--stay-awake")
  [[ "$AUDIO" == "0" ]] && SCRCPY_ARGS+=("--no-audio")
  if [[ "$NEW_DISPLAY" == "crop16:10" ]]; then
    local crop_val="$(compute_crop_16_10)"
    [[ -n "$crop_val" ]] && SCRCPY_ARGS+=("--crop=${crop_val}")
  elif [[ "$NEW_DISPLAY" != "off" ]]; then
    SCRCPY_ARGS+=("--new-display=${NEW_DISPLAY}")
  fi
  [[ "$AUTO_START_APP" == "1" ]] && SCRCPY_ARGS+=("--start-app=+com.droiddeck.launcher")
  SCRCPY_ARGS+=("--max-fps=${MAX_FPS}" "--video-bit-rate=${BIT_RATE}" "--video-codec=${VIDEO_CODEC}")
}

restore_wm_size() {
  if [[ -n "$SAVED_WM_SIZE" && -n "$ADB" ]]; then
    local -a adb_cmd=("$ADB")
    [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
    "${adb_cmd[@]}" shell wm size "$SAVED_WM_SIZE" >/dev/null 2>&1 || true
    SAVED_WM_SIZE=""
  fi
}

enable_wqhd_if_needed() {
  SAVED_WM_SIZE=""
  [[ "$AUTO_WQHD" != "1" || -z "$ADB" ]] && return
  local -a adb_cmd=("$ADB")
  [[ -n "$TARGET_SERIAL" ]] && adb_cmd+=("-s" "$TARGET_SERIAL")
  local wm_out
  wm_out="$("${adb_cmd[@]}" shell wm size 2>/dev/null | tr -d '\r')"
  local override_line
  override_line="$(echo "$wm_out" | grep -i "Override size:" | tail -n1)"
  if [[ -n "$override_line" ]]; then
    local prev_size="${override_line##*: }"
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

  enable_wqhd_if_needed
  build_args
  echo "Запуск: scrcpy ${SCRCPY_ARGS[*]}"
  [[ -n "$SAVED_WM_SIZE" ]] && echo "Разрешение телефона: WQHD+ (при выходе вернётся ${SAVED_WM_SIZE})"
  echo "Для выхода из полного экрана: Cmd+F | Выход: закройте окно scrcpy."
  echo ""
  "$SCRCPY_BIN" "${SCRCPY_ARGS[@]}"
  local rc=$?
  restore_wm_size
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
    14) select_device ;;
    15) save_config; exit 0 ;;
  esac
}

main() {
  load_config
  find_bins
  local cur=0
  local max_idx=15

  # Скрываем курсор на время меню и возвращаем при выходе
  tput civis 2>/dev/null || true
  trap 'restore_wm_size; tput cnorm 2>/dev/null || true' EXIT INT TERM

  while true; do
    build_args
    local -a devs
    devs=(${(f)"$(list_adb_devices)"})

    clear
    echo "=========================================="
    echo "       DroidDeck scrcpy Launcher"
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
    print_row 3  $cur "Мышь UHID             $(flag_label $MOUSE_UHID)"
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
    print_row 14 $cur "Выбрать устройство ADB"
    print_row 15 $cur "Выход"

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
        if (( cur >= 1 && cur <= 13 )); then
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

main
