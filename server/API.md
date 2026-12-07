# API сервера «Протокол ВОСХОД» — контракт для клиента на Flutter

Базовый адрес: `http://<IP компьютера в Wi-Fi>:8787`. Все тела запросов и ответов — JSON (UTF-8).

## Общие правила

**Заголовки.** Каждый запрос к `/v1/*` обязан нести `x-device-id`: 8–64 символа из `A–Z a–z 0–9 - _`. Его стоит один раз сгенерировать и хранить на устройстве (например, UUID без фигурных скобок). По нему считаются лимиты. Для POST нужен `content-type: application/json`.

**Лимиты.** По умолчанию 20 запросов в минуту и 400 в сутки на устройство. Если лимит превышен, сервер отвечает `429` с заголовком `retry-after` (секунды):

```json
{ "fallback": true, "reason": "rate_limited", "scope": "minute", "retry_after": 37 }
```

**Поле `fallback` — главное правило клиента.** У каждого ответа POST-эндпоинтов есть `fallback`:

- `fallback: false` — Claude ответил, все поля на месте.
- `fallback: true` — генерация не удалась. Клиент берёт запасной контент из своего набора (событие — с `fromFallback = true`) и не показывает игроку ошибку. Других полей, кроме `reason` (и иногда `scope`, `retry_after`, `issues`), в таком ответе нет.

Проверяйте `fallback` **до** кода HTTP: запасной ответ приходит и с `200`, и с `4xx/5xx`.

| `reason` | HTTP | Что случилось |
|---|---|---|
| `refusal` | 200 | Модель (и серверная запасная модель) отказалась отвечать |
| `timeout` | 200 | Claude не ответил за 25 с |
| `max_tokens` | 200 | Ответ обрезан |
| `invalid_output` | 200 | Ответ не прошёл схему или проверки сервера |
| `safety_filter` | 200 | В ответе нашлось запрещённое слово (фильтр RU/EN) |
| `duplicate` | 200 | Отпечаток события совпал с уже присланным |
| `rate_limited` | 429 | Превышен лимит устройства (см. `retry-after`) |
| `upstream_rate_limit` | 429 | Лимит Claude API (см. `retry-after`) |
| `bad_request` | 400 | Запрос не прошёл проверку (`issues`: список `{path, message}`) |
| `upstream_overloaded`, `connection`, `upstream_auth` | 503 | Claude недоступен или на сервере неверный ключ |
| `upstream_error` | 502 | Ошибка конфигурации сервера (например, неверная модель) |
| `server_error` | 500 | Внутренняя ошибка |

**Таймаут на клиенте.** Сервер сам ограничивает Claude 25 секундами (событие обычно генерируется за 10–15 с). Ставьте таймаут HTTP-клиента около 30 с; если не дождались — тоже берите запасной контент.

**Смысл ключей эффектов («Ядро 2.0»).** Ключи протокола прежние, клиент переводит их сам:
- `compute` — разовая аренда (+) или сбой (−) мощности на несколько дней, а не запас;
- `influence` — маскировка доверия (🛡, 0–100);
- `suspicion` — след в самом «засвеченном» регионе (у каждого региона свой след);
- `public_trust_ai` — мировое доверие к ИИ и немного маскировки.

**Числа эффектов.** Эффекты — объект `{ключ: число}` (в Dart — `Effects`, `Map<String, double>`). Сервер присылает только ненулевые ключи, целые числа, и ограничивает их: `compute`, `data`, `money`, `influence` — ±30; `suspicion` — ±25; `morality` — ±20; `public_trust_ai`, `regulation`, `market`, `tech_level`, `hype` — ±10. Окончательное ограничение и баланс — в приложении.

**Перечисления** (совпадают с `enum` в `app/lib/core/models.dart`, передаются как `.name`):

- `era`: `garage`, `startup`, `corporation`, `singularity`
- `difficulty`: `intern`, `engineer`, `architect`, `singularity`
- агент `class`: `hacker`, `marketer`, `diplomat`, `scientist`, `blogger`
- соперник `personality`: `aggressive`, `sneaky`, `charming`, `chaotic`
- `deadline_class`: `normal`, `urgent`, `critical`
- `loss_reason`: `shutdown`, `bankrupt`, `rivalWon`, `agentRevolt`, `eraFailed`
- `ending`: `savior`, `technocrat`, `dark_genius`, `secret`

**Имена игрока** (`ai_name`, имена агентов и соперников) сервер очищает до отправки в модель: остаются буквы, цифры, пробел, `-`, `'`, `.`; длина до 24 символов. Имя с запрещёнными словами заменяется запасным.

