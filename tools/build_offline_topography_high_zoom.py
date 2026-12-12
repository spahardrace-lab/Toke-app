#!/usr/bin/env python3
"""Build the z13 terrain overlay from ArcticDEM 10 m COGs.

The output coverage is exactly the child tiles of the already-bundled z12
terrain overlay. Data is read by HTTP range requests from PGC COGs; no bulk
rendered tiles are fetched. Requires rasterio, numpy, contourpy and Pillow.
"""
from __future__ import annotations
import json, math, shutil, urllib.parse, urllib.request
from contextlib import ExitStack
from pathlib import Path
import contourpy
import numpy as np
import rasterio
from PIL import Image, ImageDraw
from rasterio.enums import Resampling
from rasterio.merge import merge
from rasterio.transform import from_bounds
from rasterio.warp import reproject, transform_bounds

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets' / 'offline_topography'
BASE = ROOT / 'assets' / 'offline_map'
PARENT_ZOOM = 12
TARGET_ZOOM = 13
TILE = 256
RADIUS = 6378137.0
WORLD = 2 * math.pi * RADIUS
COLLECTION = 'arcticdem-mosaics-v4.1-10m'
STAC_SEARCH = 'https://stac.pgc.umn.edu/api/v1/search'
ACCESS_DATE = '2026-11-30'
NODATA = -9999.0


def tile_bounds(z: int, x: int, y: int):
    size = WORLD / (1 << z)
    left = x * size - WORLD / 2
    right = (x + 1) * size - WORLD / 2
    top = WORLD / 2 - y * size
    bottom = WORLD / 2 - (y + 1) * size
    return left, bottom, right, top


def dem_items(bounds):
    query = urllib.parse.urlencode({
        'collections': COLLECTION,
        'bbox': ','.join(f'{v:.8f}' for v in bounds),
        'limit': '100',
    })
    req = urllib.request.Request(STAC_SEARCH + '?' + query,
        headers={'User-Agent': 'TOKE offline topography builder'})
    with urllib.request.urlopen(req, timeout=60) as response:
        data = json.load(response)
    result = [f for f in data.get('features', [])
              if f.get('assets', {}).get('dem', {}).get('href')]
    if not result:
        raise RuntimeError('ArcticDEM 10 m coverage not found for this area')
    return result


def fill_small_voids(arr):
    valid = np.isfinite(arr) & (arr != NODATA) & (arr > 35) & (arr < 350)
    ratio = float(valid.mean())
    if ratio < 0.95:
        raise RuntimeError(f'ArcticDEM valid coverage too low: {ratio:.1%}')
    if not valid.all():
        # Fill sparse stereo DEM voids from nearby valid samples.
        for row, col in np.argwhere(~valid):
            value = None
            for radius in (1, 2, 4, 8, 16):
                ya, yb = max(0, row-radius), min(arr.shape[0], row+radius+1)
                xa, xb = max(0, col-radius), min(arr.shape[1], col+radius+1)
                nearby = arr[ya:yb, xa:xb]
                ok = np.isfinite(nearby) & (nearby != NODATA) & (nearby > 35) & (nearby < 350)
                if ok.any():
                    value = float(np.median(nearby[ok])); break
            arr[row, col] = value if value is not None else float(np.median(arr[valid]))
    return ratio


