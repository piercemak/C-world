from pathlib import Path
from fontTools.ttLib import TTFont
import json,sys
birds=json.loads(Path(sys.argv[1]).read_text())['birds']
for path in (Path(__file__).parent/'build').glob('*.ttf'):
    font=TTFont(path)
    missing=set(''.join(b['name'] for b in birds))-set(map(chr,font.getBestCmap()))
    assert not missing, missing
    print(path.name,len(birds),'names covered',font['name'].getDebugName(6))
