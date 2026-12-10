# Mine-a-Mountain-2-Script

Скрипт для Roblox **Mine a Mountain 2** (universe `10778268171`, place `116790130327036`).

> Статус: **v0.2**. ESP с настройкой имён/цены/веса/дохода, фильтр подсветки, телепорты, автофарм с учётом холода, движение, события и конфиг. Интерфейс — на WindUI (вендоренная копия, без внешних зависимостей от чужих релизов).

### Описание
Самостоятельный скрипт для игры Mine a Mountain 2, создаваемый вместе с ИИ.

## Возможности (v0.2)

- **ESP кристаллов** — отдельные тумблеры: имя, цена, вес, доход на плоту (`/s`), дистанция; размер текста, максимальная дистанция, фильтр по минимальной цене. Показывает только доступные кристаллы (не `Embedded`, не сломанные).
- **Подсветка** — выбор редкостей (мультивыбор), минимальная цена и диапазон веса «от–до», цвет по редкости.
- **Доход на плоту** — оценка `Value × BankRate / сумма стоимости кристаллов на плоту`; в Debug есть дамп `BaseCrystals` для проверки.
- **Телепорты** — Top 1–3 по цене, весу и цене за кг; Town, Trader, Plot, Uncommon Mine, Rare Mine, Highest Crystal; телепорт к кристаллу под курсором.
- **Автофарм** — выбор лучшего доступного кристалла по цене за кг, телепорт и удержание `E`; авто-продажа при заполнении рюкзака или серии неудач; блокировка проблемного шаблона на 60 секунд.
- **Учёт холода** — по умолчанию включён: цели выше `ColdLimit − margin` не выбираются, при замерзании скрипт уходит греться в Town.
- **Движение** — скорость, прыжок, бесконечный прыжок, noclip, полёт, защита от падения.
- **События** — авто-сбор сундуков и подарков.
- **Настройки** — смена клавиши меню, тема WindUI, конфиг `MaM2/config.json`.
- **Other** — FPS boost с настройкой лимита, выгрузка скрипта.
- **Debug** — тест `E`, дампы кристаллов, `BaseCrystals`, `BackpackCatalog`, ручная продажа, статистика.

## Запуск

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/Start.lua"))()
```

Тестовая сборка (грузится прямо из `Test/MaM2.lua`):

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/Start_Test.lua"))()
```

Открыть/закрыть окно — `RightControl` (меняется в Settings).

Требуется исполнитель с `HttpGet`, `loadstring`, `writefile`/`readfile` и `VirtualInputManager` (проверено на Xeno).

## Структура

| Путь | Назначение |
|---|---|
| `MaM2 v0.2.lua` | Текущий релиз монолитом. |
| `Start.lua` | Загрузчик последнего релиза. |
| `Start_Test.lua` | Загрузчик тестовой сборки из `Test/`. |
| `Test/MaM2.lua` | Рабочая копия: здесь ведутся все правки. |
| `Test/tools/build.ps1` | Проверка синтаксиса и сборка `MaM2 vX.Y.lua` из `Test/MaM2.lua`. |
| `Old Versions/` | Прошлые релизы. |
| `lib/WindUI.lua` | WindUI 1.6.53 (MIT), локальная копия. |
| `lib/icons/Main.lua` | Модуль иконок: только pack `lucide`. |
| `lib/icons/lucide.lua` | Набор иконок lucide. |
| `lib/NOTICE.md` | Происхождение и лицензии сторонних библиотек. |
| `LICENSE` | Apache License 2.0. |

## Разработка

1. Правки — в `Test/MaM2.lua`; версия в шапке файла (`v0.2`).
2. Сборка: `pwsh -File Test/tools/build.ps1` (проверит синтаксис Luau и создаст `MaM2 vX.Y.lua`).
3. Для теста без релиза — `Start_Test.lua` (кеш-бастер `?t=` в URL).
4. Коммит и пуш в `main`.

## Ссылки

* [Telegram](https://t.me/ske1tx)
* [Discord](https://discord.gg/Pz9JgYeGrq)
* [Playground.ru](https://users.playground.ru/6561365/)

## Лицензия
Apache License 2.0 — см. [LICENSE](LICENSE). Сторонние библиотеки — по своим лицензиям, см. [lib/NOTICE.md](lib/NOTICE.md).
