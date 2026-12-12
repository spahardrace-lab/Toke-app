#!/usr/bin/env python3
"""Build local shaded-relief/contour tiles from ArcticDEM 10 m mosaic v4.1.

The source is public CC BY 4.0 data served as Cloud-Optimized GeoTIFFs by the
Polar Geospatial Center. This script reads only the COG byte ranges covering the
route area through GDAL /vsicurl; it does not download the multi-gigabyte source
tiles in full. This base renderer builds z7-z12; use build_offline_topography_high_zoom.py to extend the bundled terrain coverage to z13.

Requires rasterio, numpy, contourpy and Pillow.
"""
from __future__ import annotations
import json
import math
import shutil
import urllib.parse
import urllib.request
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
BASE = ROOT / 'assets' / 'offline_map'
OUT = ROOT / 'assets' / 'offline_topography'
ZOOM = 12
TILE_SIZE = 256
RADIUS = 6378137.0
WORLD = 2 * math.pi * RADIUS
COLLECTION = 'arcticdem-mosaics-v4.1-10m'
STAC_SEARCH = 'https://stac.pgc.umn.edu/api/v1/search'
ACCESS_DATE = '2026-11-30'


def tile_bounds(z: int, x0: int, y0: int, x1: int, y1: int):
    size = WORLD / (1 << z)
    left = x0 * size - WORLD / 2
    right = (x1 + 1) * size - WORLD / 2
    top = WORLD / 2 - y0 * size
    bottom = WORLD / 2 - (y1 + 1) * size
    return left, bottom, right, top


def get_dem_items(geo_bounds):
    query = urllib.parse.urlencode({
        'collections': COLLECTION,
        'bbox': ','.join(f'{v:.8f}' for v in geo_bounds),
        'limit': '100',
    })
    request = urllib.request.Request(
        STAC_SEARCH + '?' + query,
        headers={'User-Agent': 'TOKE offline topography builder'})
    with urllib.request.urlopen(request, timeout=60) as response:
        data = json.load(response)
    items = [f for f in data.get('features', []) if f.get('assets', {}).get('dem', {}).get('href')]
    if not items:
        raise RuntimeError('PGC ArcticDEM 10 m coverage not found for this route area')
    return items


def remove_small_invalids(dem, nodata):
    valid = np.isfinite(dem) & (dem != nodata) & (dem > 35) & (dem < 350)
    ratio = float(valid.mean())
    if ratio < 0.95:
        raise RuntimeError(f'ArcticDEM valid coverage too low: {ratio:.1%}')
    if not valid.all():
        # There are sparse voids and isolated photogrammetric outliers. Replace
        # each from nearby valid samples so they cannot create false contours.
        for row, col in np.argwhere(~valid):
            value = None
            for radius in (1, 2, 4, 8, 16):
                ya, yb = max(0, row - radius), min(dem.shape[0], row + radius + 1)
                xa, xb = max(0, col - radius), min(dem.shape[1], col + radius + 1)
                nearby = dem[ya:yb, xa:xb]
                ok = np.isfinite(nearby) & (nearby != nodata) & (nearby > 35) & (nearby < 350)
                if ok.any():
                    value = float(np.median(nearby[ok]))
                    break
            if value is not None:
                dem[row, col] = value
            else:
                dem[row, col] = float(np.median(dem[valid]))
    return ratio


