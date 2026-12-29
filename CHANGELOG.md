# Changelog

Все значимые изменения проекта Railway Evolution фиксируются в этом файле.

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/),
версии — по [Semantic Versioning](https://semver.org/lang/ru/).

## [Unreleased]

## [0.1.0] — 2026-12-29

### Добавлено
- Этап 0: проект Godot 4.8 Stable («Railway Evolution», GDScript, Forward+, 1280×720).
- Стартовая сцена `scenes/Main.tscn`: окружение с небом, направленный свет, камера. Скриптов и механик нет.
- Структура каталогов: `scenes/`, `scripts/`, `resources/`, `assets/`.
- Документация: `README.md`, `ARCHITECTURE.md`, `DEVELOPMENT_ROADMAP.md`, `CHANGELOG.md`, а также `PROJECT_SPEC.md` и `AI_RULES.md`.
- `.gitignore` и `.gitattributes` для проекта Godot.
- Собственный Git-репозиторий проекта (ветка `main`).

### Удалено
- Прототипный скелет прошлого шага (капсула-игрок, `scripts/player.gd`, `scenes/main.tscn`) — заменён чистой стартовой сценой этапа 0.
