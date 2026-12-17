# DroidDeck macOS Launcher

Консольный лаунчер для `scrcpy` под игры через **DroidDeck** на macOS (управление стрелками `↑`/`↓` + `Enter`).

## Быстрая установка на новом Mac

```bash
git clone https://github.com/ansyrv/scrcpy.git
cd scrcpy/droiddeck
./install-mac.sh
```

Скрипт:
1. Скачает актуальный релиз `scrcpy` для macOS (`arm64` / `x86_64`) в `droiddeck/scrcpy-bin/`.
2. Создаст `/Applications/DroidDeck.app` с иконкой и закрепит его в Dock.

## Управление в меню

- `↑` / `↓` (или `W` / `S`) — выбор пункта
- `Enter` / `Пробел` — запуск (на первом пункте) или переключение опции
- `←` / `→` — переключение опции
- `r` — быстрый старт `scrcpy`
- `q` / `Esc` — сохранение настроек в `~/.config/droiddeck-scrcpy.conf` и выход
