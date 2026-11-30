"""Fetch official images only after company permission is confirmed. Review the images visually before committing."""
import pathlib, json, urllib.request, io
from PIL import Image, ImageOps
root=pathlib.Path(__file__).resolve().parents[1]
catalogue=json.loads((root/'src/core/fleet-catalogue.js').read_text().split('=',1)[1].strip().rstrip(';'))
for car in catalogue:
    url=car['imageSource']
    assert url.startswith('https://api.luxoriaxautogroup.com/storage/vehicles/')
    request=urllib.request.Request(url,headers={'User-Agent':'LuxoriaxOS-FleetIntegration/1.0'})
    with urllib.request.urlopen(request,timeout=25) as response:
        assert response.geturl().startswith('https://api.luxoriaxautogroup.com/')
        data=response.read(20_000_001)
    assert len(data)<=20_000_000
    im=ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert('RGB')
    assert min(im.size)>=200, car['name']
    im.thumbnail((1400,1000))
    path=root/car['localImage'];path.parent.mkdir(parents=True,exist_ok=True)
    im.save(path,'WEBP',quality=88,method=6)
    print(car['name'],im.size,path.stat().st_size)
