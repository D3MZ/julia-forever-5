from pathlib import Path
import hashlib
import json
import tomllib
from PIL import Image, ImageChops, ImageStat

root=Path(__file__).parent
metadata=tomllib.loads((root/'gif-export.toml').read_text())
recording=tomllib.loads((root/'recording.toml').read_text())
assert hashlib.sha256((root/'terminal-wide.tach').read_bytes()).hexdigest()==metadata['recording_sha256']
assert hashlib.sha256((root/'terminal-wide.gif').read_bytes()).hexdigest()==metadata['gif_sha256']
sources={
    'commands':'terminal-wide-commands.png',
    'cpu':'preview-cpu.png',
    'presentation':'preview-presentation.png',
    'provider':'preview-provider.png',
}
originals={name:Image.open(root/filename).convert('RGB') for name,filename in sources.items()}
thumbnails={name:image.resize((120,72)) for name,image in originals.items()}
best={name:{'score':float('inf')} for name in originals}
durations=[]
with Image.open(root/'terminal-wide.gif') as animation:
    dimensions=animation.size
    loop=animation.info.get('loop')
    for index in range(animation.n_frames):
        animation.seek(index)
        durations.append(animation.info.get('duration',0))
        frame=animation.convert('RGB')
        thumbnail=frame.resize((120,72))
        for name,reference in thumbnails.items():
            difference=ImageChops.difference(thumbnail,reference)
            score=sum(ImageStat.Stat(difference).mean)/3
            if score<best[name]['score']:
                best[name]={'score':score,'frame':index,'image':frame.copy()}
    frames=animation.n_frames
assert dimensions==(1200,720)
assert min(durations)>=20 and all(duration%10==0 for duration in durations)
timestamps=[step['seconds'] for step in recording['steps'] if step['recording']=='terminal-wide.tach']
delays=[round(max(2,min(65535,(timestamps[min(index+1,len(timestamps)-1)]-value)*100)))*10 for index,value in enumerate(timestamps)]
assert sum(delays)==sum(durations)
folder=root/'gif-frames'
folder.mkdir(exist_ok=True)
checks=[]
for name,result in best.items():
    filename=folder/(name+'.png')
    result['image'].save(filename,compress_level=9)
    difference=ImageChops.difference(result['image'],originals[name])
    checks.append({'state':name,'gif_frame_zero_based':result['frame'],'decoded_png':str(filename.relative_to(root)),'reference':sources[name],'mean_absolute_rgb_error':sum(ImageStat.Stat(difference).mean)/3,'maximum_rgb_error':max(high for low,high in difference.getextrema())})
report={'source':metadata['source'],'file':'terminal-wide.gif','gif_sha256':metadata['gif_sha256'],'bytes':(root/'terminal-wide.gif').stat().st_size,'dimensions':dimensions,'native_input_frames':metadata['input_frames'],'encoded_frames':frames,'loop':loop,'duration_ms':sum(durations),'native_export_delay_sum_verified':True,'minimum_frame_ms':min(durations),'maximum_frame_ms':max(durations),'durations_ms':durations,'decoded_frames':checks}
(root/'gif-inspection.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps({key:value for key,value in report.items() if key!='durations_ms'},indent=2))
