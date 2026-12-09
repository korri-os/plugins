"""Make the bench media: one log sweep split at a non-frame-aligned sample,
encoded to flac, mp3, m4a (aac) and ogg/opus, plus a 60 s single file.
Run inside the bench shell (needs numpy and ffmpeg). From the player spike."""
import subprocess, sys, wave
from pathlib import Path
import numpy as np

RATE = 48000
SPLIT = 150001          # not a multiple of any codec frame size
TOTAL = 6 * RATE
AMP = 0.5

def sweep(n, f0=100.0, f1=3000.0, seconds=6.0):
    t = np.arange(n) / RATE
    k = np.log(f1 / f0) / seconds
    return AMP * np.sin(2 * np.pi * f0 * (np.exp(k * t) - 1) / k)

def write_wav(path, mono):
    pcm = (np.clip(mono, -1, 1) * 32767).astype("<i2")
    stereo = np.repeat(pcm[:, None], 2, axis=1)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(stereo.tobytes())

ENC = {
    "flac": ["-c:a", "flac"],
    "mp3": ["-c:a", "libmp3lame", "-b:a", "192k"],
    "m4a": ["-c:a", "aac", "-b:a", "192k"],
    "opus": ["-c:a", "libopus", "-b:a", "128k"],
}

def main(out):
    out = Path(out); out.mkdir(parents=True, exist_ok=True)
    x = sweep(TOTAL)
    np.save(out / "source.npy", x)
    write_wav(out / "a.wav", x[:SPLIT]); write_wav(out / "b.wav", x[SPLIT:])
    t = np.arange(60 * RATE) / RATE
    write_wav(out / "long.wav", 0.3 * np.sin(2 * np.pi * 440 * t))
    for ext, args in ENC.items():
        for part in ("a", "b", "long"):
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(out / f"{part}.wav"),
                            *args, str(out / f"{part}.{ext}")], check=True)
    # The same MP3 from the lame CLI, whose LAME tag names the encoder
    # "LAME"; ffmpeg's names it "Lavc".
    for part in ("a", "b"):
        subprocess.run(["lame", "--quiet", "-b", "192", str(out / f"{part}.wav"),
                        str(out / f"{part}.lame.mp3")], check=True)
    # Format changes for a next item: 44.1 kHz mp3, mono flac.
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-t", "4", "-i", str(out / "long.wav"),
                    "-ar", "44100", "-c:a", "libmp3lame", str(out / "r44.mp3")], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-t", "4", "-i", str(out / "long.wav"),
                    "-ac", "1", str(out / "mono.flac")], check=True)
    (out / "notaudio.mp3").write_text("this is not audio\n" * 200)
    print("split", SPLIT, "total", TOTAL)

if __name__ == "__main__":
    main(sys.argv[1])
