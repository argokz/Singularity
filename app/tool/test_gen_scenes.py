import re
import unittest

from PIL import Image

import gen_scenes as scenes


class GenScenesTest(unittest.TestCase):
    def test_banner_crop_keeps_center(self):
        img = Image.new('RGB', (2100, 900), 'black')
        img.paste((255, 0, 0), (1000, 400, 1100, 500))  # метка в центре
        out = scenes.fit_banner(img)
        self.assertEqual(out.size, scenes.SIZE)
        self.assertEqual(out.getpixel((480, 160)), (255, 0, 0))

        tall = scenes.fit_banner(Image.new('RGB', (1024, 1024)))
        self.assertEqual(tall.size, scenes.SIZE)

    def test_banner_drops_white_frame(self):
        # плейтест: scene_rival пришла с белыми полосами по 6–7 px слева и справа
        img = Image.new('RGB', (2100, 900), 'white')
        img.paste((20, 30, 40), (8, 0, 2092, 900))
        out = scenes.fit_banner(img)
        self.assertEqual(out.size, scenes.SIZE)
        for x in (0, 1, out.size[0] - 2, out.size[0] - 1):
            self.assertLess(sum(out.getpixel((x, 160))), 300, x)

    def test_light_scene_is_not_trimmed(self):
        img = Image.new('RGB', (960, 320), (250, 250, 250))
        img.paste((10, 10, 10), (0, 100, 1, 101))  # одна тёмная точка в крайнем столбце
        self.assertEqual(scenes.trim_margins(img).size, (960, 320))
        self.assertEqual(scenes.trim_margins(Image.new('RGB', (960, 320), 'white')).size, (960, 320))

    def test_shipped_scenes_have_no_white_frame(self):
        for path in sorted(scenes.SCENES.glob('scene_*.webp')):
            img = Image.open(path).convert('L')
            w, h = img.size
            for x in (0, w - 1):
                col = [img.getpixel((x, y)) for y in range(h)]
                self.assertLess(min(col), 240, f'{path.name}: белая полоса в столбце {x}')
            for y in (0, h - 1):
                row = [img.getpixel((x, y)) for x in range(w)]
                self.assertLess(min(row), 240, f'{path.name}: белая полоса в строке {y}')

    def test_webp_is_small(self):
        img = Image.effect_noise(scenes.SIZE, 90).convert('RGB')
        data = scenes.encode_webp(img)
        self.assertEqual(data[:4], b'RIFF')
        self.assertLessEqual(len(data), scenes.MAX_BYTES)

    def test_prompts_cover_scene_keys(self):
        dart = (scenes.APP / 'lib' / 'content' / 'art_keys.dart').read_text(encoding='utf-8')
        block = dart[dart.index('const sceneArtKeys'):]
        block = block[:block.index('];')]
        keys = set(re.findall(r"'(scene_[a-z_]+)'", block))
        hand_drawn = {'scene_garage', 'scene_office', 'scene_datacenter', 'scene_singularity'}
        self.assertEqual(set(scenes.PROMPTS), keys - hand_drawn)
        for name, (ref, _) in scenes.PROMPTS.items():
            self.assertTrue((scenes.SCENES / ref).exists(), name)


if __name__ == '__main__':
    unittest.main()
