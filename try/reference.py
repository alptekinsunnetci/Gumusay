import sys,wave,time,numpy as np,torch
sys.path.insert(0,'ace')
from huggingface_hub import snapshot_download
from acestep.models.base.modeling_acestep_v15_base import AceStepConditionGenerationModel as M
from acestep.models.base.configuration_acestep_v15 import AceStepConfig
from acestep.constants import SFT_GEN_PROMPT
from transformers import AutoTokenizer,AutoModel
from diffusers.models import AutoencoderOobleck
import mlx.core as mx
torch.set_grad_enabled(False)
steps=int(sys.argv[1]); track,caption=sys.argv[2],sys.argv[3]
main=snapshot_download('ACE-Music/Ace-Step1.5',revision='19671f406d603126926c1b7e2adc169acbcade22',allow_patterns=['vae/*','Qwen3-Embedding-0.6B/*'])
base=snapshot_download('ACE-Music/acestep-v15-base',revision='e432212fec32b8965a14ffa57ae653438d6abd14')
with wave.open('try/context.wav') as f: x=np.frombuffer(f.readframes(f.getnframes()),'<i2').astype('f4')/32768
seconds=len(x)//48000
x=torch.tensor(np.stack([x,x]))[None]
vae=AutoencoderOobleck.from_pretrained(main+'/vae'); vae.eval()
lat=vae.encode(x).latent_dist.mode().transpose(1,2); print('DEBUG latents',lat.shape)
sil=torch.load(base+'/silence_latent.pt',weights_only=True).transpose(1,2)
tok=AutoTokenizer.from_pretrained(main+'/Qwen3-Embedding-0.6B'); enc=AutoModel.from_pretrained(main+'/Qwen3-Embedding-0.6B',dtype=torch.float32); enc.eval()
metas=f'- bpm: 120\n- timesignature: 4\n- keyscale: A minor\n- duration: {seconds} seconds\n'
p=SFT_GEN_PROMPT.format(f'Generate the {track.upper()} track based on the audio context:',caption,metas)
print('DEBUG',repr(p))
ti=tok(p,truncation=True,max_length=256,return_tensors='pt'); li=tok('# Languages\nunknown\n\n# Lyric\n[Instrumental]<|endoftext|>',truncation=True,max_length=2048,return_tensors='pt')
print('DEBUG tokens',ti.input_ids.tolist(),li.input_ids.tolist())
th=enc(input_ids=ti.input_ids).last_hidden_state; lh=enc.embed_tokens(li.input_ids); del enc
c=AceStepConfig.from_pretrained(base); c._attn_implementation='sdpa'
m=M.from_pretrained(base,config=c,dtype=torch.float32); m.eval()
T=lat.shape[1]; noise=torch.tensor(np.array(mx.random.normal((1,T,64),key=mx.random.key(7))))
m.prepare_noise=lambda *a,**k: noise
t0=time.time()
o=m.generate_audio(text_hidden_states=th,text_attention_mask=torch.ones(1,th.shape[1]),lyric_hidden_states=lh,lyric_attention_mask=torch.ones(1,lh.shape[1]),
 refer_audio_acoustic_hidden_states_packed=sil[:,:750],refer_audio_order_mask=torch.zeros(1,dtype=torch.long),src_latents=lat,chunk_masks=torch.ones_like(lat),
 is_covers=torch.zeros(1),silence_latent=sil,seed=7,infer_steps=steps,diffusion_guidance_scale=7.0,shift=1.0,dcw_enabled=False,use_progress_bar=False)
print('DEBUG diffusion seconds',time.time()-t0)
z=o['target_latents']; a=vae.decode(z.transpose(1,2)).sample[0].numpy()
np.savez('try/out/reference.npz',latents=z.numpy(),context=lat.numpy(),audio=a)
