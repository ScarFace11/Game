# Changelog

Все значимые изменения проекта Railway Evolution фиксируются в этом файле.

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/),
версии — по [Semantic Versioning](https://semver.org/lang/ru/).

## [Unreleased]

## [0.2.0] — 2026-12-29

### Добавлено
- Этап 1: тестовый паровоз `scenes/Train.tscn` из примитивов (рама, котёл, бандажи, сухопарник, труба, кабина с окнами, дымовая коробка, фонарь, буферы, 6 колёс с кривошипами). Отдельные узлы, модель в узле `Model`.
- `TrainController.gd`: движение вдоль `Curve3D`/`Path3D` в `_physics_process()` — мощность, торможение, линейное и квадратичное сопротивление, ограничение скорости; все параметры настраиваются.
- `TrainVisuals.gd`: вращение колёс пропорционально скорости.
- `TestTrack.tscn` + `TestTrack.gd`: прямой участок 1000 м — две рельсы, шпалы (`MultiMesh`), балласт, земля; колея 1,435 м.
- `TrainCamera.tscn` + `TrainCamera.gd`: камера от третьего лица — плавное следование, вращение мышью, приближение колесом, ограничения угла и дистанции.
- `Hud.tscn` + `Hud.gd`: тёмная полупрозрачная панель — скорость, мощность, состояние тормоза.
- Действия ввода `train_power` (W) и `train_brake` (S) в Input Map.
- `tests/stage1_check.gd`: headless-автопроверка разгона, торможения, ограничения скорости, нахождения на рельсах, колёс, камеры и HUD.
- `DEVELOPMENT_ROADMAP.md`: этап 1 переформулирован под первого локомотива, последующие этапы перенумерованы (2–12).

### Изменено
- `scenes/Main.tscn` собирает прототип: окружение, свет, `TestTrack`, `Train`, `TrainCamera`, `HUD`.
- `ARCHITECTURE.md`, `README.md` обновлены под этап 1.
- Версия проекта — 0.2.0.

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