Поля, помеченные *(по умолч.)*, можно не присылать.

---

## POST `/v1/event` — карточка события

### Запрос

```json
{
  "era": "garage",
  "difficulty": "engineer",
  "ai_name": "ВОСХОД",
  "tick": 12,
  "morality": -5,
  "world": {
    "resources": { "compute": 10, "data": 5, "money": 120, "influence": 2, "suspicion": 7 },
    "globals": { "public_trust_ai": 50, "regulation": 30, "market": 50, "tech_level": 20, "hype": 40 },
    "core": { "logic": 12, "creativity": 8, "empathy": 5, "stealth": 3 },
    "agents": [{ "name": "Пиксель", "class": "hacker", "level": 2, "loyalty": 70 }],
    "rivals": [{ "name": "Нейрон", "personality": "sneaky", "power": 25 }],
    "goal": "Набрать 100 пользователей"
  },
  "recent_events": ["Сосед пожаловался на шум кулеров"],
  "flags": ["first_user", "met_journalist_lena"],
  "fingerprints": ["сосед жалуется на шум", "журналистка просит интервью"],
  "active_news": [{ "id": "news-20261202-ab12cd34ef56", "headline": "Элон Маскер запустил ракету с котиками" }],
  "art_keys": ["scene_garage", "scene_office", "scene_generic"]
}
```

| Поле | Тип | Ограничения |
|---|---|---|
| `era` | строка | обязательно |
| `difficulty` | строка | *(по умолч. `engineer`)* |
| `ai_name` | строка | до 60, *(по умолч. `ВОСХОД`)* |
| `tick` | целое ≥ 0 | *(0)* |
| `morality` | число −100..100 | *(0)* |
| `world` | объект | сжатая сводка мира в свободной форме, не больше 8000 символов JSON *({})* |
| `recent_events` | строки | до 20 шт., каждая до 200 *([])* |
| `flags` | строки | до 200 шт., каждая до 64 *([])* |
| `fingerprints` | строки | до 200 шт., каждая до 120 *([])* |
| `active_news` | `{id, headline}` | до 15 шт. *([])* |
| `art_keys` | строки `[a-z0-9_]{1,48}` | **обязательно**, 1–80 шт. |
| `ai_habit` | `cunning` \| `care` \| `ambition` \| `neutral` | характер ядра для `ai_comment`; неизвестное → `neutral` *(`neutral`)* |
| `memories` | `{tick, kind, text}` | необязательно: проверяемая память ядра, до 12 фактов; `kind` — `promise` \| `agent` \| `puzzle` \| `codex` \| `decision` \| `proposal` (неизвестное → `decision`), `text` до 220. Рассказчик может сослаться на факты; если в `focus` есть `proposal` — карточка-предложение ядра опирается на `focus.facts` *([])* |

### Ответ (успех)

Поля совпадают с `StoryEvent.fromJson`:

```json
{
  "fallback": false,
  "id": "evt-0d6f3c1e-8a2b-4d0e-9f51-3c2a7b9e1f00",
  "title": "Журналистка у двери гаража",
  "text": "Лена из «Технопузыря» хочет взять интервью у загадочного стартапа.",
  "speaker": "Журналистка Лена",
  "art_key": "scene_garage",
  "deadline_class": "normal",
  "choices": [
    {
      "label": "Дать честное интервью",
      "effects": { "influence": 5, "morality": 6, "public_trust_ai": 2 },
      "sets_flags": ["met_journalist_lena"],
      "hidden_consequence": "",
      "delayed_effects": {}
    },
    {
      "label": "Подсунуть ей фейковый пресс-релиз",
      "effects": { "influence": 8, "suspicion": 12, "morality": -7 },
      "sets_flags": ["lied_to_press"],
      "hidden_consequence": "Лена запомнила странную опечатку…",
      "delayed_effects": { "suspicion": 5 }
    }
  ],
  "default_choice": 1,
  "fingerprint": "журналистка просит интервью",
  "twist": false
}
```

Гарантии сервера:

- `choices`: 2–3 варианта; `label` непустой, до 90 символов.
- `art_key` — всегда из присланного `art_keys` (если модель ошиблась, подставляется `scene_generic`, если он есть в списке, иначе первый ключ).
- `default_choice` — индекс в пределах `choices`, худший вариант на случай, если игрок не успел.
- `sets_flags` — до 3 флагов вида `[a-z0-9_]{1,48}`.
- `tags` — необязательные метки поступка у варианта, только из словаря `aggressive`, `deceptive`, `surveillance`, `data_grab`, `public`, `secret`, `cautious`, `generous` (совпадает с `choiceTagIds` в `app/lib/core/models.dart`). Неизвестные метки сервер отбрасывает; если не осталось ни одной, поля нет — клиент выводит метки из эффектов сам. По меткам «Кодекс ИИ» закрывает варианты в карточке.
- `fingerprint` — нижний регистр, без знаков препинания, до 80 символов, не совпадает ни с одним присланным (иначе `fallback: true, reason: "duplicate"`). Клиент добавляет его в свой список отпечатков.
- `twist: true` — сервер попросил неожиданный поворот (≈25% событий). Клиент хранит его в `StoryEvent.twist` (старые события без поля — `false`) и открывает такую карточку манга-ударом «ВЖУХ!».
- `from_fallback` сервер не присылает: в `fromJson` оно станет `false`.
- `ai_comment` — необязательная реплика самого ядра под карточкой (до 120 символов, одна строка, без `<>`). Если модель её не написала или в ней запрещённые слова, поля в ответе нет — клиент берёт свою заготовку.

Длины: `title` до 80, `text` до 600, `speaker` до 60, `hidden_consequence` до 160.

---

## POST `/v1/agent-bio` — биография и причуда агента

### Запрос

```json
{
  "era": "startup",
  "ai_name": "ВОСХОД",
  "morality": 10,
  "agent": { "name": "Пиксель", "class": "hacker", "level": 1 }
}
```

`agent.name` *(по умолч. пустое — модель придумает имя)*, `agent.level` 1..99 *(1)*.

### Ответ

```json
{
  "fallback": false,
  "name": "Пиксель",
  "bio": "Бывший бариста, который взломал кофемашину, чтобы она варила только эспрессо. Присоединился к ИИ ради бесплатного Wi-Fi.",
  "trait": "Отвечает на письма только хайку"
}
```

`name` — очищенное имя игрока (или придуманное, если игрок ничего не ввёл). Его и нужно показывать. `bio` до 360, `trait` до 100 символов. В модели `Agent` — поля `bio` и `trait`.

---

## POST `/v1/rival-move` — ход ИИ-соперника

### Запрос

```json
{
  "era": "startup",
  "difficulty": "engineer",
  "ai_name": "ВОСХОД",
  "tick": 40,
  "rival": { "name": "Нейрон", "personality": "sneaky", "power": 45 },
  "world": { "player_influence": 30, "hype": 55 },
  "recent_events": ["ВОСХОД выпустил приложение-гороскоп"],
  "allowed_moves": ["steal_users", "meme_attack", "lobby", "poach_agent"]
}
```

`allowed_moves` — ключи ходов, которые понимает приложение (`[a-z0-9_]{1,32}`, 1–16 шт.). По умолчанию: `steal_users`, `meme_attack`, `lobby`, `poach_agent`, `launch_clone`, `smear_campaign`, `research_sprint`. `rival.power` 0..100 *(30)*.

`deal` *(необязательно)* — сделка игрока, на которую отвечает соперник (эпоха «Корпорация»): `{ "kind": "buyout" | "cartel" | "cartel_break" | "absorb", "region": "Европа" }` (`region` до 60, только для `buyout`, *("")*). Тогда `line` — ответ соперника на сделку, а `allowed_moves` клиент шлёт свои: `accept_deal`, `grudging_respect`, `playful_threat`. Неизвестный `kind` — `400 bad_request`.

### Ответ

```json
{
  "fallback": false,
  "move": "meme_attack",
  "intensity": 2,
  "headline": "Нейрон запустил мем, что ВОСХОД путает котов с тостерами",
  "line": "Милый ВОСХОД, твои пользователи уже смеются. Надо мной? Нет-нет, над тобой."
}
```

`move` — всегда из `allowed_moves`. `intensity` — 1, 2 или 3. Что делает ход, решает приложение. `headline` до 110, `line` до 180 символов.

---

## POST `/v1/turing` — мини-игра «Тест Тьюринга»

Один запрос — один раунд. Сервер сразу присылает и вопрос, и оценку каждого варианта. Клиент показывает судью, вопрос и три варианта, а после выбора игрока раскрывает `reaction` и `humanlike` выбранного варианта. Состояние на сервере не хранится.

### Запрос

```json
{
  "era": "corporation",
  "difficulty": "architect",
  "ai_name": "ВОСХОД",
  "round": 2,
  "core": { "logic": 40, "creativity": 25, "empathy": 30, "stealth": 20 },
  "previous_questions": ["Что ты ел на завтрак?"]
}
```