def make_parent_children(srcs, mad_srcs, src_crs, parent_x, parent_y):
    # A z12 parent maps to a 512 x 512 z13 image; add one target pixel as a
    # halo so hillshade and contours remain continuous at tile boundaries.
    left, bottom, right, top = tile_bounds(PARENT_ZOOM, parent_x, parent_y)
    pixel = (right-left) / (2*TILE)
    expanded = (left-pixel, bottom-pixel, right+pixel, top+pixel)
    geo = transform_bounds('EPSG:3857', 'EPSG:4326', *expanded, densify_pts=21)
    src_bounds = transform_bounds('EPSG:3857', 'EPSG:3413', *expanded, densify_pts=21)
    mosaic, src_transform = merge(srcs, bounds=src_bounds, res=(10, 10),
                                  nodata=NODATA, dtype='float32', method='first')
    if mad_srcs:
        mad_mosaic, mad_transform = merge(mad_srcs, bounds=src_bounds, res=(10, 10),
                                          nodata=NODATA, dtype='float32', method='first')
        if mad_mosaic.shape != mosaic.shape or mad_transform != src_transform:
            raise RuntimeError('ArcticDEM MAD grid does not match the height grid')
        bad_quality = (mad_mosaic[0] != NODATA) & (mad_mosaic[0] > 10.0)
        mosaic[0][bad_quality] = NODATA
        del mad_mosaic, bad_quality
    dem = np.full((1, 2*TILE+2, 2*TILE+2), NODATA, dtype=np.float32)
    dst_transform = from_bounds(*expanded, 2*TILE+2, 2*TILE+2)
    reproject(source=mosaic, destination=dem,
        src_transform=src_transform, src_crs=src_crs, src_nodata=NODATA,
        dst_transform=dst_transform, dst_crs='EPSG:3857', dst_nodata=NODATA,
        resampling=Resampling.bilinear, num_threads=1)
    del mosaic
    patch = dem[0]
    fill_small_voids(patch)

    center_y = (top+bottom)/2
    lat = math.degrees(2*math.atan(math.exp(center_y/RADIUS))-math.pi/2)
    ground_pixel = pixel * math.cos(math.radians(lat))
    dz_south = np.gradient(patch, axis=0) / ground_pixel
    dz_east = np.gradient(patch, axis=1) / ground_pixel
    dz_north = -dz_south
    slope = np.arctan(np.hypot(dz_east, dz_north))
    aspect = np.arctan2(dz_north, -dz_east)
    azimuth, altitude = math.radians(315), math.radians(45)
    shade = (math.sin(altitude)*np.cos(slope) +
             math.cos(altitude)*np.sin(slope)*np.cos(azimuth-aspect))
    shade = np.clip((shade+1)/2, 0, 1)
    dark = np.array([108,123,105], dtype=np.float32)
    light = np.array([220,215,187], dtype=np.float32)
    rgb = dark[None,None,:] + (light-dark)[None,None,:]*shade[:,:,None]
    rgba = np.empty((2*TILE+2, 2*TILE+2, 4), dtype=np.uint8)
    rgba[:,:,:3] = np.clip(rgb,0,255).astype(np.uint8)
    rgba[:,:,3] = 34
    image = Image.fromarray(rgba, 'RGBA')
    draw = ImageDraw.Draw(image, 'RGBA')
    lo = math.floor(float(patch.min())/20)*20
    hi = math.ceil(float(patch.max())/20)*20
    generator = contourpy.contour_generator(z=patch, name='serial', line_type='Separate')
    for level in np.arange(lo, hi+1, 20, dtype=float):
        major = int(level) % 100 == 0
        color = (69,65,49,185) if major else (78,74,57,120)
        width = 2 if major else 1
        for line in generator.lines(float(level)):
            if len(line)>1:
                draw.line([(float(x),float(y)) for x,y in line],
                          fill=color, width=width, joint='curve')
    del generator, patch, dem, rgba, shade, dz_south, dz_east, dz_north, slope, aspect

    # Remove the one-pixel halo and save the four z13 child tiles.
    for dx,dy in ((0,0),(1,0),(0,1),(1,1)):
        x, y = parent_x*2+dx, parent_y*2+dy
        crop = image.crop((1+dx*TILE, 1+dy*TILE,
                           1+(dx+1)*TILE, 1+(dy+1)*TILE))
        dest = OUT / str(TARGET_ZOOM) / str(x) / f'{y}.png'
        dest.parent.mkdir(parents=True, exist_ok=True)
        crop.quantize(colors=64, method=Image.Quantize.FASTOCTREE,
                      dither=Image.Dither.NONE).save(dest, optimize=True)


def main():
    parents = sorted((OUT / str(PARENT_ZOOM)).glob('*/*.png'))
    if not parents:
        raise SystemExit(f'Existing z{PARENT_ZOOM} terrain tiles missing')
    coords = [(int(p.parent.name), int(p.stem)) for p in parents]
    xs, ys = [x for x,y in coords], [y for x,y in coords]
    left,bottom,_,_ = tile_bounds(PARENT_ZOOM,min(xs),max(ys))
    _,_,right,top = tile_bounds(PARENT_ZOOM,max(xs),min(ys))
    geo_bounds = transform_bounds('EPSG:3857','EPSG:4326',left,bottom,right,top,densify_pts=41)
    print(f'Existing terrain parents: {len(coords)}; target children: {len(coords)*4}')
    print('Searching PGC STAC for ArcticDEM COGs...')
    items = dem_items(geo_bounds)
    print('ArcticDEM source mosaics:', ', '.join(i['id'] for i in items))
    shutil.rmtree(OUT / str(TARGET_ZOOM), ignore_errors=True)
    with rasterio.Env(GDAL_DISABLE_READDIR_ON_OPEN='EMPTY_DIR',
        CPL_VSIL_CURL_ALLOWED_EXTENSIONS='tif', GDAL_HTTP_MULTIRANGE='YES',
        VSI_CACHE='TRUE', VSI_CACHE_SIZE=20_000_000):
        with ExitStack() as stack:
            sources=[]
            mad_sources=[]
            for item in items:
                url=item['assets']['dem']['href']
                sources.append(stack.enter_context(rasterio.open('/vsicurl/'+url)))
                mad=item.get('assets',{}).get('mad',{}).get('href')
                if mad:
                    mad_sources.append(stack.enter_context(rasterio.open('/vsicurl/'+mad)))
            source_crs=sources[0].crs
            for index,(x,y) in enumerate(coords,1):
                make_parent_children(sources,mad_sources,source_crs,x,y)
                if index%20==0 or index==len(coords):
                    print(f'Processed parent {index}/{len(coords)}',flush=True)
    (OUT/'ATTRIBUTION.txt').write_text(
        'Terrain overlay derived from ArcticDEM DEM Mosaics, Version 4.1, 10 m product.\n'
        'Dataset provided by the Polar Geospatial Center (PGC); accessed '+ACCESS_DATE+'.\n'
        'Citation: Porter, Claire, et al., 2023, “ArcticDEM, Version 4.1”, Harvard Dataverse, V1, '
        'https://doi.org/10.7910/DVN/3VDC4W, accessed '+ACCESS_DATE+'.\n'
        'License: Creative Commons Attribution 4.0 International (CC BY 4.0): '
        'https://creativecommons.org/licenses/by/4.0/.\n'
        'Modified product: z13 hillshade and unlabelled 20 m contours; 100 m contours emphasized.\n'
        'Pixels with published MAD >10 m were excluded in the source build where available. '
        'ArcticDEM is a digital surface model (DSM), not bare-earth terrain; provided as is, '
        'not for safety-critical navigation.\n', encoding='utf-8')
    print('Wrote z13 terrain tiles and attribution.')

if __name__=='__main__':
    main()
