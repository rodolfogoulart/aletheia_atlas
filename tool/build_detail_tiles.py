#!/usr/bin/env python3
"""
Generates Level-2 ultra-detail SRTM z=10 3D relief tiles (7680x8192 across 3x3 tiles)
covering the Holy Land, Levant, Sinai, and Nile Delta (30.5..37.5E, 28.0..34.5N),
plus upgrades world_land_mask.png to 4096x2380 for razor-sharp coastal clipping at deep zoom.

Outputs:
  - assets/basemaps/tiles_detail/tile_{c}_{r}.webp  (3x3 grid of 2560x2730 = 7680x8192)
  - assets/basemaps/world_land_mask.png             (4096x2380 RGBA coastal clip mask)
"""

import concurrent.futures
import math
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image

from build_basemaps import (
    RAW_NE,
    OUT_BASEMAPS,
    WORLD_SPEC,
    load_polygons,
    mercator_y,
    lonlat_to_tile_xy,
    render_mask_from_polys,
    render_srtm_region,
)

ROOT = Path(__file__).resolve().parent.parent
RAW_SRTM_Z10 = ROOT / "tool" / "raw_data" / "srtm_z10"
OUT_DETAIL = OUT_BASEMAPS / "tiles_detail"
RAW_SRTM_Z10.mkdir(parents=True, exist_ok=True)
OUT_DETAIL.mkdir(parents=True, exist_ok=True)

DETAIL_SPEC = {
    "id": "holy_land_detail",
    "width": 7680,
    "height": 8190,
    "tileCols": 6,
    "tileRows": 6,
    "minLon": 30.5,
    "maxLon": 37.5,
    "minLat": 28.0,
    "maxLat": 34.5,
}

SRTM_ZOOM = 10


def fetch_z10_tile(args: tuple[int, int, int]) -> tuple[int, int, Path | None]:
    z, x, y = args
    dest = RAW_SRTM_Z10 / f"{z}_{x}_{y}.png"
    if dest.exists() and dest.stat().st_size > 100:
        return x, y, dest
    url = f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "AletheiaAtlasBuilder/0.3"})
        with urllib.request.urlopen(req, timeout=20) as resp:
            dest.write_bytes(resp.read())
        return x, y, dest
    except Exception as exc:
        print(f"[srtm-z10] Warning tile {z}/{x}/{y}: {exc}")
        return x, y, None


def load_z10_elevation_grid() -> tuple[np.ndarray, float, float, float, float]:
    min_lon, max_lon = DETAIL_SPEC["minLon"], DETAIL_SPEC["maxLon"]
    min_lat, max_lat = DETAIL_SPEC["minLat"], DETAIL_SPEC["maxLat"]

    tx_min_f, ty_min_f = lonlat_to_tile_xy(min_lon, max_lat, SRTM_ZOOM)
    tx_max_f, ty_max_f = lonlat_to_tile_xy(max_lon, min_lat, SRTM_ZOOM)

    x0, x1 = math.floor(tx_min_f), math.floor(tx_max_f)
    y0, y1 = math.floor(ty_min_f), math.floor(ty_max_f)

    tasks = [(SRTM_ZOOM, x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)]
    print(f"[srtm-z10] Fetching/loading {len(tasks)} Terrarium z={SRTM_ZOOM} elevation tiles...")

    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
        results = list(pool.map(fetch_z10_tile, tasks))

    cols = x1 - x0 + 1
    rows = y1 - y0 + 1
    grid = np.zeros((rows * 256, cols * 256), dtype=np.float32)

    for x, y, path in results:
        if path is None:
            continue
        rgb = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)
        elev = (rgb[:, :, 0] * 256.0 + rgb[:, :, 1] + rgb[:, :, 2] / 256.0) - 32768.0
        gx = (x - x0) * 256
        gy = (y - y0) * 256
        grid[gy : gy + 256, gx : gx + 256] = elev

    px_left = (tx_min_f - x0) * 256.0
    px_right = (tx_max_f - x0) * 256.0
    px_top = (ty_min_f - y0) * 256.0
    px_bottom = (ty_max_f - y0) * 256.0
    print(
        f"[srtm-z10] Stitched native z=10 elevation grid: "
        f"{int(px_right - px_left)}x{int(px_bottom - px_top)} pixels "
        f"(min={grid.min():.0f}m, max={grid.max():.0f}m)"
    )
    return grid, px_left, px_right, px_top, px_bottom


