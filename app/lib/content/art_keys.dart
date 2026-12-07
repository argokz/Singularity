/// Ключи иллюстраций сцен событий: файлы `assets/art/scenes/<ключ>.webp`,
/// подсказки для рисования — в `tool/gen_scenes.py`.
/// Рассказчик (Claude) выбирает картинку только из этого списка.
const sceneArtKeys = <String>[
  'scene_generic',
  'scene_garage',
  'scene_office',
  'scene_datacenter',
  'scene_city_night',
  'scene_press',
  'scene_government',
  'scene_investor',
  'scene_lab',
  'scene_social_media',
  'scene_hacker_den',
  'scene_rival',
  'scene_protest',
  'scene_market',
  'scene_space',
  'scene_world_map',
  'scene_family',
  'scene_school',
  'scene_server_room_alarm',
  'scene_singularity',
];

/// Сцены, для которых есть готовые иллюстрации (assets/art/scenes/<ключ>.webp).
/// Комикс итога цикла берёт ключи только отсюда: кадр без картинки выглядит
/// пусто. Теперь нарисованы все сцены (tool/gen_scenes.py), а
/// test/scene_art_test.dart следит, чтобы так и оставалось.
const scenesWithArt = sceneArtKeys;