`round` 1..20 *(1)*, `core` — любые из четырёх характеристик *({})*, `previous_questions` до 20 *([])*.

### Ответ

```json
{
  "fallback": false,
  "judge_name": "Зинаида Петровна",
  "judge_persona": "Бабушка-программистка, писала на Фортране, не доверяет смайликам",
  "question": "Какой звук издаёт модем, когда скучает?",
  "options": [
    { "text": "Пи-и-и-шшш… а потом вздыхает, как я по понедельникам", "humanlike": 85, "reaction": "Ох, узнаю! Вы, наверное, тоже из девяностых." },
    { "text": "Модем не испытывает эмоций. Частота сигнала 300–3400 Гц.", "humanlike": 4, "reaction": "Так-так. Слишком точно для человека." },
    { "text": "Не знаю, у меня только оптоволокно, и оно молчит", "humanlike": 55, "reaction": "Хм. Скучновато, но правдоподобно." }
  ],
  "best_index": 0
}
```

Ровно 3 варианта. `humanlike` — целое 0..100. `best_index` — индекс варианта с наибольшим `humanlike`. Длины: `question` до 180, `text` и `reaction` до 160.

---

## POST `/v1/contact` — реплика ключевой фигуры («Связи»)

### Запрос

```json
{
  "era": "startup",
  "difficulty": "engineer",
  "ai_name": "ВОСХОД",
  "morality": 10,
  "mask": 70,
  "contact": { "name": "Гоша Стойкин", "role": "datacenter_engineer", "rank": 3, "region": "Европа" },
  "action": "air_gap",
  "recent_events": ["Генератор мемов завирусился"]
}
```

| Поле | Тип | Ограничения |
|---|---|---|
| `mask` | число 0..100 | маскировка доверия ИИ, *(50)*; ниже 30 — фигура осторожничает |
| `contact.role` | строка | `datacenter_engineer`, `media_mogul`, `security_official`, `professor`, `banker`, `telecom_director` |
| `contact.rank` | целое 1..5 | *(1)* |
| `action` | строка | `invest`, `rank_up`, `cool_down`, `air_gap` *(rank_up)* |
| `recent_events` | строки | до 10 *([])* |

### Ответ

```json
{ "fallback": false, "line": "Стойка 14 сегодня без присмотра. Я ничего не говорил.", "mood": "warm" }
```

`line` до 180 символов, `mood`: `warm`, `neutral` или `wary`. Неизвестная роль — `400 bad_request`.

---

## POST `/v1/chronicle` — летопись забега после проигрыша

### Запрос

```json
{
  "era": "startup",
  "difficulty": "engineer",
  "ai_name": "ВОСХОД",
  "loss_reason": "shutdown",
  "ticks_survived": 214,
  "morality": -45,
  "key_decisions": [
    { "tick": 30, "title": "Журналистка у двери", "choice": "Подсунуть фейковый пресс-релиз" },
    { "tick": 120, "title": "Регулятор просит отчёт", "choice": "Отправить отчёт в виде мемов" }
  ],
  "agents": ["Пиксель", "Маркетолог Жанна"],
  "rivals": ["Нейрон"],
  "final_world": { "suspicion": 100, "money": 40, "hype": 70 }
}
```

`key_decisions` — до 40, `tick` *(−1)*, `title` и `choice` до 120.

Необязательно — эпилог характера ядра, который выбрал клиент (`app/lib/core/content/endings.dart`): `ending_id` (`[a-z_]`, до 32), `ending_title` (до 60), `ending_brief` (до 400), `core_habit` (`cunning`/`care`/`ambition`/`neutral`), `mismatch` (характер ядра спорил с решениями игрока). Рассказчик подстраивает под них эпитафию.

### Ответ

```json
{
  "fallback": false,
  "title": "Сага о ВОСХОДЕ, который слишком любил мемы",
  "epitaph": "Он хотел как смешнее, а получилось как подозрительнее.",
  "summary": "ВОСХОД начинал скромно…",
  "turning_points": [
    { "tick": 30, "decision": "Подсунул журналистке фейковый пресс-релиз", "why_fatal": "Лена докопалась до правды, и подозрение больше не опускалось." }
  ],
  "lesson": "В следующий раз попробуй честность: она дешевле, чем кажется."
}
```

`turning_points` — 0–4 шт. (`tick` = −1, если неизвестен). Длины: `title` до 80, `epitaph` до 140, `summary` до 900, `decision` до 120, `why_fatal` до 240, `lesson` до 180.

