# Singularity Inc.

Мобильная стратегия-рогалик: вырасти свой ИИ из гаража, собери агентов и захвати мир.
Смерть навсегда, живой мир, реальные новости в пародийном виде, рассказчик — Claude.

- `lib/core/` — симуляция на чистом Dart (без UI), тесты: `flutter test`
- `tool/balance_bot.dart` — бот для настройки баланса: `dart run tool/balance_bot.dart 500`
- `tool/smoke_server.dart` — проверка связи с сервером
- `assets/brand/` — логотип (генерируется `python3 tool/brand/gen_logo.py`), лист бренда `brand_sheet.html`

Сервер-рассказчик — в `../server`.
