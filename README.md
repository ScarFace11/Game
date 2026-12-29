# Railway Evolution

3D-игра о развитии локомотива: управляйте поездом, проходите маршруты, собирайте ресурсы, выполняйте испытания и модернизируйте паровоз до современного дизельного локомотива.

- **Движок:** Godot 4.8 Stable, GDScript, Forward+
- **Платформа:** Windows PC
- **Статус:** Этап 0 — подготовка проекта (игровых механик пока нет)

## Требования

- Windows 10/11
- Godot 4.8 Stable: `C:\Users\user\Desktop\AI_Project\tools\godot\Godot_v4.8-stable_win64.exe`
- Git (опционально, для работы с репозиторием)

## Запуск

**Через редактор Godot:**
1. Откройте Godot.
2. Нажмите «Импорт» и укажите `C:\Users\user\Desktop\AI_Project\game\project.godot`.
3. Нажмите F5 (или кнопку ▶ «Запустить проект»).

**Из командной строки (PowerShell), из папки проекта:**

```powershell
# Запуск игры
& 'C:\Users\user\Desktop\AI_Project\tools\godot\Godot_v4.8-stable_win64.exe' --path 'C:\Users\user\Desktop\AI_Project\game'

# Проверка импорта и запуска без окна
& 'C:\Users\user\Desktop\AI_Project\tools\godot\Godot_v4.8-stable_win64_console.exe' --headless --path . --import
& 'C:\Users\user\Desktop\AI_Project\tools\godot\Godot_v4.8-stable_win64_console.exe' --headless --path . --quit-after 30
```

**Что вы должны увидеть сейчас:** окно 1280×720 с небом и источником света; камера направлена в пустое пространство. Это ожидаемо — стартовая сцена этапа 0 содержит только окружение, свет и камеру.

## Управление

На этапе 0 управление не реализовано. Планируемая раскладка по ТЗ: W — мощность, S — торможение, A/D — стрелки, мышь — камера, колесо — приближение, E — взаимодействие, ESC — пауза. Клавиши будут настраиваемыми.

## Структура проекта

```
game/
├── project.godot            настройки проекта
├── scenes/                  сцены Godot (Main.tscn)
├── scripts/                 GDScript-скрипты (пока пусто)
├── resources/               Resource-конфигурации (пока пусто)
├── assets/                  модели, текстуры, звуки (пока пусто)
├── PROJECT_SPEC.md          техническое задание
├── AI_RULES.md              правила разработки
├── ARCHITECTURE.md          архитектура и системы
├── DEVELOPMENT_ROADMAP.md   этапы разработки и критерии готовности
├── CHANGELOG.md             история изменений
└── README.md                этот файл
```

## Документация

- [PROJECT_SPEC.md](PROJECT_SPEC.md) — концепция и требования
- [ARCHITECTURE.md](ARCHITECTURE.md) — архитектура, системы и их взаимодействие
- [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md) — план этапов и критерии проверки
- [CHANGELOG.md](CHANGELOG.md) — история изменений
- [AI_RULES.md](AI_RULES.md) — правила ведения разработки

## Git

Проект — отдельный Git-репозиторий с веткой `main`. Удалённый репозиторий GitHub пока не подключён.

```powershell
git status
git log --oneline
```
