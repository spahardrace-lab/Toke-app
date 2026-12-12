#!/usr/bin/env python3
"""Render z14 road tiles for precisely the existing z13 tile footprint.

Uses raw OpenStreetMap PBF data (ODbL), never rendered public tile servers.
Requires osmium, shapely and Pillow; usage:
  python tools/build_offline_map_high_zoom.py region.osm.pbf
"""
from __future__ import annotations
import argparse
from collections import defaultdict
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from shapely.geometry import box
from build_offline_map import (Extract, LAND, INK, ROAD_CASING, ROAD_LOCAL,
    ROAD_MAIN, WATER, FOREST, project, project_geom, draw_geom, route_bounds)

ROOT = Path(__file__).resolve().parents[1]
OUT_DEFAULT = ROOT / 'assets' / 'offline_map'
PARENT_ZOOM = 13
TARGET_ZOOM = 14


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('pbf',type=Path)
    ap.add_argument('--out',type=Path,default=OUT_DEFAULT)
    ap.add_argument('--parents',type=Path,default=OUT_DEFAULT/'13')
    args=ap.parse_args()
    parents=list(args.parents.glob('*/*.png'))
    if not parents:
        raise SystemExit(f'No parent tiles found in {args.parents}')
    targets={(int(p.parent.name)*2+dx,int(p.stem)*2+dy)
             for p in parents for dx in (0,1) for dy in (0,1)}
    bounds=route_bounds()
    print('Route bounds:',bounds,flush=True)
    print(f'Existing z{PARENT_ZOOM} parents: {len(parents)}; z{TARGET_ZOOM} children: {len(targets)}',flush=True)
    h=Extract(bounds); h.apply_file(str(args.pbf),locations=True)
    print('features',len(h.features),'place labels',len(h.labels),flush=True)
    z=TARGET_ZOOM
    minlon,minlat,maxlon,maxlat=bounds
    x0,y1=project(minlon,maxlat,z); x1,y0=project(maxlon,minlat,z)
    tx0=max(0,int(x0//256)); tx1=min((1<<z)-1,int(x1//256))
    ty0=max(0,int(y1//256)); ty1=min((1<<z)-1,int(y0//256))
    buckets=defaultdict(list)
    for kind,g,style in h.features:
        pg=project_geom(g,z)
        bx0,by0,bx1,by1=pg.bounds
        ax=max(tx0,int(bx0//256)); bx=min(tx1,int(bx1//256))
        ay=max(ty0,int(by0//256)); by=min(ty1,int(by1//256))
        for tx in range(ax,bx+1):
            for ty in range(ay,by+1):
                if (tx,ty) in targets:
                    buckets[(tx,ty)].append((kind,pg,style))
    label_buckets=defaultdict(list)
    for p,name,importance in h.labels:
        px,py=project(p.x,p.y,z); tx,ty=int(px//256),int(py//256)
        if (tx,ty) in targets:
            label_buckets[(tx,ty)].append((px,py,name,importance))
    outz=args.out/str(z)
    import shutil
    shutil.rmtree(outz,ignore_errors=True)
    rendered=0
    for tx,ty in sorted(targets):
        feats=buckets.get((tx,ty),[])
        img=Image.new('RGB',(256,256),LAND); d=ImageDraw.Draw(img)
        ox,oy=tx*256,ty*256
        for kind,g,style in feats:
            if kind in ('water','forest'):
                clipped=g.intersection(box(ox,oy,ox+256,oy+256))
                draw_geom(d,clipped,ox,oy,kind,style,z)
        for kind,g,style in feats:
            if kind in ('river','road'):
                clipped=g.intersection(box(ox-2,oy-2,ox+258,oy+258))
                draw_geom(d,clipped,ox,oy,kind,style,z)
        if (tx,ty) in label_buckets:
            try: font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',12)
            except Exception: font=ImageFont.load_default()
            for px,py,name,importance in sorted(label_buckets[(tx,ty)],key=lambda e:e[3]):
                x,y=int(px-ox),int(py-oy)
                if 0<=x<256 and 0<=y<256:
                    d.text((x+3,y-6),name,fill=INK,font=font,stroke_width=2,stroke_fill=(250,250,244))
        f=outz/str(tx)/f'{ty}.png'; f.parent.mkdir(parents=True,exist_ok=True)
        img.save(f,optimize=True); rendered+=1
    print(f'Wrote {rendered} z{z} tiles to {outz}',flush=True)

if __name__=='__main__':
    main()
