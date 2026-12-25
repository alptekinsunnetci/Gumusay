import inspect, json, sys, time, torch, soundfile
if not hasattr(torch.jit, "script"): torch.jit.script = lambda f=None, *a, **k: f
from voxcpm import VoxCPM
m = VoxCPM.from_pretrained("openbmb/VoxCPM2", load_denoiser=False)
print(inspect.signature(m.generate))
lines = dict(json.load(open("voice/lines.json", encoding="utf8"))); said = open("voice/reference.txt", encoding="utf8").read()
for seed in (3, 4, 5):
    for line in sys.argv[1:]:
        t = time.time(); torch.manual_seed(seed)
        w = m.generate(text=lines[line], prompt_wav_path="voice/reference.wav", prompt_text=said, reference_wav_path="voice/reference.wav", cfg_value=2.0, inference_timesteps=10)
        sr = m.tts_model.sample_rate; soundfile.write(f"out/s{seed}-{line}.wav", w, sr); print(seed, line, len(w) / sr, time.time() - t, flush=True)
