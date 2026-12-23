# context.wav: drums and pad of the demo song at 48 kHz
import subprocess,sys,wave,struct
t=open('scripts/make-demo.py',encoding='utf-8').read().replace('RATE, BEAT, BEATS = 22050','RATE, BEAT, BEATS = 48000')
open('try/demo48.py','w',encoding='utf-8').write(t); subprocess.run([sys.executable,'try/demo48.py','try/song'],check=True)
def read(n):
    with wave.open(f'try/song/{n}.wav') as f: return struct.unpack(f'<{f.getnframes()}h',f.readframes(f.getnframes()))
a,b=read('Drums'),read('Pad')
with wave.open('try/context.wav','wb') as f:
    f.setparams((1,2,48000,0,'NONE','')); f.writeframes(struct.pack(f'<{len(a)}h',*[round(.6*(x+y)) for x,y in zip(a,b)]))
