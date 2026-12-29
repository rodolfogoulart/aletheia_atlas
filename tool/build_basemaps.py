#!/usr/bin/env python3
"""
Generates a single unified high-resolution (8192x4760) antique-engraved WebP
atlas of the Biblical World in Web Mercator (EPSG:3857) using Natural Earth
10m vector coastlines/lakes + 10m shaded relief raster (GRAY_HR_SR_OB_DR).

Outputs:
  - assets/basemaps/world_overview.webp        (2048x1190, instant frame-1 load)
  - assets/basemaps/tiles/tile_{c}_{r}.webp    (4x2 grid of 2048x2380 tiles = 8192x4760 total)
  - assets/basemaps/world_land_mask.png        (2048x1190 RGBA land=opaque, water=transparent,
                                                used to pixel-perfectly clip era empire fills to coastlines)
"""

import json
import math
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RAW_NE = ROOT / "tool" / "raw_data" / "natural_earth"
OUT_BASEMAPS = ROOT / "assets" / "basemaps"
OUT_TILES = OUT_BASEMAPS / "tiles"
OUT_BASEMAPS.mkdir(parents=True, exist_ok=True)
OUT_TILES.mkdir(parents=True, exist_ok=True)

Image.MAX_IMAGE_PIXELS = None  # allow reading 21600x10800 Natural Earth 10m GeoTIFF

WORLD_SPEC = {
    "id": "biblical_world",
    "width": 8192,
    "height": 4760,
    "overviewWidth": 2048,
    "overviewHeight": 1190,
    "tileCols": 4,
    "tileRows": 2,
    "minLon": 5.0,
    "maxLon": 56.0,
    "minLat": 22.0,
    "maxLat": 46.0,
}


def mercator_y(lat_deg: float) -> float:
    lat_rad = math.radians(lat_deg)
    return math.log(math.tan(math.pi / 4.0 + lat_rad / 2.0))


def load_relief_raster() -> np.ndarray | None:
    """Prefers 10m GRAY_HR_SR_OB_DR; falls back to 50m GRAY_50M_SR_OB if unavailable."""
    candidates = [
        (RAW_NE / "GRAY_HR_SR_OB_DR.zip", RAW_NE / "gray_10m"),
        (RAW_NE / "GRAY_50M_SR_OB.zip", RAW_NE / "gray_50m"),
    ]
    for zip_path, extract_dir in candidates:
        if not zip_path.exists():
            continue
        extract_dir.mkdir(exist_ok=True)
        tif_files = list(extract_dir.rglob("*.tif"))
        if not tif_files:
            print(f"[basemaps] Extracting {zip_path.name}...")
            with zipfile.ZipFile(zip_path, "r") as zf:
                for member in zf.namelist():
                    if member.lower().endswith(".tif"):
                        zf.extract(member, extract_dir)
            tif_files = list(extract_dir.rglob("*.tif"))
        if tif_files:
            print(f"[basemaps] Loading relief raster: {tif_files[0].name}")
            img = Image.open(tif_files[0]).convert("L")
            return np.asarray(img, dtype=np.float32) / 255.0
    print("[basemaps] No relief raster found; rendering flat fallback.")
    return None


def sample_relief_mercator(
    relief: np.ndarray,
    w_out: int,
    h_out: int,
    min_lon: float,
    max_lon: float,
    y_min: float,
    y_max: float,
) -> np.ndarray:
    h_src, w_src = relief.shape
    lons = np.linspace(min_lon, max_lon, w_out, dtype=np.float64)
    ys = np.linspace(y_max, y_min, h_out, dtype=np.float64)
    lats = np.degrees(2.0 * np.arctan(np.exp(ys)) - math.pi / 2.0)

    fx = (lons + 180.0) / 360.0 * (w_src - 1)
    fy = (90.0 - lats) / 180.0 * (h_src - 1)

    x0 = np.floor(fx).astype(np.int32)
    x1 = np.clip(x0 + 1, 0, w_src - 1)
    wx = (fx - x0)[None, :]

    y0 = np.floor(fy).astype(np.int32)
    y1 = np.clip(y0 + 1, 0, h_src - 1)
    wy = (fy - y0)[:, None]

    top = (
        relief[y0[:, None], x0[None, :]] * (1.0 - wx)
        + relief[y0[:, None], x1[None, :]] * wx
    )
    bot = (
        relief[y1[:, None], x0[None, :]] * (1.0 - wx)
        + relief[y1[:, None], x1[None, :]] * wx
    )
    return (top * (1.0 - wy) + bot * wy).astype(np.float32)


