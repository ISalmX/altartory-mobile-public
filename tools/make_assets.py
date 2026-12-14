"""Package existing station artwork as deterministic iOS asset sizes."""
from pathlib import Path
import subprocess,json,sys
ROOT=Path(__file__).resolve().parents[1]
if len(sys.argv)!=3:raise SystemExit('Usage: make_assets.py EXISTING_ICON EXISTING_LOGO')
icon=Path(sys.argv[1]).resolve();logo=Path(sys.argv[2]).resolve()
assets=ROOT/'AlTartoryEV/Assets.xcassets'
assets.mkdir(parents=True,exist_ok=True)
(assets/'Contents.json').write_text(json.dumps({'info':{'version':1,'author':'xcode'}},indent=2))
app=assets/'AppIcon.appiconset';app.mkdir(exist_ok=True)
images=[]
for size,scales in [(20,(2,3)),(29,(2,3)),(40,(2,3)),(60,(2,3))]:
    for scale in scales:
        pixels=size*scale;name=f'icon-{pixels}.png'
        subprocess.run(['convert',str(icon),'-background','#122b32','-alpha','remove','-alpha','off','-resize',f'{pixels}x{pixels}',str(app/name)],check=True)
        images.append({'idiom':'iphone','size':f'{size}x{size}','scale':f'{scale}x','filename':name})
subprocess.run(['convert',str(icon),'-background','#122b32','-alpha','remove','-alpha','off','-resize','1024x1024',str(app/'icon-1024.png')],check=True)
images.append({'idiom':'ios-marketing','size':'1024x1024','scale':'1x','filename':'icon-1024.png'})
(app/'Contents.json').write_text(json.dumps({'images':images,'info':{'version':1,'author':'xcode'}},indent=2))
brand=assets/'StationLogo.imageset';brand.mkdir(exist_ok=True)
subprocess.run(['convert',str(logo),'-resize','360x360',str(brand/'logo.png')],check=True)
(brand/'Contents.json').write_text(json.dumps({'images':[{'idiom':'universal','filename':'logo.png'}],'info':{'version':1,'author':'xcode'}},indent=2))
color=assets/'LaunchBackground.colorset';color.mkdir(exist_ok=True)
(color/'Contents.json').write_text(json.dumps({'colors':[{'idiom':'universal','color':{'color-space':'srgb','components':{'red':'0.071','green':'0.169','blue':'0.196','alpha':'1.000'}}}],'info':{'version':1,'author':'xcode'}},indent=2))
print('Assets ready:',assets)
