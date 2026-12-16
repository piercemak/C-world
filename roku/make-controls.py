"""Draw SeedSpace TV control textures at 2x. Run only when changing this design."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
out = Path(__file__).parent / "images/ui/controls"
out.mkdir(parents=True, exist_ok=True)
white = (255,255,255,255)
for name,w,h,r in [('pill',168,48,24),('disc',52,52,26),('frame',240,320,24),('panel',520,154,24),('tile',238,238,18),('poster',132,190,10),('episode',260,194,8)]:
    im = Image.new('RGBA',(w*2,h*2))
    draw = ImageDraw.Draw(im)
    box = (0,0,w*2-1,h*2-1)
    draw.rounded_rectangle(box,r*2,fill=white)
    if name not in ('frame','tile','poster','episode'):
        im.save(out/(name+'.png'))
    if name in ('tile','poster','episode','frame'):
        im = Image.new('RGBA',im.size)
        draw = ImageDraw.Draw(im)
        draw.rounded_rectangle(box,r*2,outline=white,width=7)
        im.save(out/(name+'-rim.png'))
    if name=='frame':
        im=Image.new('RGBA',im.size,'#101114')
        ImageDraw.Draw(im).rounded_rectangle(box,r*2,fill=(0,0,0,0))
        im.save(out/'corners.png')
for name in ['restart','previous','next','rewind','forward','play','pause','captions','audio','more','back']:
    im=Image.new('RGBA',(96,96))
    d=ImageDraw.Draw(im)
    def line(points): d.line(points,white,width=7,joint='curve')
    if name in ('play','next','previous'):
        d.polygon([(24,14),(78,48),(24,82)],fill=white)
        if name!='play': line([(78,16),(78,80)])
        if name=='previous': im=im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    elif name=='pause':
        for x in (24,56): d.rounded_rectangle((x,16,x+15,80),4,white)
    elif name in ('rewind','forward','restart'):
        d.arc((9,13,86,90),-142,176,white,7)
        d.polygon([(9,12),(9,42),(39,42)],fill=white)
        if name=='forward': im=im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        if name!='restart':
            font=ImageFont.truetype(str(Path(__file__).parent/'fonts/Poppins-Bold.ttf'),34)
            ImageDraw.Draw(im).text((48,53),'15',font=font,anchor='mm',fill=white)
    elif name=='captions':
        d.rounded_rectangle((5,16,90,80),12,outline=white,width=7)
        for y in (42,58):
            for x in (21,52): line([(x,y),(x+22,y)])
    elif name=='audio':
        for x,h in enumerate([10,22,36,17,28,12]): line([(10+15*x,48-h),(10+15*x,48+h)])
    elif name=='back': line([(62,14),(28,48),(62,82)])
    else:
        for x in (20,48,76): d.ellipse((x-7,41,x+7,55),fill=white)
    im.resize((56,56),Image.Resampling.LANCZOS).save(out/(name+'.png'))
