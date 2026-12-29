#!/usr/bin/env python3
"""
Generates a high-resolution (10240x5952) 3D-shaded antique cartographic WebP
atlas of the Biblical World in Web Mercator (EPSG:3857) using:
  - Real NASA SRTM + ETOPO1 elevation/bathymetry (AWS Open Data Mapzen Terrarium, z=8)
  - Natural Earth 10m vector coastlines & lakes (Public Domain)

Outputs:
  - assets/basemaps/world_overview.webp        (2048x1190, instant frame-1 load)
  - assets/basemaps/tiles/tile_{c}_{r}.webp    (4x2 grid of 2560x2976 tiles = 10240x5952 total)
  - assets/basemaps/world_land_mask.png        (2048x1190 RGBA coastal clip mask)
"""

import concurrent.futures
import json
import math
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RAW_NE = ROOT / "tool" / "raw_data" / "natural_earth"
RAW_SRTM = ROOT / "tool" / "raw_data" / "srtm_z8"
OUT_BASEMAPS = ROOT / "assets" / "basemaps"
OUT_TILES = OUT_BASEMAPS / "tiles"

RAW_SRTM.mkdir(parents=True, exist_ok=True)
OUT_BASEMAPS.mkdir(parents=True, exist_ok=True)
OUT_TILES.mkdir(parents=True, exist_ok=True)

WORLD_SPEC = {
    "id": "biblical_world",
    "width": 10240,
    "height": 5952,
    "overviewWidth": 2048,
    "overviewHeight": 1190,
    "tileCols": 4,
    "tileRows": 2,
    "minLon": 5.0,
    "maxLon": 56.0,
    "minLat": 22.0,
    "maxLat": 46.0,
}

SRTM_ZOOM = 8


def mercator_y(lat_deg: float) -> float:
    lat_rad = math.radians(lat_deg)
    return math.log(math.tan(math.pi / 4.0 + lat_rad / 2.0))


def lonlat_to_tile_xy(lon: float, lat: float, z: int) -> tuple[float, float]:
    n = 2.0 ** z
    x = (lon + 180.0) / 360.0 * n
    lat_rad = math.radians(lat)
    y = (1.0 - math.log(math.tan(lat_rad) + 1.0 / math.cos(lat_rad)) / math.pi) / 2.0 * n
    return x, y


def fetch_terrarium_tile(args: tuple[int, int, int]) -> tuple[int, int, Path | None]:
    z, x, y = args
    dest = RAW_SRTM / f"{z}_{x}_{y}.png"
    if dest.exists() and dest.stat().st_size > 100:
        return x, y, dest
    url = f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "AletheiaAtlasBuilder/0.2"})
        with urllib.request.urlopen(req, timeout=20) as resp:
            dest.write_bytes(resp.read())
        return x, y, dest
    except Exception as exc:
        print(f"[srtm] Warning tile {z}/{x}/{y}: {exc}")
        return x, y, None


def load_srtm_elevation_grid() -> tuple[np.ndarray, float, float, float, float]:
    """Downloads & stitches AWS Terrarium z=8 tiles covering the Biblical World."""
    min_lon, max_lon = WORLD_SPEC["minLon"], WORLD_SPEC["maxLon"]
    min_lat, max_lat = WORLD_SPEC["minLat"], WORLD_SPEC["maxLat"]

    tx_min_f, ty_min_f = lonlat_to_tile_xy(min_lon, max_lat, SRTM_ZOOM)
    tx_max_f, ty_max_f = lonlat_to_tile_xy(max_lon, min_lat, SRTM_ZOOM)

    x0, x1 = math.floor(tx_min_f), math.floor(tx_max_f)
    y0, y1 = math.floor(ty_min_f), math.floor(ty_max_f)

    tasks = [(SRTM_ZOOM, x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)]
    print(f"[srtm] Fetching/loading {len(tasks)} Terrarium z={SRTM_ZOOM} elevation tiles...")

    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
        results = list(pool.map(fetch_terrarium_tile, tasks))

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

    # Exact fractional pixel coordinates of WORLD_SPEC inside the stitched Web Mercator grid
    px_left = (tx_min_f - x0) * 256.0
    px_right = (tx_max_f - x0) * 256.0
    px_top = (ty_min_f - y0) * 256.0
    px_bottom = (ty_max_f - y0) * 256.0
    print(
        f"[srtm] Stitched real elevation grid: {int(px_right - px_left)}x{int(px_bottom - px_top)} "
        f"native SRTM pixels (min={grid.min():.0f}m, max={grid.max():.0f}m)"
    )
    return grid, px_left, px_right, px_top, px_bottom


