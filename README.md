# Mine-a-Mountain-2-Script

Скрипт для Roblox **Mine a Mountain 2** (universe `10778268171`, place `116790130327036`).

> Статус: **v0.1 (dev)**. Базовая версия: ESP кристаллов, авто-добыча, авто-продажа, конфиг и отладочная вкладка. Дальше — пауки, события, телепорты.

### Описание
Самостоятельный скрипт для игры Mine a Mountain 2, создаваемый вместе с ИИ. Интерфейс — на WindUI (вендоренная копия, без внешних зависимостей от чужих релизов).

## Возможности (v0.1)

- **ESP кристаллов** — имя, редкость, цена, вес, цена за кг и дистанция; цвет по редкости, опциональная подсветка. Показывает только доступные кристаллы (не `Embedded`, не сломанные).
- **Авто-добыча** — выбирает лучший доступный кристалл по цене за кг, телепортируется и держит `E` через `VirtualInputManager`; при неудаче блокирует шаблон на 60 секунд.
- **Авто-продажа** — при заполнении рюкзака (`BackpackFull`) или после серии неудач телепортируется к торговцу и вызывает `SellCrystals:InvokeServer("sell")`.
- **Конфиг** — `MaM2/config.json` (настройки ESP и воркера сохраняются между запусками).
- **Debug-вкладка** — тест `E`, дамп списка кристаллов и `BackpackCatalog`, ручная продажа, статистика.

## Запуск

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/Start.lua"))()
```

Либо выполните `Start.lua` напрямую. Открыть/закрыть окно — `RightControl`.

Требуется исполнитель с `HttpGet`, `loadstring`, `writefile`/`readfile` и `VirtualInputManager` (проверено на Xeno).

## Структура

| Путь | Назначение |
|---|---|
| `MaM2 v0.1.lua` | Текущий релиз монолитом. |
| `Start.lua` | Загрузчик последнего релиза. |
| `lib/WindUI.lua` | WindUI 1.6.53 (MIT), локальная копия. URL берётся из этого репозитория. |
| `lib/icons/Main.lua` | Модуль иконок: только pack `lucide`. |
| `lib/icons/lucide.lua` | Набор иконок lucide. |
| `lib/NOTICE.md` | Происхождение и лицензии сторонних библиотек. |
| `Test/tools/build.ps1` | Нарезка монолита на фрагменты для модульной сборки. |
| `LICENSE` | Apache License 2.0. |

## Ссылки

* [Telegram](https://t.me/ske1tx)
* [Discord](https://discord.gg/Pz9JgYeGrq)
* [Playground.ru](https://users.playground.ru/6561365/)

## Лицензия
Apache License 2.0 — см. [LICENSE](LICENSE). Сторонние библиотеки — по своим лицензиям, см. [lib/NOTICE.md](lib/NOTICE.md).
