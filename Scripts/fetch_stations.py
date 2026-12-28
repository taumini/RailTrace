#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""构建 RailTrace 的车站表 Resources/stations.json。

两步：
1. 拉 12306 官方车站表（电码/名称/拼音/首字母/城市），3400+ 个站。
2. 逐个并发调用 12306 的车站地址接口补坐标。

坐标是 GCJ-02（已用北京南站比对 OSM 验证：向东北偏移约 520 m），
与 Apple 中国区底图坐标系一致，画线时不需要再做转换。

用法：
    python3 Scripts/fetch_stations.py
输出：
    Resources/stations.json
"""

import json
import os
import sys
import time
import urllib.parse
import urllib.request
import concurrent.futures

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(BASE, "Resources", "stations.json")

NAMES_URL = "https://kyfw.12306.cn/otn/resources/js/framework/station_name.js"
ADDR_URL = "https://mobile.12306.cn/wxxcx/wechat/bigScreen/getStationAddress"

UA_NAMES = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120.0 Safari/537.36"
UA_MOBILE = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148"

# 字段顺序：名称, 拼音, 首字母, 城市, 经度, 纬度
FIELDS = ["name", "pinyin", "initial", "city", "lon", "lat"]


def fetch_names():
    req = urllib.request.Request(NAMES_URL, headers={"User-Agent": UA_NAMES})
    with urllib.request.urlopen(req, timeout=30) as r:
        raw = r.read().decode("utf-8", "replace")
    # 形如：var station_names ='@bjb|北京北|VAP|beijingbei|bjb|0|0357|北京|||@...'
    start = raw.find("@")
    end = raw.rfind("'")
    body = raw[start:end] if end > start else raw[start:]
    out = {}
    for entry in body.split("@"):
        if not entry.strip():
            continue
        f = entry.split("|")
        if len(f) < 8:
            continue
        name, telecode, pinyin, initial, city = f[1], f[2], f[3], f[4], f[7]
        if not name or not telecode:
            continue
        out[telecode] = {"name": name, "pinyin": pinyin, "initial": initial, "city": city}
    return out


def fetch_addr(item):
    telecode, meta = item
    body = urllib.parse.urlencode({"stationCode": telecode}).encode()
    headers = {
        "User-Agent": UA_MOBILE,
        "Content-Type": "application/x-www-form-urlencoded",
        "Referer": "https://servicewechat.com/",
    }
    for attempt in range(4):
        try:
            req = urllib.request.Request(ADDR_URL, data=body, headers=headers)
            with urllib.request.urlopen(req, timeout=20) as r:
                j = json.loads(r.read().decode("utf-8"))
            d = j.get("data") or {}
            # 12306 自己的字段名拼错了：longitute
            if d.get("latitude") and d.get("longitute"):
                return telecode, {
                    "name": meta["name"],
                    "pinyin": meta["pinyin"],
                    "initial": meta["initial"],
                    "city": (d.get("cityName") or meta["city"] or "").rstrip("市"),
                    "lon": float(d["longitute"]),
                    "lat": float(d["latitude"]),
                }
            return telecode, None
        except Exception:
            time.sleep(0.4 * (attempt + 1))
    return telecode, None


def main():
    print("==> 拉取 12306 车站表")
    names = fetch_names()
    print("    车站总数 %d" % len(names))
    if not names:
        print("车站表为空，终止")
        return 1

    out = {}
    if os.path.exists(OUT):
        try:
            raw = json.load(open(OUT, encoding="utf-8"))
            out = {k: v for k, v in raw.items() if len(v) == 6}
            print("    已有 %d 条，增量续传" % len(out))
        except Exception:
            out = {}

    todo = [(c, m) for c, m in sorted(names.items()) if c not in out]
    print("==> 待补坐标 %d / 共 %d" % (len(todo), len(names)))
    t0 = time.time()
    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=40) as ex:
        futs = [ex.submit(fetch_addr, it) for it in todo]
        for fut in concurrent.futures.as_completed(futs):
            telecode, rec = fut.result()
            if rec:
                out[telecode] = rec
            done += 1
            if done % 300 == 0:
                print("    %d/%d  已有 %d  %.0fs" % (done, len(todo), len(out), time.time() - t0))
                dump(out)

    dump(out)
    print("==> 完成：%d 个站，用时 %.0fs" % (len(out), time.time() - t0))
    if len(out) < 1000:
        print("警告：坐标数量偏少，可能被限流")
        return 1
    return 0


def dump(out):
    packed = {k: [v["name"], v["pinyin"], v["initial"], v["city"], v["lon"], v["lat"]] for k, v in out.items()}
    tmp = OUT + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(packed, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp, OUT)


if __name__ == "__main__":
    sys.exit(main())
