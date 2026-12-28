#!/usr/bin/env python3
"""把 DataV/高德 的行政边界 GeoJSON 压成 App 内嵌的轻量格式。

输入（先手工下载）：
  /tmp/cn_prov.json      https://geo.datav.aliyun.com/areas_v3/bound/100000_full.json
  /tmp/cn_outline.json   https://geo.datav.aliyun.com/areas_v3/bound/100000.json

输出：
  Resources/china_geo.json
    {
      "provinces": [{"name": "北京市", "rings": [[[lon, lat], ...], ...]}],
      "outline":   [[[lon, lat], ...], ...],
      "dashend":   [[[lon, lat], ...], ...]   # 100000_JD 那个要素，南海断续线
    }

为什么要简化：原始 58 万字节、坐标 6 位小数，全国尺度根本用不到这个精度。
用 Douglas-Peucker 压到 ~0.02°（约 2 km），肉眼无损，体积降到 1/4。
"""
import json
import math
import os

TOLERANCE = 0.02
ROUND = 4


def perp_distance(p, a, b):
    if a == b:
        return math.hypot(p[0] - a[0], p[1] - a[1])
    ax, ay = a
    bx, by = b
    px, py = p
    dx, dy = bx - ax, by - ay
    t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    cx, cy = ax + t * dx, ay + t * dy
    return math.hypot(px - cx, py - cy)


def rdp(points, tol):
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        i, j = stack.pop()
        if j <= i + 1:
            continue
        dmax, index = -1.0, None
        for k in range(i + 1, j):
            d = perp_distance(points[k], points[i], points[j])
            if d > dmax:
                dmax, index = d, k
        if dmax > tol and index is not None:
            keep[index] = True
            stack.append((i, index))
            stack.append((index, j))
    return [p for p, k in zip(points, keep) if k]


def clean_ring(ring):
    # 去掉重复点、闭合点（MKPolygon 自己会闭合）
    pts = []
    for lon, lat in ring:
        p = (round(lon, ROUND), round(lat, ROUND))
        if not pts or pts[-1] != p:
            pts.append(p)
    if len(pts) > 1 and pts[0] == pts[-1]:
        pts.pop()
    pts = rdp(pts, TOLERANCE)
    if len(pts) < 3:
        return None
    return [[p[0], p[1]] for p in pts]


def rings_of(geometry):
    t = geometry["type"]
    if t == "Polygon":
        return geometry["coordinates"]
    if t == "MultiPolygon":
        out = []
        for poly in geometry["coordinates"]:
            out.extend(poly)
        return out
    if t == "LineString":
        return [geometry["coordinates"]]
    if t == "MultiLineString":
        return geometry["coordinates"]
    return []


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    res = os.path.join(here, "..", "Resources")

    prov = json.load(open("/tmp/cn_prov.json"))
    outline = json.load(open("/tmp/cn_outline.json"))

    provinces = []
    dashend = []
    for f in prov["features"]:
        props = f.get("properties", {})
        name = props.get("name") or "南海断续线"
        adm = str(props.get("adcode") or "")
        rings = [r for r in (clean_ring(x) for x in rings_of(f["geometry"])) if r]
        if not rings:
            continue
        if adm.startswith("100000_JD") or (not name and adm == "100000_JD"):
            dashend.extend(rings)
            continue
        if adm.startswith("100000_JD"):
            dashend.extend(rings)
            continue
        provinces.append({"name": name, "rings": rings})

    # 100000_full 里的 JD 要素 name 为空，按 adcode 前缀认出来
    jd_feature = [f for f in prov["features"]
                  if str(f.get("properties", {}).get("adcode", "")).startswith("100000_JD")]
    for f in jd_feature:
        dashend.extend([r for r in (clean_ring(x) for x in rings_of(f["geometry"])) if r])

    # 国家轮廓只取外环
    outline_rings = []
    for f in outline["features"]:
        for r in rings_of(f["geometry"]):
            c = clean_ring(r)
            if c:
                outline_rings.append(c)

    data = {"provinces": provinces, "outline": outline_rings, "dashend": dashend}
    out_path = os.path.join(res, "china_geo.json")
    with open(out_path, "w") as fh:
        json.dump(data, fh, ensure_ascii=False, separators=(",", ":"))

    size = os.path.getsize(out_path)
    pts = sum(len(r) for p in provinces for r in p["rings"])
    print(f"provinces {len(provinces)}  rings_pts {pts}  outline_rings {len(outline_rings)}  "
          f"dashend {len(dashend)}  size {size/1024:.0f} KB")
    missing = [p for p in provinces if p["name"] in ("台湾省", "海南省", "香港特别行政区", "澳门特别行政区")]
    print("关键行政区：", [p["name"] for p in missing])


if __name__ == "__main__":
    main()
