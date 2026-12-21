# Silicon Factory — M1 · Мастерская

Windows x64 · Godot 4.7.2 stable · Compatibility · соло или хост и один клиент. M0 принят, M1 готов к ручной проверке.

[Запустить](dist/SiliconFactory_M1_Windows_x64/SiliconFactory.exe) · [ZIP для переноса](dist/SiliconFactory_M1_Windows_x64.zip) · [Первые пять минут](docs/RUN_GAME.md) · [План](docs/superpowers/plans/2026-12-21-m1-workshop.md) · [Отчёт](PROGRESS.md) · [Кадры](docs/m1/screens.png)

Распакуйте ZIP полностью. Локальные сборки dist не входят в Git. Оба игрока используют M1 и один UDP-порт (по умолчанию 24567). Перед переносом мира M0 скопируйте папку слота. После записи в v2 мир открывается в M1.

В новом мире нажмите Tab, купите монтажную стойку, перенесите её со склада в первый личный слот. Закройте панель клавишей Q. Развернитесь к свободному полу, нажмите 1 и B, поверните модель клавишей R и установите левой кнопкой мыши.

## PowerShell из корня проекта
```powershell
$g = 'Godot_v4.7.2-stable_win64_console.exe'
$py = "$HOME\AppData\Local\Programs\Python\Python312\python.exe"
& $g --version
& $g --headless --path . --editor --import --quit
& $g --path .
& $py tools/test_all.py --godot $g
& $g --headless --path . -s res://tests/run_tests.gd -- --filter world
& $py tools/run_network_smoke.py --godot $g
New-Item -ItemType Directory -Force logs,dist/SiliconFactory_M1_Windows_x64 | Out-Null
& $py tools/window_pair.py $g
& $g --resolution 1280x720 --max-fps 60 -s res://tests/visual.gd
& $g --resolution 1920x1080 --max-fps 60 -s res://tests/visual.gd
& $g --resolution 1280x720 --max-fps 60 -s res://tests/workshop_visual.gd
& $g --resolution 1920x1080 --max-fps 60 -s res://tests/workshop_visual.gd -- en
& $g --headless --log-file logs/m1_soak.log -s res://tests/workshop_visual.gd -- soak
& $g --headless --path . --export-debug "Windows Desktop" dist/SiliconFactory_M1_Windows_x64/SiliconFactory.exe
& $g --headless --main-pack "$pwd/dist/SiliconFactory_M1_Windows_x64/SiliconFactory.pck" --script "$pwd/tests/workshop_visual.gd" --quit-after 600
Copy-Item docs/RUN_GAME.md dist/SiliconFactory_M1_Windows_x64/README.txt
Compress-Archive -Path dist/SiliconFactory_M1_Windows_x64/* -DestinationPath dist/SiliconFactory_M1_Windows_x64.zip -Force
```

Используйте фактический путь к Python 3 и Godot console. Импорт обязателен для нового клона. Для экспорта нужны шаблоны 4.7.2.stable. Сводные логи в logs/test_runs. Проверка данных отдельно — `& $py design_data/validate_seed.py`.

## Исходный пакет разработки от 21.12.2026
Ниже сохранён исходный контекст спецификации до начала разработки M0.

# Silicon Factory — пакет разработки для Codex
**Версия спецификации:** 1.0 / 21.12.2026  
**Назначение:** передать Codex цельную концепцию, архитектуру и проверяемые этапы. Это не готовая игра и не репозиторий с исходниками игры.

## Быстрый старт
1. Распакуйте этот архив в новую пустую папку проекта на ПК (например, `Documents/ChatGPT/SiliconFactory`).
2. Откройте корневую папку в Codex. Если уже есть проект, не распаковывайте поверх него без проверки.
3. Отправьте текст из `START_CODEX.md`. Открывать все документы вручную не обязательно.
4. После M0 запускайте следующие этапы по одному; попросите Codex сначала прочесть `PROGRESS.md` и актуальный план этапа. Каждый этап заканчивается запускаемой сборкой или проверяемым вертикальным срезом.
5. Если сессия закончилась, новая сессия читает `AGENTS.md`, `PROGRESS.md`, результаты тестов и последний коммит, а не начинает с нуля.

## Карта документов
- `AGENTS.md` — постоянные инструкции для Codex.
- `docs/superpowers/specs/2026-12-21-silicon-factory-design.md` — GDD: видение, игровой цикл, мир, прогрессия, системы, контент и границы.
- `docs/TECH_SPEC.md` — архитектура, сетевой протокол, модель данных, формулы, сохранения и производительность.
- `docs/ART_UI.md` — оригинальное визуальное направление, интерфейс, управление и ассеты.
- `docs/ROADMAP.md` — M0–M8, подэтапы, тестируемые критерии, зависимости и правила передачи.
- `docs/superpowers/plans/2026-12-21-m0-foundation.md` — подробный пошаговый план только первого этапа.
- `docs/QA.md` — тестовые сценарии, приёмка, игровые проверки.
- `design_data/catalog_seed.json` — стартовый набор данных для будущего игрового каталога.
- `design_data/README.md` — схема и условия использования стартовых данных.
- `design_data/validate_seed.py` — повторяемая проверка ссылок, рецептов, сборок и начального баланса (Python 3, без зависимостей).
- `START_CODEX.md` — готовое первое сообщение.
- `PROGRESS.md` — журнал состояния.

## Принятые игроком решения
- Гибрид tycoon + техническое производство + ручная сборка ПК/серверов.
- Покупка ресурсов в начале и собственная добыча в поздней игре.
- Хардкорная симуляция, но механики и интерфейсы открываются постепенно.
- 3D от первого лица, онлайн-кооператив для игры с другом, индустриальная стилизованная атмосфера.

## Проектные предположения (можно изменить до реализации)
- Рабочее название Silicon Factory; оригинальные мир, интерфейс, бренды и модели.
- Windows x64, Godot 4.8 stable (верифицировать на ПК), GDScript; без сторонних обязательных SDK.
- Один хост и один клиент, общий мир и деньги, LAN/direct IP, VPN или UDP port forwarding при необходимости. Без публичного матчмейкинга, облачной инфраструктуры и Steam API на первом релизе.
- Дискретное строительство на сетке, расширяемая территория, без воксельной добычи и полноценного открытого мира.
- Нет обязательного AFK-фарма: время симуляции течёт только при активном хосте. Без микротранзакций и реальных финансовых операций.
- Все цены и скорости — стартовые балансные гипотезы, а не измерения реального оборудования. Поддержка модов, выделенный сервер, более 2 игроков и real-world hardware catalog — возможные дальнейшие проекты.

## Критерий успеха
Два игрока запускают одну компанию, собирают и тестируют ПК, выполняют заказы, строят серверную, ведут электричество/сеть/охлаждение, расширяют производство и автоматизируют его. Сохранение устойчиво к перезапуску; нельзя удвоить ресурсы или деньги через гонку действий, а поздняя игра остаётся задачей на инженерную оптимизацию.
