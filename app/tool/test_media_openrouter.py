import base64
import io
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import media_openrouter as media


def delta(fragment):
    return b"data: " + json.dumps({
        "choices": [{"delta": {"audio": {"data": fragment}}}]
    }).encode()


class MediaExportTest(unittest.TestCase):
    def test_audio_stream_decodes_fragmented_payload(self):
        sample = b"ID3 waveform"
        encoded = base64.b64encode(sample).decode()
        self.assertEqual(media.decode_music([
            b": keepalive",
            delta(encoded[:3]),
            delta(encoded[3:]),
            b"data: [DONE]",
        ]), sample)
        with self.assertRaises(RuntimeError):
            media.decode_music([delta(encoded)])

    def test_video_reuses_job_and_downloads_from_api(self):
        with tempfile.TemporaryDirectory() as temp:
            destination = Path(temp) / "video"
            with (
                patch.object(media, "json_request", side_effect=[
                    {"status": "pending"}, {"status": "completed"},
                ]) as status,
                patch.object(media, "request", return_value=io.BytesIO(b"video")),
                patch.object(media.time, "sleep"),
            ):
                media.download_video(destination, {}, "fixture-key", "job-1")
            self.assertEqual(destination.read_bytes(), b"video")
            self.assertEqual([call.args[0] for call in status.call_args_list],
                             ["/videos/job-1", "/videos/job-1"])

    def test_stock_media_survives_normalization(self):
        with tempfile.TemporaryDirectory() as temp:
            audio = Path(temp) / "normalized.mp3"
            video = Path(temp) / "normalized.mp4"
            media.encode_music(media.APP / "assets/audio/garage.mp3", audio, media.MUSIC_MODEL)
            media.encode_video(media.APP / "assets/cutscenes/garage.mp4", video)
            for file, media_type in [(audio, "audio"), (video, "video")]:
                output = subprocess.check_output([
                    "ffprobe", "-v", "error", "-show_entries", "stream=codec_type",
                    "-of", "default=nw=1:nk=1", str(file),
                ], text=True)
                self.assertEqual(output.strip(), media_type)


if __name__ == "__main__":
    unittest.main()
