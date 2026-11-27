#!/usr/bin/env python3
"""
Deterministic 1920x1080@30fps renderer for HyperSwitcher's <=30s promo video.
Renders 5 modular scene MP4s (for hybrid AI + UI stitching on Google Colab)
plus a complete 26.0s standalone 1080p MP4 with synchronized tactile audio.
"""

import math
import os
import struct
import subprocess
import wave
from pathlib import Path
from playwright.sync_api import sync_playwright

PROMO_DIR = Path(__file__).resolve().parent
CLIPS_DIR = PROMO_DIR / "clips"
PREVIEWS_DIR = PROMO_DIR / "previews"
HTML_URI = (PROMO_DIR / "scenes_renderer.html").as_uri()

FPS = 30
SCENES = [
    ("ui_01_intro_hero.mp4", 0.0, 5.0, 2.0),
    ("ui_02_hyper_keycap.mp4", 5.0, 10.5, 7.2),
    ("ui_03_tristate_split.mp4", 10.5, 16.5, 14.5),
    ("ui_04_conflict_shield.mp4", 16.5, 21.5, 19.6),
    ("ui_05_outro_card.mp4", 21.5, 26.0, 23.8),
]


def synthesize_soundtrack(wav_path: Path, duration: float = 26.0, sr: int = 48000) -> None:
    """Generate a subtle warm studio ambient pad + tactile keycap clicks & chimes."""
    total_samples = int(duration * sr)
    left = [0.0] * total_samples
    right = [0.0] * total_samples

    # Warm Cmaj9 soft ambient pad frequencies (Hz)
    pad_notes = [
        (130.81, 0.040, -0.15),  # C3
        (196.00, 0.032, 0.15),   # G3
        (246.94, 0.024, -0.25),  # B3
        (293.66, 0.022, 0.25),   # D4
        (329.63, 0.020, 0.0),    # E4
    ]

    two_pi = 2.0 * math.pi
    for i in range(total_samples):
        t = i / sr
        # Fade in 0->1.2s, fade out 24.4->26.0s
        env = min(1.0, t / 1.2) * min(1.0, max(0.0, (duration - t) / 1.6))
        # Subtle slow breathing LFO
        lfo = 0.86 + 0.14 * math.sin(two_pi * 0.18 * t)
        l_val = 0.0
        r_val = 0.0
        for freq, amp, pan in pad_notes:
            s = math.sin(two_pi * freq * t) * amp * env * lfo
            l_val += s * (0.5 - 0.5 * pan)
            r_val += s * (0.5 + 0.5 * pan)
        left[i] = l_val
        right[i] = r_val

    def add_key_click(t_sec: float, strength: float = 0.28, pitch: float = 1350.0) -> None:
        start = int(t_sec * sr)
        length = int(0.045 * sr)
        for k in range(length):
            idx = start + k
            if 0 <= idx < total_samples:
                dt = k / sr
                # Crisp switch transient + low thock body
                thock = math.sin(two_pi * 185.0 * dt) * math.exp(-dt * 95.0) * 0.75
                snap = math.sin(two_pi * pitch * dt + 3.0 * math.sin(two_pi * 410.0 * dt)) * math.exp(-dt * 220.0) * 0.55
                v = (thock + snap) * strength
                left[idx] += v
                right[idx] += v

    def add_chime(t_sec: float, freqs: list[float], amp: float = 0.075, decay: float = 2.8) -> None:
        start = int(t_sec * sr)
        length = int(1.6 * sr)
        for k in range(length):
            idx = start + k
            if 0 <= idx < total_samples:
                dt = k / sr
                attack = min(1.0, dt / 0.012)
                e = attack * math.exp(-dt * decay)
                for n_idx, f in enumerate(freqs):
                    pan = -0.2 + 0.2 * (n_idx % 3)
                    s = math.sin(two_pi * f * dt) * amp * e
                    left[idx] += s * (0.5 - 0.5 * pan)
                    right[idx] += s * (0.5 + 0.5 * pan)

    # Synchronized tactile events matching scenes_renderer.html timestamps
    add_key_click(1.22, 0.34, 1420.0)
    add_chime(1.42, [523.25, 659.25, 783.99], 0.055, 3.2)  # Hyper chord awakening

    add_key_click(6.20, 0.30, 1380.0)
    add_chime(6.24, [587.33, 783.99, 987.77], 0.048, 3.5)  # Sculpted keycaps lit

    add_key_click(11.16, 0.28, 1480.0)                     # Option + S
    add_key_click(13.26, 0.32, 1320.0)                     # Ctrl + Opt + D Split-screen
    add_chime(13.36, [523.25, 783.99, 1046.50], 0.052, 3.4)

    add_key_click(17.02, 0.25, 920.0)                      # Cmd + Space warning
    add_chime(17.10, [440.0, 466.16], 0.038, 4.5)          # Subtle amber alert tone
    add_key_click(18.86, 0.28, 1520.0)                     # Option + E clean pass
    add_chime(18.92, [659.25, 783.99, 1046.50], 0.058, 3.0)

    add_chime(21.65, [261.63, 392.00, 493.88, 587.33, 659.25], 0.050, 1.5)  # Outro resolve

    with wave.open(str(wav_path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        buf = bytearray(total_samples * 4)
        for i in range(total_samples):
            li = max(-32767, min(32767, int(left[i] * 32767)))
            ri = max(-32767, min(32767, int(right[i] * 32767)))
            struct.pack_into("<hh", buf, i * 4, li, ri)
        wf.writeframes(buf)


def render_all() -> None:
    CLIPS_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEWS_DIR.mkdir(parents=True, exist_ok=True)

    wav_path = CLIPS_DIR / "soundtrack_26s.wav"
    print("🎵 Synthesizing 26.0s stereo soundtrack...")
    synthesize_soundtrack(wav_path)

    with sync_playwright() as p:
        browser = p.chromium.launch(
            executable_path="/usr/bin/google-chrome",
            args=["--no-sandbox", "--disable-gpu", "--font-render-hinting=none"],
        )
        page = browser.new_page(viewport={"width": 1920, "height": 1080}, device_scale_factor=1)
        page.goto(HTML_URI, wait_until="load")

        # 1. Export 5 crisp PNG preview keyframes
        for idx, (clip_name, t_start, t_end, t_preview) in enumerate(SCENES, start=1):
            page.evaluate(f"window.seekTo({t_preview:.4f})")
            preview_png = PREVIEWS_DIR / f"scene_{idx:02d}.png"
            page.screenshot(path=str(preview_png), type="png")
            print(f"🖼️  Saved preview: {preview_png.name} (t={t_preview}s)")

        # 2. Render each scene clip deterministically at 30fps
        for clip_name, t_start, t_end, _ in SCENES:
            out_mp4 = CLIPS_DIR / clip_name
            num_frames = int(round((t_end - t_start) * FPS))
            print(f"🎬 Rendering {clip_name} ({t_start:.1f}s -> {t_end:.1f}s, {num_frames} frames)...")

            ffmpeg_cmd = [
                "ffmpeg",
                "-y",
                "-loglevel",
                "error",
                "-f",
                "image2pipe",
                "-vcodec",
                "mjpeg",
                "-r",
                str(FPS),
                "-i",
                "-",
                "-c:v",
                "libx264",
                "-preset",
                "medium",
                "-crf",
                "16",
                "-pix_fmt",
                "yuv420p",
                "-movflags",
                "+faststart",
                str(out_mp4),
            ]
            proc = subprocess.Popen(ffmpeg_cmd, stdin=subprocess.PIPE)
            assert proc.stdin is not None
            for f_idx in range(num_frames):
                t = t_start + (f_idx / FPS)
                page.evaluate(f"window.seekTo({t:.5f})")
                jpg_bytes = page.screenshot(type="jpeg", quality=96)
                proc.stdin.write(jpg_bytes)
            proc.stdin.close()
            rc = proc.wait()
            if rc != 0:
                raise RuntimeError(f"ffmpeg failed on {clip_name} with code {rc}")

        browser.close()

    # 3. Concatenate all 5 clips + mux synchronized soundtrack into 26s master MP4
    concat_txt = CLIPS_DIR / "concat_ui.txt"
    concat_txt.write_text("".join(f"file '{name}'\n" for name, *_ in SCENES), encoding="utf-8")

    master_mp4 = CLIPS_DIR / "hyperswitcher_ui_promo_26s.mp4"
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "error",
            "-f",
            "concat",
            "-safe",
            "0",
            "-i",
            str(concat_txt),
            "-i",
            str(wav_path),
            "-c:v",
            "copy",
            "-c:a",
            "aac",
            "-b:a",
            "192k",
            "-shortest",
            "-movflags",
            "+faststart",
            str(master_mp4),
        ],
        check=True,
    )
    print(f"✅ Master 26s 1080p promo video ready: {master_mp4}")


if __name__ == "__main__":
    render_all()
