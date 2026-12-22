#!/usr/bin/env python3
"""Build a bundled, route-area raster tile set from OpenStreetMap raw data.

Data source: OpenStreetMap contributors, ODbL 1.0. Do NOT fetch rendered tiles
from the public OSM/TopoMap tile servers; this renderer works from raw data.
Run locally with `pip install osmium shapely pillow`, then pass an OSM PBF.
"""
from __future__ import annotations
import argparse, math, re, shutil
from collections import defaultdict
from pathlib import Path
import osmium
from PIL import Image, ImageDraw, ImageFont
from shapely import wkb
from shapely.geometry import LineString, Point, box
from shapely.ops import transform

OUT_DEFAULT = Path(__file__).resolve().parents[1] / 'assets' / 'offline_map'
ROUTE_FILE = Path(__file__).resolve().parents[1] / 'lib' / 'data' / 'toke_data.dart'
LAND = (242, 242, 227)
WATER = (191, 221, 231)
FOREST = (218, 230, 205)
ROAD_CASING = (255, 255, 250)
ROAD_MAIN = (216, 156, 79)
ROAD_LOCAL = (255, 255, 255)
INK = (74, 89, 95)


def project(lon: float, lat: float, z: int) -> tuple[float, float]:
    world = 256 * (1 << z)
    lat = max(-85.05112878, min(85.05112878, lat))
    x = (lon + 180.0) / 360.0 * world
    s = math.sin(math.radians(lat))
    y = (0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * world
    return x, y


def project_geom(geom, z: int):
    # Shapely 1 and 2 call transform callbacks with different coordinate forms.
    def fn(x, y, zz=None):
        try:
            return project(x, y, z)
        except (TypeError, ValueError):
            return ([project(a, b, z)[0] for a, b in zip(x, y)],
                    [project(a, b, z)[1] for a, b in zip(x, y)])
    return transform(fn, geom)


def route_bounds(margin: float = 0.18):
    text = ROUTE_FILE.read_text(encoding='utf-8')
    pts = [(float(a), float(b)) for a, b in re.findall(
        r'lat:\s*([0-9.]+),\s*lng:\s*([0-9.]+)', text)]
    if not pts:
        raise RuntimeError('No checkpoint coordinates found')
    lats = [p[0] for p in pts]; lons = [p[1] for p in pts]
    return (min(lons)-margin, min(lats)-margin, max(lons)+margin, max(lats)+margin)


class Extract(osmium.SimpleHandler):
    def __init__(self, bounds):
        super().__init__()
        self.region = box(*bounds)
        self.factory = osmium.geom.WKBFactory()
        self.features = []  # (kind, shapely geometry, style)
        self.labels = []    # (point, name, importance)

    def add(self, kind, geom, style):
        if geom is None or geom.is_empty or not geom.intersects(self.region):
            return
        try: geom = geom.intersection(self.region)
        except Exception: pass
        if not geom.is_empty:
            self.features.append((kind, geom, style))

    def way(self, w):
        t = w.tags
        relevant = ('highway' in t or 'waterway' in t or
                    t.get('natural') == 'coastline')
        if not relevant:
            return
        try:
            coords = [(n.lon, n.lat) for n in w.nodes if n.location.valid()]
            if len(coords) < 2: return
            g = LineString(coords)
        except Exception:
            return
        if 'highway' in t:
            road = t.get('highway', '')
            if road in ('motorway','trunk','primary','secondary'):
                self.add('road', g, 'main')
            elif road in ('tertiary','unclassified','residential','service'):
                self.add('road', g, 'local')
            elif road in ('track','path','footway','cycleway','bridleway'):
                self.add('road', g, 'track')
        if 'waterway' in t or t.get('natural') == 'coastline':
            self.add('river', g, 'water')

    def area(self, a):
        t = a.tags
        if t.get('natural') not in ('water','wood','scrub','wetland') and \
           t.get('landuse') not in ('forest','reservoir','basin') and \
           t.get('water') not in ('lake','reservoir','pond'):
            return
        try: g = wkb.loads(bytes.fromhex(self.factory.create_multipolygon(a)))
        except Exception: return
        if t.get('natural') == 'water' or t.get('landuse') in ('reservoir','basin') or t.get('water'):
            self.add('water', g, 'water')
        else:
            self.add('forest', g, 'forest')

    def node(self, n):
        place = n.tags.get('place')
        if place not in ('city','town','village','hamlet') or not n.location.valid():
            return
        name = n.tags.get('name') or n.tags.get('name:ru')
        if not name: return
        p = Point(n.location.lon, n.location.lat)
        if self.region.covers(p):
            self.labels.append((p, name, {'city':4,'town':3,'village':2,'hamlet':1}[place]))


def draw_geom(draw, geom, origin_x, origin_y, kind, style, z):
    # Feature geometry has already been projected to world-pixel coordinates.
    def xy(x, y, _=None): return (x-origin_x, y-origin_y)
    g=transform(xy,geom)
    parts=list(g.geoms) if hasattr(g,'geoms') else [g]
    for part in parts:
        if part.is_empty: continue
        if kind in ('water','forest') and part.geom_type=='Polygon':
            pts=[(int(x),int(y)) for x,y in part.exterior.coords]
            if len(pts)>=3: draw.polygon(pts,fill=WATER if kind=='water' else FOREST)
            for ring in part.interiors:
                pts=[(int(x),int(y)) for x,y in ring.coords]
                if len(pts)>=3: draw.polygon(pts,fill=LAND)
        elif part.geom_type in ('LineString','LinearRing'):
            pts=[(int(x),int(y)) for x,y in part.coords]
            if len(pts)<2: continue
            if kind=='river': width=max(1,round(1.0+z-10)); color=WATER
            elif style=='main': width=max(1,round(0.5+0.55*(z-7))); color=ROAD_MAIN
            elif style=='local': width=max(1,round(0.35+0.34*(z-7))); color=ROAD_LOCAL
            else: width=max(1,round(0.3+0.22*(z-7))); color=(224,222,211)
            if kind=='road':
                draw.line(pts,fill=ROAD_CASING,width=width+2,joint='curve')
            draw.line(pts,fill=color,width=width,joint='curve')


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('pbf',type=Path)
    ap.add_argument('--out',type=Path,default=OUT_DEFAULT)
    ap.add_argument('--minzoom',type=int,default=7)
    ap.add_argument('--maxzoom',type=int,default=13)
    args=ap.parse_args()
    bounds=route_bounds()
    print('route bounds lon/lat',bounds,flush=True)
    h=Extract(bounds); h.apply_file(args.pbf,locations=True)
    print('features',len(h.features),'place labels',len(h.labels),flush=True)
    if args.out.exists(): shutil.rmtree(args.out)
    args.out.mkdir(parents=True)
    minlon,minlat,maxlon,maxlat=bounds
    for z in range(args.minzoom,args.maxzoom+1):
        x0,y1=project(minlon,maxlat,z); x1,y0=project(maxlon,minlat,z)
        tx0=max(0,int(x0//256)); tx1=min((1<<z)-1,int(x1//256))
        ty0=max(0,int(y1//256)); ty1=min((1<<z)-1,int(y0//256))
        # Assign each clipped vector to intersecting tiles in this zoom.
        buckets=defaultdict(list)
        for kind,g,style in h.features:
            pg=project_geom(g,z)
            bx0,by0,bx1,by1=pg.bounds
            ax=max(tx0,int(bx0//256)); bx=min(tx1,int(bx1//256))
            ay=max(ty0,int(by0//256)); by=min(ty1,int(by1//256))
            for tx in range(ax,bx+1):
                for ty in range(ay,by+1): buckets[(tx,ty)].append((kind,pg,style))
        label_buckets=defaultdict(list)
        if z>=9:
            for p,name,importance in h.labels:
                px,py=project(p.x,p.y,z); tx,ty=int(px//256),int(py//256)
                if tx0<=tx<=tx1 and ty0<=ty<=ty1: label_buckets[(tx,ty)].append((px,py,name,importance))
        rendered = 0
        for tx in range(tx0,tx1+1):
          for ty in range(ty0,ty1+1):
            feats=buckets.get((tx,ty),[])
            img=Image.new('RGB',(256,256),LAND); d=ImageDraw.Draw(img)
            ox,oy=tx*256,ty*256
            # Fill order matters: water and forest underneath roads.
            for kind,g,style in feats:
                if kind in ('water','forest'):
                    clipped=g.intersection(box(ox,oy,ox+256,oy+256))
                    draw_geom(d,clipped,ox,oy,kind,style,z)
            for kind,g,style in feats:
                if kind in ('river','road'):
                    clipped=g.intersection(box(ox-2,oy-2,ox+258,oy+258))
                    draw_geom(d,clipped,ox,oy,kind,style,z)
            if (tx,ty) in label_buckets:
                try: font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',max(9,min(12,8+z-9)))
                except Exception: font=ImageFont.load_default()
                for px,py,name,importance in sorted(label_buckets[(tx,ty)],key=lambda e:e[3]):
                    x,y=int(px-ox),int(py-oy)
                    if 0<=x<256 and 0<=y<256:
                        d.text((x+3,y-6),name,fill=INK,font=font,stroke_width=2,stroke_fill=(250,250,244))
            f=args.out/str(z)/str(tx)/f'{ty}.png';f.parent.mkdir(parents=True,exist_ok=True);img.save(f,optimize=True)
        print('zoom',z,'tiles',len(buckets),flush=True)
    print('done',args.out,flush=True)

if __name__=='__main__': main()
