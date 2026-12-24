# song2.wav: struck chords with all their notes and a light beat; D minor, B flat, F, C
import math, random, struct, wave
R = 48000; random.seed(3); n = 16 * R; out = [0.0] * n
def add(at, pitch, gain, length, partials):
    f = 440 * 2 ** ((pitch - 69) / 12); s = int(at * R)
    for k, g in partials:
        w = 2 * math.pi * f * k / R; d = math.exp(-k * 1.6 / (length * R)); a = gain * g
        for i in range(min(int(length * R), n - s)):
            out[s + i] += a * math.sin(w * i) * min(1, i / 150); a *= d
chords = [(50, 57, 62, 65), (46, 58, 62, 65), (53, 57, 60, 65), (48, 55, 60, 64)]
for bar in range(8):
    for hit in (0, 1.0, 1.5):
        for p in chords[bar % 4]: add(bar * 2 + hit, p + (12 if p < 53 else 0), .1, 1.0, [(1, 1), (2, .5), (3, .25), (4, .12)])
    for beat in range(4):
        s = int((bar * 2 + beat * .5) * R)
        for i in range(9000):
            out[s + i] += .35 * math.sin(2 * math.pi * (45 * i / R + 5 * (1 - math.exp(-i / 1500)))) * math.exp(-i / 2500) if beat % 2 == 0 else .12 * random.gauss(0, 1) * math.exp(-i / 1800)
with wave.open('try/context2.wav', 'wb') as f:
    f.setparams((1, 2, R, 0, 'NONE', '')); f.writeframes(struct.pack(f'<{n}h', *[max(-32767, min(32767, round(24000 * x))) for x in out]))
