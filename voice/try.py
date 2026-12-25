import json, sys, torch, soundfile
if not hasattr(torch.jit, "script"): torch.jit.script = lambda f=None, *a, **k: f
from voxcpm import VoxCPM
import time
m = VoxCPM.from_pretrained("openbmb/VoxCPM2", load_denoiser=False)
VOICES = {
 "f1": "(A warm, friendly young woman, native Turkish speaker, clear studio narration of a product tutorial, moderate pace)",
 "f2": "(Türkçe konuşan, sıcak ve kendinden emin bir kadın sesi, tanıtım filmi seslendirmesi, net diksiyon, doğal tempo)",
 "m1": "(A warm, calm man in his thirties, native Turkish speaker, clear studio narration of a product tutorial, moderate pace)",
 "m2": "(Türkçe konuşan, sakin ve güven veren tok bir erkek sesi, tanıtım filmi seslendirmesi, net diksiyon, doğal tempo)"}
lines = dict(json.load(open("voice/lines.json", encoding="utf8")))
name = sys.argv[1]
for seed in (1, 2):
    for line in ("01", "08"):
        t = time.time(); torch.manual_seed(seed)
        w = m.generate(text=VOICES[name] + lines[line], cfg_value=2.0, inference_timesteps=10)
        sr = m.tts_model.sample_rate; soundfile.write(f"out/{name}{seed}-{line}.wav", w, sr); print(name, seed, line, len(w) / sr, time.time() - t, flush=True)
