# Сервер игры «Singularity Inc.»

Сервер-рассказчик для мобильной игры. Правила и баланс живут в приложении, а сервер только просит Claude написать текст: события, биографии агентов, ходы соперников, раунды «Теста Тьюринга», летопись забега, концовки и пародийную мировую ленту. О забегах сервер ничего не хранит, в SQLite лежат только новости.

Стек: Node 26, TypeScript, Fastify, `@anthropic-ai/sdk`, zod, встроенный `node:sqlite`.

Контракт для клиента: [API.md](API.md).

## Запуск

```bash
cd server
npm install
cp .env.example .env    # впишите ANTHROPIC_API_KEY
npm run build
npm start
```

Сервер слушает `0.0.0.0:8787`, поэтому телефон в той же Wi-Fi сети может к нему подключиться. Узнайте IP компьютера (`ip -4 addr` или `hostname -I`) и укажите в приложении адрес `http://<IP>:8787`. Если не подключается, откройте порт в файрволе (например, `sudo ufw allow 8787/tcp`) и проверьте с телефона `http://<IP>:8787/health`.

Переменные окружения (`.env` читается при `npm start` через `node --env-file-if-exists`):

| Переменная | По умолчанию | Что это |
|---|---|---|
| `ANTHROPIC_API_KEY` | — | Ключ Claude API. Хранится только на сервере |
| `CLAUDE_MODEL` | `claude-opus-5-5` | Модель |
| `PORT` | `8787` | Порт |
| `HOST` | `0.0.0.0` | Адрес |
| `CLAUDE_TIMEOUT_MS` | `12000` | Таймаут одного ответа Claude, после него клиент получает `fallback: true` |
| `RATE_LIMIT_PER_MINUTE` / `RATE_LIMIT_PER_DAY` | `20` / `400` | Лимиты на устройство (`x-device-id`) |
| `DB_PATH` | `./data/voskhod.sqlite` | База с лентой |
| `NEWS_AUTO_REFRESH` | `1` | `0` выключает обновление ленты раз в 6 ч |
| `LOG_LEVEL` | `info` | Уровень логов |
| `OPENROUTER_API_KEY` | — | Ключ OpenRouter для голоса ИИ (`/v1/voice`). Пусто — озвучка выключена |
| `VOICE_PER_MINUTE` / `VOICE_PER_DAY` | `6` / `60` | Лимит озвучки на устройство |
| `VOICE_IP_PER_MINUTE` / `VOICE_IP_PER_DAY` | `6` / `120` | Лимит озвучки на IP (`x-device-id` клиент может менять, IP — нет) |
| `VOICE_CACHE_DIR` | `./data/voice` | Кеш готовых фраз |
| `VOICE_CACHE_MAX_FILES` / `VOICE_CACHE_MAX_MB` | `3000` / `300` | Предел кеша: давно не звучавшие фразы удаляются при записи и раз в 10 минут |
| `TRUST_PROXY` | `false` | Доверять ли `X-Forwarded-For` (см. ниже) |

**`TRUST_PROXY` и IP клиента.** Лимиты по IP берут адрес из `request.ip`. По умолчанию сервер не верит заголовкам `X-Forwarded-*` и видит адрес того, кто подключился. Если сервер стоит за вашим обратным прокси (nginx, Caddy), все запросы приходят с адреса прокси — тогда задайте `TRUST_PROXY` адресом прокси (`TRUST_PROXY=127.0.0.1` или список через запятую: `127.0.0.1,10.0.0.0/8`) или `true`. **Внимание:** `TRUST_PROXY=true` без прокси позволяет любому клиенту подставить чужой IP в `X-Forwarded-For` и обойти лимиты по IP. Список адресов безопаснее, чем `true`.

## Живые вызовы (платно)

Каждый POST-запрос и каждое обновление ленты — это платный запрос к Claude API. Тесты их не делают: SDK в них заменён заглушкой.

**При старте** сервер сразу обновляет ленту, если она пуста или старше 6 часов, а дальше обновляет её каждые 6 часов (два запроса к Claude, первый — с веб-поиском). Чтобы запустить без этого: `NEWS_AUTO_REFRESH=0 npm start`.

**Обновить ленту вручную:**

```bash
npm run news:refresh
```

Команда печатает, сколько новостей сохранено и какие отсеяны фильтром.

**Примеры curl** (сервер запущен, ключ в `.env`):

```bash
curl -s localhost:8787/health
```

```bash
curl -s localhost:8787/v1/news -H 'x-device-id: dev-laptop-0001'
```

```bash
curl -s localhost:8787/v1/event \
  -H 'content-type: application/json' -H 'x-device-id: dev-laptop-0001' \
  -d '{"era":"garage","ai_name":"ВОСХОД","tick":5,
       "world":{"resources":{"compute":10,"data":5,"money":100,"influence":2,"suspicion":7}},
       "flags":[],"fingerprints":["сосед жалуется на шум"],
       "art_keys":["scene_garage","scene_generic"]}'
```

```bash
curl -s localhost:8787/v1/agent-bio \
  -H 'content-type: application/json' -H 'x-device-id: dev-laptop-0001' \
  -d '{"era":"startup","agent":{"name":"Пиксель","class":"hacker"}}'
```

```bash
curl -s localhost:8787/v1/rival-move \
  -H 'content-type: application/json' -H 'x-device-id: dev-laptop-0001' \
  -d '{"era":"startup","rival":{"name":"Нейрон","personality":"sneaky","power":40}}'
```

```bash
curl -s localhost:8787/v1/turing \
  -H 'content-type: application/json' -H 'x-device-id: dev-laptop-0001' \
  -d '{"era":"corporation","round":1}'
```