def load_polygons(geojson_path: Path, min_lon: float, max_lon: float, min_lat: float, max_lat: float):
    with geojson_path.open(encoding="utf-8") as f:
        gj = json.load(f)
    pad = 2.0
    polys = []
    for ft in gj.get("features", []):
        geom = ft.get("geometry")
        if not geom:
            continue
        t = geom["type"]
        raw_polys = [geom["coordinates"]] if t == "Polygon" else (
            geom["coordinates"] if t == "MultiPolygon" else []
        )
        for rings in raw_polys:
            outer = rings[0]
            xs = [p[0] for p in outer]
            ys = [p[1] for p in outer]
            if max(xs) < min_lon - pad or min(xs) > max_lon + pad:
                continue
            if max(ys) < min_lat - pad or min(ys) > max_lat + pad:
                continue
            polys.append(rings)
    return polys


def render_mask_from_polys(
    polys: list,
    w: int,
    h: int,
    min_lon: float,
    max_lon: float,
    y_min: float,
    y_max: float,
) -> Image.Image:
    lon_span = max_lon - min_lon
    y_span = y_max - y_min

    def to_px(lon: float, lat: float) -> tuple[float, float]:
        x = (lon - min_lon) / lon_span * w
        y = (y_max - mercator_y(max(-85.0, min(85.0, lat)))) / y_span * h
        return (x, y)

    mask = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask)
    for rings in polys:
        outer_px = [to_px(p[0], p[1]) for p in rings[0]]
        if len(outer_px) >= 3:
            draw.polygon(outer_px, fill=255)
        for hole in rings[1:]:
            hole_px = [to_px(p[0], p[1]) for p in hole]
            if len(hole_px) >= 3:
                draw.polygon(hole_px, fill=0)
    return mask


def render_region_rgb(
    land_polys: list,
    lake_polys: list,
    relief: np.ndarray | None,
    w: int,
    h: int,
    min_lon: float,
    max_lon: float,
    y_min: float,
    y_max: float,
    blur_radius: float,
    seed: int,
) -> tuple[Image.Image, np.ndarray]:
    land_img = render_mask_from_polys(land_polys, w, h, min_lon, max_lon, y_min, y_max)
    lake_img = render_mask_from_polys(lake_polys, w, h, min_lon, max_lon, y_min, y_max)

    land = np.asarray(land_img, dtype=np.float32) / 255.0
    lakes = np.asarray(lake_img, dtype=np.float32) / 255.0
    is_land = np.clip(land - lakes, 0.0, 1.0)

    coastal_blur = (
        np.asarray(land_img.filter(ImageFilter.GaussianBlur(radius=blur_radius)), dtype=np.float32)
        / 255.0
    )
    edge_blur = (
        np.asarray(
            Image.fromarray((is_land * 255).astype(np.uint8)).filter(ImageFilter.FIND_EDGES),
            dtype=np.float32,
        )
        / 255.0
    )

    if relief is not None:
        r = sample_relief_mercator(relief, w, h, min_lon, max_lon, y_min, y_max)
        r_land = np.clip((r - 0.50) * 1.55 + 0.55, 0.12, 1.0)
        r_sea = np.clip((r - 0.55) * 0.75 + 0.65, 0.35, 1.0)
    else:
        r_land = np.full((h, w), 0.75, dtype=np.float32)
        r_sea = np.full((h, w), 0.75, dtype=np.float32)

    # Warm antique parchment terrain + muted slate-blue sea
    land_low = np.array([178.0, 158.0, 130.0], dtype=np.float32)
    land_high = np.array([243.0, 236.0, 218.0], dtype=np.float32)
    land_rgb = land_low + (land_high - land_low) * r_land[:, :, None]

    sea_deep = np.array([181.0, 200.0, 213.0], dtype=np.float32)
    sea_shallow = np.array([216.0, 228.0, 234.0], dtype=np.float32)
    sea_t = np.clip(coastal_blur * 0.8 + (r_sea - 0.5) * 0.4, 0.0, 1.0)
    sea_rgb = sea_deep + (sea_shallow - sea_deep) * sea_t[:, :, None]

    rgb = sea_rgb * (1.0 - is_land[:, :, None]) + land_rgb * is_land[:, :, None]

    # Crisp engraved coastline ink
    ink = np.array([128.0, 112.0, 88.0], dtype=np.float32)
    edge_alpha = np.clip(edge_blur * 0.58, 0.0, 0.68)[:, :, None]
    rgb = rgb * (1.0 - edge_alpha) + ink * edge_alpha

    # Subtle paper grain
    rng = np.random.default_rng(seed)
    grain = rng.normal(0.0, 1.5, size=(h, w, 1)).astype(np.float32)
    rgb = np.clip(rgb + grain, 0.0, 255.0).astype(np.uint8)

    return Image.fromarray(rgb, mode="RGB"), is_land


