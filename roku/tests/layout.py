"""Validate 720p geometry and SceneGraph references without a device."""
from pathlib import Path
import json
import re
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
for f in (root / 'components').glob('*.xml'):
    tree = ET.parse(f)
    ids = [n.get('id') for n in tree.findall('.//children//*[@id]')]
    assert len(ids) == len(set(ids)), f
    for n in tree.findall('.//*[@fieldToInterp]'):
        assert n.get('fieldToInterp').split('.')[0] in ids, n.attrib
    for ref in re.findall(r'findNode\("([^"]+)"\)', f.with_suffix('.brs').read_text()):
        assert ref in ids, (f,ref)
    for n in tree.findall('.//*[@uri]'):
        uri = n.get('uri')
        if uri.startswith('pkg:/'):
            assert (root / uri[5:]).is_file(), uri

def boxes(container, origin=(0,0)):
    for n in container:
        dx,dy = json.loads(n.get('translation','[0,0]'))
        x,y = origin[0]+dx, origin[1]+dy
        if n.tag == 'GlassButton':
            w = max(int(n.get('width',160)),int(n.get('minWidth',0)))
            h = int(n.get('height',46))
            yield (n.get('id'), x-w*.02,y-h*.02,x+w*1.02,y+h*1.02)
        elif n.tag == 'Group':
            yield from boxes(n,(x,y))

for scene in ('MainScene','SeedPlayer'):
    children = ET.parse(root / ('components/'+scene+'.xml')).find('children')
    groups = [children] if scene == 'SeedPlayer' else [[n for n in children if n.tag=='GlassButton']] + list(children.findall('Group'))
    for group in groups:
        placed = []
        for name,x,y,r,b in boxes(group):
            assert 55 <= x < r <= 1225 and 35 <= y < b <= 685, name
            for other,left,top,right,bottom in placed:
                assert r<=left or x>=right or b<=top or y>=bottom,(name,other)
            placed.append((name,x,y,r,b))
print('SceneGraph references and scaled control bounds passed.')