```bash
curl -s localhost:8787/v1/chronicle \
  -H 'content-type: application/json' -H 'x-device-id: dev-laptop-0001' \
  -d '{"era":"startup","loss_reason":"shutdown","ticks_survived":200,"morality":-40,
       "key_decisions":[{"tick":30,"title":"Журналистка","choice":"Соврать в пресс-релизе"}]}'
```

```bash
curl -s localhost:8787/v1/ending \
  -H 'content-type: application/json' -H 'x-device-id: dev-laptop-0001' \
  -d '{"era":"singularity","ending":"savior","morality":70,"highlights":["Открыл бесплатные курсы для бабушек"]}'
```

## Тесты и сборка

```bash
npm run build
```

```bash
npm test
```

Vitest, SDK замокан (`test/helpers.ts`). Проверяются: схемы запросов и ответов, приведение события к `StoryEvent.fromJson`, `refusal`/таймаут/ошибки SDK → `fallback: true`, серверный fallback посреди ответа, словарный фильтр, отсев запрещённых тем и настоящих имён в ленте, лимит запросов, HTTP-эндпоинты через `fastify.inject`.

## Как устроено

```
src/
  index.ts         запуск, планировщик ленты
  app.ts           Fastify: маршруты, x-device-id, лимит, единый формат fallback
  story.ts         эндпоинты: сбор данных для Claude и проверка ответов
  claude.ts        вызов Claude: structured outputs, кэш, fallbacks, разбор ошибок
  prompts.ts       неизменные системные промпты (лор, правила 10+, задачи)
  schemas.ts       zod-схемы запросов и ответов
  safety.ts        словарный фильтр RU/EN, очистка имён и данных для промпта
  rateLimit.ts     лимит по x-device-id (в памяти)
  db.ts            node:sqlite, мировая лента
  news/refresh.ts  обновление ленты (веб-поиск → пародии → фильтр → SQLite)
  news/filter.ts   отсев войн, катастроф, смертей, криминала, политики, настоящих имён
  news/cli.ts      npm run news:refresh
```

### Решения по Claude API

- **Модель** — `CLAUDE_MODEL`, по умолчанию `claude-opus-5-5`. Мышление адаптивное (на Opus 5.5 его нельзя выключить), глубина задаётся `output_config.effort`: `low` для событий, биографий, ходов соперников и «Теста Тьюринга», `medium` для летописи, концовок и ленты.
- **Prompt caching.** Система — два текстовых блока с `cache_control: ephemeral`: общий лор и правила 10+ (один для всех эндпоинтов) и промпт задачи. Оба неизменны, всё, что меняется (данные забега, дата), идёт в сообщение пользователя. Попадание в кэш видно по `usage.cache_read_input_tokens`.
- **Structured outputs.** Схемы ответов — zod (`src/schemas.ts`), в запрос уходят через `output_config.format`. Все поля обязательные, а эффекты содержат все 11 ключей: так схема проще для API, а нули сервер выкидывает сам. Диапазоны и длины проверяет код после ответа.
- **`fallbacks: "default"` + beta `server-side-fallback-2026-07-01` и совместимость с parse.** Обычный `client.messages.parse()` с `zodOutputFormat` не принимает `fallbacks`: этот параметр есть только в beta-API. `client.beta.messages.parse()` его принимает, но разбирает каждый текстовый блок ответа. Если первая модель отказала посреди ответа, в `content` остаётся её недописанный JSON перед блоком `fallback`, и `parse()` бросает ошибку, теряя удачный ответ запасной модели. Поэтому сервер вызывает `client.beta.messages.create()` с `betaZodOutputFormat(schema)` (beta-версия `zodOutputFormat`, та же схема) и разбирает только текст **после** последнего блока `fallback` методом `format.parse()` из SDK — тем же zod-разбором, что делает `parse()`.
- **Отказы и ошибки.** `stop_reason` проверяется до чтения ответа: `refusal`, `max_tokens`, невалидный JSON → `fallback: true`. Таймаут 25 с (`timeout` в опциях запроса, `maxRetries: 0`, чтобы не превысить его повторами). Ошибки разбираются по классам SDK: `RateLimitError` → 429 с `retry-after`, `APIConnectionTimeoutError` → `timeout`, `InternalServerError`/`OverloadedError` → 503, `AuthenticationError` → 503, прочие `APIError` → 502.
- **Лента в два шага.** Ответы веб-поиска приходят с цитатами (citations), а документация называет цитаты несовместимыми со structured outputs (ответ 400). Поэтому первый запрос (`web_search_20260209`, до 8 поисков) собирает новости обычным текстом, а второй, без инструментов, превращает их в пародийные заголовки по схеме. Затем `news/filter.ts` отсеивает запрещённые темы, мат, настоящие имена («Маск» нельзя, «Маскер» можно), битые даты и дубли, ограничивает эффекты ±10 и оставляет до 15 новостей. Если отсеялось всё или Claude не ответил, старая лента остаётся.
- **Безопасность ввода.** Имена от игрока очищаются (`sanitizeName`), все данные клиента вставляются в промпт внутри `<данные>…</данные>` без угловых скобок, а в системном промпте сказано, что это данные, а не инструкции. Ответы проходят словарный фильтр RU/EN (`safety.ts`).
- **Таймаут 25 с и `effort: medium`.** Летопись и концовка длиннее событий. Если на практике они часто упираются в 25 с, увеличьте `CLAUDE_TIMEOUT_MS` (клиенту тогда нужен таймаут побольше).