def main():
    relief = load_relief_raster()
    min_lon, max_lon = WORLD_SPEC["minLon"], WORLD_SPEC["maxLon"]
    min_lat, max_lat = WORLD_SPEC["minLat"], WORLD_SPEC["maxLat"]
    y_min = mercator_y(min_lat)
    y_max = mercator_y(max_lat)

    print("[basemaps] Loading Natural Earth 10m land & lakes polygons...")
    land_polys = load_polygons(RAW_NE / "ne_10m_land.geojson", min_lon, max_lon, min_lat, max_lat)
    lake_polys = load_polygons(RAW_NE / "ne_10m_lakes.geojson", min_lon, max_lon, min_lat, max_lat)

    # 1. Overview (2048x1190) + Land Mask PNG for pixel-perfect coastal clipping
    ow, oh = WORLD_SPEC["overviewWidth"], WORLD_SPEC["overviewHeight"]
    print(f"[basemaps] Rendering overview ({ow}x{oh}) + land mask...")
    overview_img, is_land = render_region_rgb(
        land_polys, lake_polys, relief, ow, oh, min_lon, max_lon, y_min, y_max,
        blur_radius=12.0, seed=42,
    )
    overview_path = OUT_BASEMAPS / "world_overview.webp"
    overview_img.save(overview_path, format="WEBP", quality=86, method=4)
    print(f"[basemaps] Saved {overview_path.name} ({overview_path.stat().st_size / 1024:.1f} KB)")

    # Save RGBA land mask (white opaque on land, transparent on sea/lakes)
    alpha = (is_land * 255).astype(np.uint8)
    mask_rgba = np.zeros((oh, ow, 4), dtype=np.uint8)
    mask_rgba[:, :, 0] = 255
    mask_rgba[:, :, 1] = 255
    mask_rgba[:, :, 2] = 255
    mask_rgba[:, :, 3] = alpha
    mask_path = OUT_BASEMAPS / "world_land_mask.png"
    Image.fromarray(mask_rgba, mode="RGBA").save(mask_path, format="PNG", optimize=True)
    print(f"[basemaps] Saved {mask_path.name} ({mask_path.stat().st_size / 1024:.1f} KB)")

    # 2. High-res 4x2 tile grid (each 2048x2380 -> 8192x4760 total!)
    cols, rows = WORLD_SPEC["tileCols"], WORLD_SPEC["tileRows"]
    tw = WORLD_SPEC["width"] // cols
    th = WORLD_SPEC["height"] // rows
    lon_step = (max_lon - min_lon) / cols
    y_step = (y_max - y_min) / rows

    total_tile_bytes = 0
    for r in range(rows):
        # Row 0 is top (north: y_max down to y_max - y_step)
        ty_max = y_max - r * y_step
        ty_min = y_max - (r + 1) * y_step
        for c in range(cols):
            t_min_lon = min_lon + c * lon_step
            t_max_lon = min_lon + (c + 1) * lon_step
            print(f"[basemaps] Rendering tile ({c},{r}) {tw}x{th}...")
            tile_img, _ = render_region_rgb(
                land_polys, lake_polys, relief, tw, th,
                t_min_lon, t_max_lon, ty_min, ty_max,
                blur_radius=28.0, seed=100 + r * 10 + c,
            )
            tile_path = OUT_TILES / f"tile_{c}_{r}.webp"
            tile_img.save(tile_path, format="WEBP", quality=85, method=4)
            sz = tile_path.stat().st_size
            total_tile_bytes += sz
            print(f"           -> {tile_path.name} ({sz / 1024:.1f} KB)")

    # Remove legacy 2-map files if present
    for legacy in ("holy_land.webp", "biblical_world.webp"):
        p = OUT_BASEMAPS / legacy
        if p.exists():
            p.unlink()

    total_mb = (
        overview_path.stat().st_size + mask_path.stat().st_size + total_tile_bytes
    ) / (1024 * 1024)
    print(f"[basemaps] Total basemap bundle size: {total_mb:.2f} MB")


if __name__ == "__main__":
    main()