def sample_grid_bilinear(
    grid: np.ndarray,
    w_out: int,
    h_out: int,
    px_left: float,
    px_right: float,
    px_top: float,
    px_bottom: float,
) -> np.ndarray:
    h_src, w_src = grid.shape
    fx = np.linspace(px_left, px_right, w_out, dtype=np.float64)
    fy = np.linspace(px_top, px_bottom, h_out, dtype=np.float64)

    x0 = np.clip(np.floor(fx).astype(np.int32), 0, w_src - 1)
    x1 = np.clip(x0 + 1, 0, w_src - 1)
    wx = (fx - x0)[None, :]

    y0 = np.clip(np.floor(fy).astype(np.int32), 0, h_src - 1)
    y1 = np.clip(y0 + 1, 0, h_src - 1)
    wy = (fy - y0)[:, None]

    top = grid[y0[:, None], x0[None, :]] * (1.0 - wx) + grid[y0[:, None], x1[None, :]] * wx
    bot = grid[y1[:, None], x0[None, :]] * (1.0 - wx) + grid[y1[:, None], x1[None, :]] * wx
    return (top * (1.0 - wy) + bot * wy).astype(np.float32)


def compute_multidirectional_hillshade(elev: np.ndarray, cell_size_m: float, z_factor: float = 3.2) -> np.ndarray:
    """Swiss-style multi-directional 3D hillshade for crisp sculpted terrain relief."""
    dy, dx = np.gradient(elev * z_factor, cell_size_m)
    slope = np.arctan(np.hypot(dx, dy))
    aspect = np.arctan2(-dx, dy)

    # Primary NW sun (315 deg, alt 42 deg) + secondary W (270 deg) + N (10 deg) fill
    lights = [
        (315.0, 42.0, 0.62),
        (275.0, 32.0, 0.23),
        (10.0, 50.0, 0.15),
    ]
    hs = np.zeros_like(elev, dtype=np.float32)
    for az_deg, alt_deg, weight in lights:
        az = math.radians(az_deg)
        zen = math.radians(90.0 - alt_deg)
        shade = np.cos(zen) * np.cos(slope) + np.sin(zen) * np.sin(slope) * np.cos(az - aspect)
        hs += np.clip(shade, 0.0, 1.0) * weight
    return np.clip(hs, 0.0, 1.0)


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