def upgrade_world_land_mask():
    """Upgrades world_land_mask.png to 4096x2380 for razor-sharp coastal clipping."""
    w, h = 4096, 2380
    min_lon, max_lon = WORLD_SPEC["minLon"], WORLD_SPEC["maxLon"]
    min_lat, max_lat = WORLD_SPEC["minLat"], WORLD_SPEC["maxLat"]
    y_min, y_max = mercator_y(min_lat), mercator_y(max_lat)

    print(f"[mask] Rendering high-res coastal land mask ({w}x{h})...")
    land_polys = load_polygons(RAW_NE / "ne_10m_land.geojson", min_lon, max_lon, min_lat, max_lat)
    lake_polys = load_polygons(RAW_NE / "ne_10m_lakes.geojson", min_lon, max_lon, min_lat, max_lat)

    land_img = render_mask_from_polys(land_polys, w, h, min_lon, max_lon, y_min, y_max)
    lake_img = render_mask_from_polys(lake_polys, w, h, min_lon, max_lon, y_min, y_max)
    land = np.asarray(land_img, dtype=np.float32) / 255.0
    lakes = np.asarray(lake_img, dtype=np.float32) / 255.0
    is_land = np.clip(land - lakes, 0.0, 1.0)

    mask_rgba = np.zeros((h, w, 4), dtype=np.uint8)
    mask_rgba[:, :, 0:3] = 255
    mask_rgba[:, :, 3] = (is_land * 255).astype(np.uint8)
    mask_path = OUT_BASEMAPS / "world_land_mask.png"
    Image.fromarray(mask_rgba, mode="RGBA").save(mask_path, format="PNG", optimize=True)
    print(f"[mask] Saved {mask_path.name} ({mask_path.stat().st_size / 1024:.1f} KB)")


def main():
    upgrade_world_land_mask()

    elev_grid, px_l, px_r, px_t, px_b = load_z10_elevation_grid()
    min_lon, max_lon = DETAIL_SPEC["minLon"], DETAIL_SPEC["maxLon"]
    min_lat, max_lat = DETAIL_SPEC["minLat"], DETAIL_SPEC["maxLat"]
    y_min, y_max = mercator_y(min_lat), mercator_y(max_lat)

    land_polys = load_polygons(RAW_NE / "ne_10m_land.geojson", min_lon, max_lon, min_lat, max_lat)
    lake_polys = load_polygons(RAW_NE / "ne_10m_lakes.geojson", min_lon, max_lon, min_lat, max_lat)

    cols, rows = DETAIL_SPEC["tileCols"], DETAIL_SPEC["tileRows"]
    tw = DETAIL_SPEC["width"] // cols
    th = DETAIL_SPEC["height"] // rows
    lon_step = (max_lon - min_lon) / cols
    y_step = (y_max - y_min) / rows
    px_x_step = (px_r - px_l) / cols
    px_y_step = (px_b - px_t) / rows

    total_bytes = 0
    for r in range(rows):
        ty_max = y_max - r * y_step
        ty_min = y_max - (r + 1) * y_step
        t_px_t = px_t + r * px_y_step
        t_px_b = px_t + (r + 1) * px_y_step
        for c in range(cols):
            t_min_lon = min_lon + c * lon_step
            t_max_lon = min_lon + (c + 1) * lon_step
            t_px_l = px_l + c * px_x_step
            t_px_r = px_l + (c + 1) * px_x_step

            print(f"[detail] Rendering SRTM z=10 tile ({c},{r}) {tw}x{th}...")
            tile_img, _ = render_srtm_region(
                land_polys, lake_polys, elev_grid, tw, th,
                t_min_lon, t_max_lon, ty_min, ty_max,
                t_px_l, t_px_r, t_px_t, t_px_b,
                blur_radius=44.0, cell_size_m=130.0, seed=500 + r * 10 + c,
            )
            tile_path = OUT_DETAIL / f"tile_{c}_{r}.webp"
            tile_img.save(tile_path, format="WEBP", quality=88, method=4)
            sz = tile_path.stat().st_size
            total_bytes += sz
            print(f"         -> {tile_path.name} ({sz / 1024:.1f} KB)")

    print(f"[detail] Total Level-2 detail tiles size: {total_bytes / (1024 * 1024):.2f} MB")


if __name__ == "__main__":
    main()
