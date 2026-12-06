/// Ключи иллюстраций сцен событий. Должны совпадать с
/// `assets/art/manifest.json` и списком в `ART_PROMPTS.md`.
/// Рассказчик (Claude) выбирает картинку только из этого списка.
/// Сцены, для которых уже есть готовые иллюстрации (остальные — значки).
/// Для комикса итога цикла берём только их: панель без картинки выглядит пусто.
const scenesWithArt = <String>['scene_garage', 'scene_office', 'scene_datacenter', 'scene_singularity'];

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