def render_srtm_region(
    land_polys: list,
    lake_polys: list,
    elev_grid: np.ndarray,
    w: int,
    h: int,
    min_lon: float,
    max_lon: float,
    y_min: float,
    y_max: float,
    px_left: float,
    px_right: float,
    px_top: float,
    px_bottom: float,
    blur_radius: float,
    cell_size_m: float,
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

    # Sample real SRTM elevation (in meters)
    elev = sample_grid_bilinear(elev_grid, w, h, px_left, px_right, px_top, px_bottom)
    hs = compute_multidirectional_hillshade(elev, cell_size_m=cell_size_m, z_factor=3.4)

    # Hypsometric parchment tinting based on real elevation (meters)
    # Stops: -420m (Dead Sea rift), 0m (coast), 350m (low hills), 1100m (highlands), 2400m+ (peaks)
    elev_stops = np.array([-420.0, 0.0, 350.0, 1100.0, 2400.0, 4200.0], dtype=np.float32)
    r_stops = np.array([224.0, 238.0, 232.0, 217.0, 206.0, 232.0], dtype=np.float32)
    g_stops = np.array([210.0, 231.0, 221.0, 201.0, 193.0, 228.0], dtype=np.float32)
    b_stops = np.array([183.0, 210.0, 195.0, 173.0, 172.0, 220.0], dtype=np.float32)

    base_r = np.interp(elev, elev_stops, r_stops)
    base_g = np.interp(elev, elev_stops, g_stops)
    base_b = np.interp(elev, elev_stops, b_stops)
    hypso_rgb = np.stack([base_r, base_g, base_b], axis=-1)

    # Modulate hypsometric parchment with 3D hillshade (centered around ~0.68)
    shade_factor = np.clip(0.54 + hs * 0.64, 0.42, 1.14)[:, :, None]
    land_rgb = np.clip(hypso_rgb * shade_factor, 0.0, 255.0)

    # Sea bathymetry (ETOPO1 real depth + subtle coastal shelf highlight)
    depth_t = np.clip((-elev) / 2800.0, 0.0, 1.0)
    sea_shallow = np.array([212.0, 226.0, 233.0], dtype=np.float32)
    sea_deep = np.array([170.0, 192.0, 208.0], dtype=np.float32)
    sea_rgb = sea_shallow * (1.0 - depth_t[:, :, None]) + sea_deep * depth_t[:, :, None]
    # Add gentle coastal shelf glow
    sea_rgb = sea_rgb * (1.0 - coastal_blur[:, :, None] * 0.25) + sea_shallow * (coastal_blur[:, :, None] * 0.25)

    # Composite land over sea/lakes
    rgb = sea_rgb * (1.0 - is_land[:, :, None]) + land_rgb * is_land[:, :, None]

    # Crisp engraved coastline ink
    ink = np.array([120.0, 104.0, 82.0], dtype=np.float32)
    edge_alpha = np.clip(edge_blur * 0.56, 0.0, 0.65)[:, :, None]
    rgb = rgb * (1.0 - edge_alpha) + ink * edge_alpha

    # Very subtle antique paper texture
    rng = np.random.default_rng(seed)
    grain = rng.normal(0.0, 1.2, size=(h, w, 1)).astype(np.float32)
    rgb = np.clip(rgb + grain, 0.0, 255.0).astype(np.uint8)

    return Image.fromarray(rgb, mode="RGB"), is_land


def main():
    elev_grid, px_l, px_r, px_t, px_b = load_srtm_elevation_grid()
    min_lon, max_lon = WORLD_SPEC["minLon"], WORLD_SPEC["maxLon"]
    min_lat, max_lat = WORLD_SPEC["minLat"], WORLD_SPEC["maxLat"]
    y_min = mercator_y(min_lat)
    y_max = mercator_y(max_lat)

    print("[basemaps] Loading Natural Earth 10m land & lakes polygons...")
    land_polys = load_polygons(RAW_NE / "ne_10m_land.geojson", min_lon, max_lon, min_lat, max_lat)
    lake_polys = load_polygons(RAW_NE / "ne_10m_lakes.geojson", min_lon, max_lon, min_lat, max_lat)

    # 1. Overview (2048x1190) + Land Mask PNG
    ow, oh = WORLD_SPEC["overviewWidth"], WORLD_SPEC["overviewHeight"]
    print(f"[basemaps] Rendering SRTM 3D overview ({ow}x{oh}) + land mask...")
    overview_img, is_land = render_srtm_region(
        land_polys, lake_polys, elev_grid, ow, oh,
        min_lon, max_lon, y_min, y_max,
        px_l, px_r, px_t, px_b,
        blur_radius=12.0, cell_size_m=2200.0, seed=42,
    )
    overview_path = OUT_BASEMAPS / "world_overview.webp"
    overview_img.save(overview_path, format="WEBP", quality=88, method=4)
    print(f"[basemaps] Saved {overview_path.name} ({overview_path.stat().st_size / 1024:.1f} KB)")

    alpha = (is_land * 255).astype(np.uint8)
    mask_rgba = np.zeros((oh, ow, 4), dtype=np.uint8)
    mask_rgba[:, :, 0:3] = 255
    mask_rgba[:, :, 3] = alpha
    mask_path = OUT_BASEMAPS / "world_land_mask.png"
    Image.fromarray(mask_rgba, mode="RGBA").save(mask_path, format="PNG", optimize=True)
    print(f"[basemaps] Saved {mask_path.name} ({mask_path.stat().st_size / 1024:.1f} KB)")

    # 2. High-res 4x2 tile grid (each 2560x2976 -> 10240x5952 total!)
    cols, rows = WORLD_SPEC["tileCols"], WORLD_SPEC["tileRows"]
    tw = WORLD_SPEC["width"] // cols
    th = WORLD_SPEC["height"] // rows
    lon_step = (max_lon - min_lon) / cols
    y_step = (y_max - y_min) / rows
    px_x_step = (px_r - px_l) / cols
    px_y_step = (px_b - px_t) / rows

    total_tile_bytes = 0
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

            print(f"[basemaps] Rendering SRTM 3D tile ({c},{r}) {tw}x{th}...")
            tile_img, _ = render_srtm_region(
                land_polys, lake_polys, elev_grid, tw, th,
                t_min_lon, t_max_lon, ty_min, ty_max,
                t_px_l, t_px_r, t_px_t, t_px_b,
                blur_radius=32.0, cell_size_m=460.0, seed=100 + r * 10 + c,
            )
            tile_path = OUT_TILES / f"tile_{c}_{r}.webp"
            tile_img.save(tile_path, format="WEBP", quality=90, method=4)
            sz = tile_path.stat().st_size
            total_tile_bytes += sz
            print(f"           -> {tile_path.name} ({sz / 1024:.1f} KB)")

    total_mb = (
        overview_path.stat().st_size + mask_path.stat().st_size + total_tile_bytes
    ) / (1024 * 1024)
    print(f"[basemaps] Total SRTM 3D basemap bundle size: {total_mb:.2f} MB")


if __name__ == "__main__":
    main()
