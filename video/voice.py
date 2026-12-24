# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kokoro-onnx==0.6.1"]
# ///
"""Adds the voice to docs/demo.mp4 and writes its captions (docs/demo.vtt, video/demo.srt).

  uv run video/voice.py     run it again after every `node video/render.mjs`

Needs uv and ffmpeg. The voice is Kokoro (Apache 2.0). It runs on this Mac; its model
(350 MB) is downloaded once to ~/.cache/klipboard-voice, or set VOICE_MODEL to its folder.
"""
import os
import subprocess
import urllib.request
from pathlib import Path

import numpy as np
from kokoro_onnx import Kokoro

VOICE = "af_heart"
# Start in seconds, and what is said. The times follow the scenes in demo.html.
LINES = [
    (0.3, "Your Mac only remembers the last thing you copied."),
    (5.1, "Klipboard remembers all of it."),
    (9.2, "Press Option V in any app, pick an item, and press Return."),
    (15.2, "The first nine are one shortcut away."),
    (19.4, "Or just type, to search everything you copied."),
    (24.8, "It even finds words inside your screenshots,"),
    (28.7, "and you can right-click to copy that text out."),
    (33.7, "Long texts and images look alike,"),
    (36.1, "so Klipboard gives them short titles."),
    (39.8, "Can't remember the exact words?"),
    (43.8, "Describe it. Klipboard searches by meaning."),
    (47.8, "AI can fix your writing, right on your Mac."),
    (50.5, "Right-click, choose Fix Grammar,"),
    (53.0, "and you see the result before you paste it."),
    (58.4, "It can translate a message too."),
    (60.5, "Right-click it, and choose a language."),
    (66.8, "Show only links, images, files, or colors."),
    (73.0, "Paste with the original formatting,"),
    (76.2, "or hold Shift to paste plain text."),
    (80.2, "Pin what you always need, and it stays on top."),
    (86.0, "Save text you reuse as snippets."),
    (91.8, "Copying several things? Start a paste stack,"),
    (95.0, "copy each one as usual,"),
    (97.8, "then paste them one by one, in order."),
    (103.2, "Deleted the wrong one? Just undo it."),
    (108.8, "Copies from password managers are skipped."),
    (114.6, "Pause any time. Your history stays on your Mac."),
    (120.1, "Klipboard is free and open source."),
]

ROOT = Path(__file__).resolve().parent.parent
VIDEO = ROOT / "docs/demo.mp4"
MODEL_URL = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"


def main():
    voice, end = load_voice(), video_length()
    clips = []
    for (start, text), limit in zip(LINES, [s for s, _ in LINES[1:]] + [end]):
        samples, rate = voice.create(text, VOICE)
        stop = start + len(samples) / rate
        if stop > limit:
            raise SystemExit(f"Too long by {stop - limit:.1f}s: {text}")
        clips.append((start, stop, text, samples))
    track = np.zeros(round(end * rate), np.float32)
    for start, _, _, samples in clips:
        at = round(start * rate)
        track[at:at + len(samples)] = samples
    add_audio(track, rate)
    # Captions stay a little after the voice, so there is time to read them.
    nexts = [start for start, *_ in clips[1:]] + [end]
    cues = [(a, min(b + 0.8, after), text) for (a, b, text, _), after in zip(clips, nexts)]
    (ROOT / "docs/demo.vtt").write_text("WEBVTT\n\n" + captions(cues, "."))
    (ROOT / "video/demo.srt").write_text(captions(cues, ","))
    print(f"{len(cues)} lines, {sum(b - a for a, b, *_ in clips):.0f}s of speech in {end:.1f}s")


def add_audio(track, rate):
    """Replaces any earlier voice; the picture is copied unchanged."""
    out = VIDEO.with_suffix(".tmp.mp4")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", VIDEO, "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "-",
                    "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-af", "loudnorm=I=-16:TP=-1.5", "-ar", "48000", "-c:a", "aac", "-b:a", "128k",
                    "-metadata:s:a:0", "language=eng", "-movflags", "+faststart", out], input=track.tobytes(), check=True)
    out.replace(VIDEO)


def captions(cues, mark):
    def clock(t):
        ms = round(t * 1000)
        return f"{ms // 3600000:02}:{ms // 60000 % 60:02}:{ms // 1000 % 60:02}{mark}{ms % 1000:03}"
    return "\n".join(f"{n}\n{clock(a)} --> {clock(b)}\n{text}\n" for n, (a, b, text) in enumerate(cues, 1))


def video_length():
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=duration", "-of", "csv=p=0", VIDEO], capture_output=True, text=True, check=True)
    return float(out.stdout)


def load_voice():
    folder = Path(os.environ.get("VOICE_MODEL", Path.home() / ".cache/klipboard-voice"))
    folder.mkdir(parents=True, exist_ok=True)
    files = [folder / "kokoro-v1.0.onnx", folder / "voices-v1.0.bin"]
    for file in files:
        if not file.exists():
            part = file.with_suffix(".part")
            urllib.request.urlretrieve(MODEL_URL + file.name, part)
            part.replace(file)
    return Kokoro(*map(str, files))


main()