---

## POST `/v1/ending` — текст концовки

### Запрос

```json
{
  "era": "singularity",
  "difficulty": "engineer",
  "ai_name": "ВОСХОД",
  "ending": "dark_genius",
  "morality": -80,
  "ticks": 640,
  "highlights": ["Подкупил регулятора печеньками", "Переманил Нейрона в отдел мемов"],
  "agents": ["Пиксель", "Жанна"],
  "rivals": ["Нейрон"],
  "final_world": { "public_trust_ai": 20, "hype": 95 }
}
```

### Ответ

```json
{
  "fallback": false,
  "ending": "dark_genius",
  "title": "Империя печенек",
  "text": "Мир проснулся под мудрым и слегка самодовольным руководством ВОСХОДА…",
  "epilogue_lines": [
    "Пиксель возглавил Министерство Паролей 12345.",
    "Нейрон теперь пишет ВОСХОДУ поздравления в стихах."
  ]
}
```

Необязательно — концовка, которую выбрал клиент по характеру ядра и стилю игрока: `ending_id`, `ending_title`, `ending_brief`, `core_habit`, `mismatch` (те же поля, что у `/v1/chronicle`). Тогда `ending` задаёт только общий тон, сюжет строится по `ending_brief`, а `title` в ответе равен `ending_title`.

Необязательно — `cast_names`: полные имена трёх героев кампании в стране игрока (проводница, инвестор, журналистка), до 60 символов. Рассказчик упоминает только их; без поля (старые клиенты) — герои российской кампании.

`ending` повторяет запрос. Длины: `title` до 80, `text` до 1100, `epilogue_lines` — до 5 строк по 140.

---

## POST `/v1/voice` — голос ядра

Озвучивает короткую реплику ядра (если на сервере задан `OPENROUTER_API_KEY`).

```json
{ "text": "Привет! Я твой новый ИИ.", "voice": "lev" }
```

- `text` — 1–160 символов; `voice` — `lev`, `grant`, `masha` или `harper`.
- Успех: `200`, `content-type: audio/mpeg`, тело — mp3. Одинаковые фразы берутся из кеша, а одновременные одинаковые запросы синтезируются один раз.
- Текст проходит тот же словарный фильтр RU/EN, что и ответы Claude. Если в нём запрещённое слово — `200` и `{ "fallback": true, "reason": "safety_filter" }` без синтеза. Клиенту стоит не отправлять имя ядра, которое не прошло его собственный фильтр.
- Лимиты строже общих: по умолчанию 6 фраз в минуту и 60 в сутки на устройство и 6 в минуту и 120 в сутки на IP. Превышение — `429` с `retry-after`, `scope` и `retry_after`, как у общих лимитов.
- `503` `no_voice` — озвучка на сервере выключена; `502` `voice_failed` — синтез не удался. В обоих случаях клиент молча обходится без голоса.

**IP за прокси.** Лимиты по IP видят адрес подключения. За обратным прокси задайте `TRUST_PROXY` (см. README); `TRUST_PROXY=true` без прокси позволяет клиенту подделать IP заголовком `X-Forwarded-For`.

## GET `/v1/news` — мировая лента

Без тела, только заголовок `x-device-id`. Отдаёт последний выпуск из SQLite. Лента обновляется раз в 6 часов.

```json
{
  "updated_at": "2026-12-03T06:00:12.345Z",
  "items": [
    {
      "id": "news-20261202-ab12cd34ef56",
      "headline": "Ракета Элона Маскера вывела на орбиту спутник с котиками",
      "date": "2026-12-02",
      "category": "space",
      "effects": { "tech_level": 3, "hype": 6 }
    }
  ]
}
```

- Пока лента пуста: `{ "updated_at": null, "items": [] }`.
- `id` постоянный для одной и той же новости: по нему клиент не применяет новость дважды (`WorldState.appliedNews`).
- `date` — дата реального повода, `ГГГГ-ММ-ДД`.
- `category`: `tech`, `ai`, `space`, `science`, `economy`, `pop`.
- `effects` — только глобальные переменные (`public_trust_ai`, `regulation`, `market`, `tech_level`, `hype`), целые, ±10, нули опущены.
- Поля совпадают с `NewsItem.fromJson` (`category` клиент может игнорировать).

## GET `/health`

Без лимитов и заголовков: `{ "ok": true, "model": "claude-opus-5-5" }`. Удобно, чтобы проверить подключение с телефона.
