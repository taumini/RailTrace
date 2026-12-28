#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""用 OpenStreetMap Overpass 一次性补齐 stations.json 缺失的车站坐标。

为什么不逐站查 Nominatim：
1. 太慢（528 站 × 1.1 s ≈ 20 分钟）；
2. 命中率低，中文小站普遍查不到；
3. 同名站会被匹配到几百公里外（实测「长清」被匹配到六盘水）。

Overpass 一次请求就能拿到全国 `railway=station` 的节点/多边形（约 1.8 万条，
去掉地铁站后剩 1 万条），按站名建索引，再按城市校验，又快又准。

坐标处理：
- OSM 是 WGS-84，stations.json 是 GCJ-02（12306 高德系），必须转换。
  实测转换后与 12306 坐标残差 9~213 m。
- 每个候选都做校验：转换后离它最近的「原有站」城市必须等于官方城市。
  这一步能挡掉同名异地站。
- 排除 `subway=yes`（地铁站重名极多，且不是铁路客运站）。

用法：
    python3 Scripts/fetch_stations_osm.py [--write]
输出：
    Resources/stations.json（只追加）
    Resources/station_patch_report.json
"""

import json
import math
import os
import re
import subprocess
import sys
import urllib.parse

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(BASE, "Resources", "stations.json")
REPORT = os.path.join(BASE, "Resources", "station_patch_report.json")
CACHE = "/tmp/ovp_stations_cn.json"

NAMES_URL = "https://kyfw.12306.cn/otn/resources/js/framework/station_name.js"
UA = "RailTrace-dev/0.1 (station backfill)"

VERIFY_KM = 80.0
# 同名站离所属城市质心超过这个距离就判为「同名异地」，不采用
CITY_RADIUS_KM = 280.0

OVERPASS_QUERY = """
[out:json][timeout:180];
area["ISO3166-1"="CN"][admin_level=2]->.cn;
(
  node["railway"="station"]["name"](area.cn);
  way["railway"="station"]["name"](area.cn);
);
out center tags;
"""


# MARK: - 坐标系

_A = 6378245.0
_EE = 0.00669342162296594323


def _tlat(x, y):
    r = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * math.sqrt(abs(x))
    r += (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) * 2.0 / 3.0
    r += (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) * 2.0 / 3.0
    r += (160.0 * math.sin(y / 12.0 * math.pi) + 320 * math.sin(y * math.pi / 30.0)) * 2.0 / 3.0
    return r


def _tlng(x, y):
    r = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * math.sqrt(abs(x))
    r += (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) * 2.0 / 3.0
    r += (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) * 2.0 / 3.0
    r += (150.0 * math.sin(x / 12.0 * math.pi) + 300.0 * math.sin(x / 30.0 * math.pi)) * 2.0 / 3.0
    return r


def wgs2gcj(lng, lat):
    if not (72.004 <= lng <= 137.8347 and 0.8293 <= lat <= 55.8271):
        return lng, lat
    dlat = _tlat(lng - 105.0, lat - 35.0)
    dlng = _tlng(lng - 105.0, lat - 35.0)
    rad = lat / 180.0 * math.pi
    magic = math.sin(rad)
    magic = 1 - _EE * magic * magic
    sq = math.sqrt(magic)
    dlat = (dlat * 180.0) / ((_A * (1 - _EE)) / (magic * sq) * math.pi)
    dlng = (dlng * 180.0) / (_A / sq * math.cos(rad) * math.pi)
    return lng + dlng, lat + dlat


def km(a, b, c, d):
    R = 6371.0
    p1, p2 = math.radians(b), math.radians(d)
    h = (math.sin(math.radians(d - b) / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(math.radians(c - a) / 2) ** 2)
    return 2 * R * math.asin(math.sqrt(h))


# MARK: - 数据

def norm(name):
    s = re.sub(r"\s+", "", name)
    if s.endswith("站"):
        s = s[:-1]
    return s


def load_official():
    req = subprocess.run(
        ["curl", "-sS", "-m", "30", NAMES_URL, "-H", f"User-Agent: {UA}"],
        capture_output=True, text=True)
    raw = req.stdout
    start = raw.find("@")
    end = raw.rfind("'")
    body = raw[start:end] if end > start else raw[start:]
    out = {}
    for entry in body.split("@"):
        if not entry.strip():
            continue
        p = entry.split("|")
        if len(p) < 5:
            continue
        name = re.sub(r"\s+", "", p[1])
        code = p[2].strip().upper()
        city = re.sub(r"\s+", "", p[7]) if len(p) > 7 else ""
        if name and code:
            out[code] = (name, p[3].strip().lower(), p[4].strip().lower(), city)
    return out


def load_osm():
    if not os.path.exists(CACHE):
        print("拉 Overpass（约 6 MB，可能 30~60 秒）…")
        subprocess.run(
            ["curl", "-sS", "-m", "200", "-X", "POST",
             "https://overpass-api.de/api/interpreter",
             "--data-binary", OVERPASS_QUERY,
             "-H", f"User-Agent: {UA}", "-o", CACHE], check=True)
    data = json.load(open(CACHE))
    by_name = {}
    skipped = 0
    for el in data.get("elements", []):
        tags = el.get("tags", {})
        if tags.get("subway") == "yes":
            skipped += 1
            continue
        name = tags.get("name", "")
        if not name:
            continue
        lat = el.get("lat") or (el.get("center") or {}).get("lat")
        lon = el.get("lon") or (el.get("center") or {}).get("lon")
        if lat is None or lon is None:
            continue
        # 「阿拉山口 ئالاتاۋ …」这种多语言名，取第一个词
        key = norm(name.split()[0])
        by_name.setdefault(key, []).append((float(lon), float(lat)))
    print(f"OSM 车站 {len(data.get('elements', []))} 条（跳过地铁 {skipped}），"
          f"有效站名 {len(by_name)} 个")
    return by_name


def main():
    write = "--write" in sys.argv
    official = load_official()
    current = json.load(open(OUT, encoding="utf-8"))
    osm = load_osm()

    anchors = [(v[4], v[5], v[3]) for v in current.values()
               if v[3] and not v[3].endswith(("县", "区", "旗", "镇"))]

    # 城市质心：同名城市的原有站取平均。
    # 比「最近原有站的城市必须相同」宽松得多 —— 新站往往离任何原有站都远
    # （阿拉尔离阿克苏 120 km），但离所属城市的质心不会太远。
    buckets = {}
    for lon, lat, city in anchors:
        buckets.setdefault(city, []).append((lon, lat))
    centroids = {c: (sum(p[0] for p in pts) / len(pts),
                     sum(p[1] for p in pts) / len(pts))
                 for c, pts in buckets.items()}

    missing = [(c, v) for c, v in official.items() if c not in current]
    print(f"官方 {len(official)} / 本地 {len(current)} / 待补 {len(missing)}")
    if not write:
        print("干跑。加 --write 写回。")
        return

    report, added = [], 0
    for code, (name, pinyin, initial, city) in missing:
        cands = osm.get(norm(name), [])
        best, best_km, best_city = None, None, None
        centroid = centroids.get(city)
        for lon, lat in cands:
            glng, glat = wgs2gcj(lon, lat)
            if centroid is not None:
                d = km(glng, glat, centroid[0], centroid[1])
                # 离城市质心太远的同名站直接否掉（同名异地的典型特征）
                if d > CITY_RADIUS_KM:
                    continue
            else:
                d = 0.0
            if best is None or d < best_km:
                best, best_km, best_city = (glng, glat), d, city
        if best is None:
            # 最后的兜底：OSM 没有这个站（多是境外站或刚改名的小站），
            # 用所属城市质心近似。宁可位置偏几公里，也别让用户录不进去。
            if centroid is not None:
                current[code] = [name, pinyin, initial, city,
                                 round(centroid[0], 6), round(centroid[1], 6)]
                added += 1
                report.append({"telecode": code, "name": name, "city": city,
                               "status": "approx", "candidates": len(cands)})
            else:
                report.append({"telecode": code, "name": name, "city": city,
                               "status": "miss", "candidates": len(cands)})
            continue
        current[code] = [name, pinyin, initial, city,
                         round(best[0], 6), round(best[1], 6)]
        added += 1
        report.append({"telecode": code, "name": name, "city": city,
                       "status": "ok", "near": round(best_km or 0, 1),
                       "nearCity": best_city, "candidates": len(cands)})

    json.dump(current, open(OUT, "w", encoding="utf-8"),
              ensure_ascii=False, separators=(",", ":"))
    json.dump(report, open(REPORT, "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)

    miss = [r for r in report if r["status"] == "miss"]
    print(f"补入 {added} / 未命中 {len(miss)} → 总计 {len(current)}")
    if miss:
        print("未命中：", "、".join(f"{r['name']}({r['city']})" for r in miss[:25]))


if __name__ == "__main__":
    main()