def main():
    zdir = BASE / str(ZOOM)
    base_tiles = list(zdir.glob('*/*.png'))
    if not base_tiles:
        raise SystemExit(f'Base map tiles missing: {zdir}')
    xs = [int(p.parent.name) for p in base_tiles]
    ys = [int(p.stem) for p in base_tiles]
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    left, bottom, right, top = tile_bounds(ZOOM, x0, y0, x1, y1)
    width, height = (x1 - x0 + 1) * TILE_SIZE, (y1 - y0 + 1) * TILE_SIZE
    geo_bounds = transform_bounds('EPSG:3857', 'EPSG:4326', left, bottom, right, top,
                                  densify_pts=41)
    src_bounds = transform_bounds('EPSG:3857', 'EPSG:3413', left, bottom, right, top,
                                  densify_pts=41)
    print(f'Coverage: z{ZOOM} x{x0}–{x1}, y{y0}–{y1}; output {width}x{height}')
    print('Searching PGC STAC for only the DEM tiles intersecting this area...')
    items = get_dem_items(geo_bounds)
    print('ArcticDEM source tiles:', ', '.join(item['id'] for item in items))

    # The COGs are 100 km mosaics. Reading a cropped merge at 20 m uses HTTP
    # range requests; it never saves the full ~2 GB of source tiles locally.
    with rasterio.Env(
        GDAL_DISABLE_READDIR_ON_OPEN='EMPTY_DIR',
        CPL_VSIL_CURL_ALLOWED_EXTENSIONS='tif',
        GDAL_HTTP_MULTIRANGE='YES',
        VSI_CACHE='TRUE',
        VSI_CACHE_SIZE=50_000_000,
    ):
        with ExitStack() as stack:
            sources = []
            for item in items:
                url = item['assets']['dem']['href']
                sources.append(stack.enter_context(rasterio.open('/vsicurl/' + url)))
            source_crs = sources[0].crs
            if any(ds.crs != source_crs for ds in sources):
                raise RuntimeError('PGC source COGs use inconsistent projections')
            mosaic, src_transform = merge(
                sources, bounds=src_bounds, res=(20, 20), nodata=-9999.0,
                dtype='float32', method='first')
            src = mosaic[0]
            del mosaic
            # Use PGC's per-pixel median absolute deviation (MAD) as a quality
            # check. Extreme disagreement (>10 m) is masked before reprojection.
            mad_sources = [stack.enter_context(
                rasterio.open('/vsicurl/' + item['assets']['mad']['href']))
                for item in items if item.get('assets', {}).get('mad', {}).get('href')]
            if mad_sources:
                mad_mosaic, mad_transform = merge(
                    mad_sources, bounds=src_bounds, res=(20, 20), nodata=-9999.0,
                    dtype='float32', method='first')
                if mad_mosaic.shape != (1, *src.shape) or mad_transform != src_transform:
                    raise RuntimeError('ArcticDEM MAD grid does not match the height grid')
                mad = mad_mosaic[0]
                bad_quality = (mad != -9999.0) & (mad > 10.0)
                print(f'Masked high-MAD samples: {int(bad_quality.sum())}')
                src[bad_quality] = -9999.0
                del mad, mad_mosaic, bad_quality
            dem = np.full((height, width), -9999.0, dtype=np.float32)
            dst_transform = from_bounds(left, bottom, right, top, width, height)
            reproject(
                source=src, destination=dem,
                src_transform=src_transform, src_crs=source_crs, src_nodata=-9999.0,
                dst_transform=dst_transform, dst_crs='EPSG:3857', dst_nodata=-9999.0,
                resampling=Resampling.bilinear, num_threads=2)
            del src

    valid_ratio = remove_small_invalids(dem, -9999.0)
    print(f'Valid DEM coverage: {valid_ratio:.3%}; height range {dem.min():.1f}–{dem.max():.1f} m')
    pixel = (right - left) / width

    lo = math.floor(float(dem.min()) / 20) * 20
    hi = math.ceil(float(dem.max()) / 20) * 20
    contour_levels = np.arange(lo, hi + 1, 20, dtype=float)

    # Extract contours tile-by-tile with a one-pixel halo. This keeps the
    # 10 m-source processing below the memory limit while maintaining seams.
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True, exist_ok=True)
    dark = np.array([108, 123, 105], dtype=np.float32)
    light = np.array([220, 215, 187], dtype=np.float32)
    for p in base_tiles:
        x, y = int(p.parent.name), int(p.stem)
        col, row = (x - x0) * TILE_SIZE, (y - y0) * TILE_SIZE
        # One pixel of context on all sides keeps hillshade continuous at seams.
        xa, xb = max(0, col - 1), min(width, col + TILE_SIZE + 1)
        ya, yb = max(0, row - 1), min(height, row + TILE_SIZE + 1)
        patch = dem[ya:yb, xa:xb]
        center_y = top - (row + TILE_SIZE / 2) * pixel
        lat = math.degrees(2 * math.atan(math.exp(center_y / RADIUS)) - math.pi / 2)
        ground_pixel = pixel * math.cos(math.radians(lat))
        dz_south = np.gradient(patch, axis=0) / ground_pixel
        dz_east = np.gradient(patch, axis=1) / ground_pixel
        dz_north = -dz_south
        slope = np.arctan(np.hypot(dz_east, dz_north))
        aspect = np.arctan2(dz_north, -dz_east)
        azimuth, altitude = math.radians(315), math.radians(45)
        shade = (math.sin(altitude) * np.cos(slope) +
                 math.cos(altitude) * np.sin(slope) * np.cos(azimuth - aspect))
        shade = np.clip((shade + 1) / 2, 0, 1)
        # Crop away the one-pixel gradient halo.
        oy, ox = row - ya, col - xa
        shade = shade[oy:oy + TILE_SIZE, ox:ox + TILE_SIZE]
        rgb = dark[None, None, :] + (light - dark)[None, None, :] * shade[:, :, None]
        rgba = np.empty((TILE_SIZE, TILE_SIZE, 4), dtype=np.uint8)
        rgba[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
        rgba[:, :, 3] = 34
        tile = Image.fromarray(rgba, 'RGBA')
        draw = ImageDraw.Draw(tile, 'RGBA')
        generator = contourpy.contour_generator(z=patch, name='serial',
                                               line_type='Separate')
        for level in contour_levels:
            major = int(level) % 100 == 0
            color = (69, 65, 49, 185) if major else (78, 74, 57, 120)
            stroke = 2 if major else 1
            for line in generator.lines(float(level)):
                if len(line) > 1:
                    points = [(float(px - ox), float(py - oy)) for px, py in line]
                    draw.line(points, fill=color, width=stroke, joint='curve')
        del generator
        dest = OUT / str(ZOOM) / str(x) / f'{y}.png'
        dest.parent.mkdir(parents=True, exist_ok=True)
        tile.quantize(colors=64, method=Image.Quantize.FASTOCTREE,
                      dither=Image.Dither.NONE).save(dest, optimize=True)
    del dem
    print(f'Wrote z{ZOOM}: {len(base_tiles)} terrain tiles')

    # Make smaller levels from the exact same XYZ tile matrix.
    for z in range(ZOOM - 1, 6, -1):
        children = list((OUT / str(z + 1)).glob('*/*.png'))
        made = set()
        for child in children:
            cx, cy = int(child.parent.name), int(child.stem)
            px, py = cx // 2, cy // 2
            if (px, py) in made:
                continue
            made.add((px, py))
            canvas = Image.new('RGBA', (512, 512), (0, 0, 0, 0))
            for ox, oy in ((0, 0), (1, 0), (0, 1), (1, 1)):
                cp = OUT / str(z + 1) / str(px * 2 + ox) / f'{py * 2 + oy}.png'
                if cp.exists():
                    with Image.open(cp) as src:
                        canvas.alpha_composite(src.convert('RGBA'), (ox * 256, oy * 256))
            dest = OUT / str(z) / str(px) / f'{py}.png'
            dest.parent.mkdir(parents=True, exist_ok=True)
            canvas.resize((256, 256), Image.Resampling.LANCZOS).quantize(
                colors=64, method=Image.Quantize.FASTOCTREE,
                dither=Image.Dither.NONE).save(dest, optimize=True)
        print(f'Wrote z{z}: {len(made)} overview tiles')

    (OUT / 'ATTRIBUTION.txt').write_text(
        'Terrain overlay derived from ArcticDEM DEM Mosaics, Version 4.1, 10 m product.\n'
        'Dataset provided by the Polar Geospatial Center (PGC); accessed ' + ACCESS_DATE + '.\n'
        'Citation: Porter, Claire, et al., 2023, “ArcticDEM, Version 4.1”, Harvard Dataverse, V1, '
        'https://doi.org/10.7910/DVN/3VDC4W, accessed ' + ACCESS_DATE + '.\n'
        'License: Creative Commons Attribution 4.0 International (CC BY 4.0): '
        'https://creativecommons.org/licenses/by/4.0/.\n'
        'Modified product: local hillshade and unlabelled 20 m contours; 100 m contours emphasized.\n'
        'Pixels with published MAD >10 m were excluded and locally interpolated to avoid false contours.\n'
        'ArcticDEM is a digital surface model (DSM), not a bare-earth terrain model. Source heights '
        'are referenced to the WGS84 ellipsoid; no absolute elevation labels are shown. A 10 m '
        'posting is not a guarantee of 10 m vertical accuracy. Data are provided as is and are '
        'for route orientation, not safety-critical navigation.\n',
        encoding='utf-8')
    print('Attribution written:', OUT / 'ATTRIBUTION.txt')


if __name__ == '__main__':
    main()
