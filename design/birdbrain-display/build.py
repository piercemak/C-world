"""Build BirdBrain Display from the editable, unscaled SVG outlines."""
from pathlib import Path
import unicodedata as ud
import xml.etree.ElementTree as ET
import pathops as po
from fontTools.svgLib.path import parse_path
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.fontBuilder import FontBuilder
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.ttLib import TTFont

root = Path(__file__).parent
out = root / 'build'
out.mkdir(exist_ok=True)
masters = {}
for file in sorted((root/'masters').glob('u*.svg')):
    svg = ET.parse(file).getroot()
    char = chr(int(file.stem[1:], 16))
    path = po.Path()
    parse_path(svg[0].get('d'), path.getPen())
    masters[char] = (int(svg.get('data-width')), path)

marks = dict(zip('̧́̀̈̂̃̄̇̌̊', '´`¨^~¯˙ˇ˚¸'))
for code in range(192, 384):
    char = chr(code)
    parts = ud.normalize('NFD', char)
    if char.isupper() and len(parts)==2 and parts[0] in masters and parts[1] in marks:
        width, base = masters[parts[0]]
        mw, mark = masters[marks[parts[1]]]
        accent = mark.transform(1,0,0,1,(width-mw)//2,0)
        masters[char] = (width, po.op(base,accent,po.PathOp.UNION))

def name(c):
    return 'uni%04X' % ord(c)

def grow(shape, amount):
    stroke = po.Path(shape)
    stroke.stroke(abs(amount)*2, po.LineCap.ROUND_CAP, po.LineJoin.ROUND_JOIN, 4)
    stroke.convertConicsToQuads(0.25)
    return po.op(shape,stroke,po.PathOp.UNION if amount>0 else po.PathOp.DIFFERENCE)

def make(style,weight,delta):
    family = 'BirdBrain Display'
    full = family+' '+style
    fb = FontBuilder(1000, isTTF=True)
    outlines, metrics, cmap = {}, {}, {}
    def insert(key,advance,shape):
        pen = TTGlyphPen(None)
        if shape is not None:
            po.simplify(shape, clockwise=True).draw(Cu2QuPen(pen,0.7))
        glyph = pen.glyph()
        outlines[key] = glyph
        metrics[key] = (advance,min((p[0] for p in glyph.coordinates),default=0))
    missing = po.Path()
    parse_path('M35 0V720H490V0Z M104 70H420V650H104Z',missing.getPen())
    insert('.notdef',525,missing)
    insert('space',188,None)
    for c in ' \u00a0\u2009\u202f':
        cmap[ord(c)] = 'space'
    for c,(width,path) in masters.items():
        # Tiny radii ease the sharp outer corners at poster sizes.
        p = grow(grow(path,-6),6+delta) if delta>=0 else grow(path,delta)
        p = p.transform(1,0,0,1,20,0)
        insert(name(c),width+40,p)
        cmap[ord(c)] = name(c)
        if len(c.lower())==1:
            cmap[ord(c.lower())] = name(c)
    for src,target in [('ʻ','‘'),('ʼ','’'),('‐','-'),('‑','-'),('−','–'),('⁄','/'),('×','×'),('ı','I')]:
        cmap[ord(src)]=name(target)
    fb.setupGlyphOrder(list(outlines))
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(outlines)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=935,descent=-185,lineGap=0)
    fb.setupNameTable(dict(familyName=full,styleName='Regular',typographicFamily=family,
        typographicSubfamily=style,fullName=full,psName='BirdBrainDisplay-'+style,
        uniqueFontIdentifier='BirdBrainDisplay-'+style+'-1.000',version='Version 1.000',
        description='All-cap display lettering designed for BirdBrain.'))
    fb.setupOS2(version=4,sTypoAscender=935,sTypoDescender=-185,sTypoLineGap=0,usWinAscent=950,
                usWinDescent=200,usWeightClass=weight,usWidthClass=3,sCapHeight=720,
                sxHeight=720,fsSelection=0xC0)
    fb.setupPost()
    kern={}
    for left,right,k in [
        ('A','TVYW',-54),('A','CGOQ',-14),('VYW','A',-52),('T','A',-55),
        ('T','CGOQS',-19),('T','.,',-60),('VWY','.,',-61),('VWY','CGOQ',-17),
        ('OCDG','ATVYX',-13),('F','A',-38),('P','A',-35),('PF','.,',-55),
        ('L','TVYW',-64),('L','COGQ',-18),('KX','COGQ',-17),
        ('R','TVY',-16),('‘“','A',-43),('A','’”',-43),('Q','A',12),
        ('7','4',-27),('1','1',-28),('1','0',-12),('Y','-',-33)]:
        for x in left:
            for y in right:
                kern[x,y]=k
    rules = ['pos %s %s %d;'%(name(x),name(y),k) for (x,y),k in kern.items()]
    addOpenTypeFeaturesFromString(fb.font,'languagesystem DFLT dflt; languagesystem latn dflt; feature kern {'+' '.join(rules)+'} kern;')
    fb.font.recalcTimestamp = False
    fb.font['head'].created = fb.font['head'].modified = 3869856000
    base = out/('BirdBrainDisplay-'+style)
    fb.save(str(base)+'.ttf')
    fb.font.flavor='woff2'
    fb.save(str(base)+'.woff2')
    for ext in ['.ttf','.woff2']:
        with TTFont(str(base)+ext) as font:
            assert font.getBestCmap()==cmap and 'GPOS' in font
    print(full,len(cmap),'characters',len(kern),'pairs')

if __name__=='__main__':
    for args in [('Bold',700,-12),('Black',900,0),('Ultra',950,7)]:
        make(*args)
