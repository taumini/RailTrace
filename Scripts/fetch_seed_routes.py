#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 RailTrace 的内置干线站序 Resources/train_routes.json。

不是全量快照，只收一批主要干线，让 App 开箱就有底图线网、
不用联网也能画出常见线路。用户自己查过的车次会覆盖这里的种子数据。

用法：
    python3 Scripts/fetch_seed_routes.py
输出：
    Resources/train_routes.json
"""

import json
import os
import re
import time
import urllib.parse
import urllib.request

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(BASE, "Resources", "train_routes.json")
STATIONS = os.path.join(BASE, "Resources", "stations.json")

UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120.0 Safari/537.36"

INIT_URL = "https://kyfw.12306.cn/otn/leftTicket/init"
LEFT_URL = "https://kyfw.12306.cn/otn/leftTicket/{path}"
STOPS_URL = "https://kyfw.12306.cn/otn/czxx/queryByTrainNo?train_no={t}&from_station_telecode={f}&to_station_telecode={e}&depart_date={d}"

# (起点站名, 终点站名, 该区间最多取几趟车)
INTERVALS = [
    ("北京南", "上海虹桥", 8),      # 京沪高铁
    ("北京西", "广州南", 8),        # 京广高铁
    ("北京", "广州", 4),            # 京广普速
    ("北京南", "上海", 4),          # 京沪普速
    ("上海虹桥", "昆明南", 8),      # 沪昆高铁
    ("上海虹桥", "杭州东", 5),      # 沪杭高铁
    ("上海虹桥", "南京南", 5),      # 沪宁城际
    ("北京", "哈尔滨西", 6),        # 京哈高铁
    ("大连北", "哈尔滨西", 5),      # 哈大高铁
    ("广州南", "深圳北", 5),        # 广深港
    ("成都东", "重庆北", 5),        # 成渝高铁
    ("重庆北", "贵阳北", 5),        # 贵广高铁
    ("郑州", "西安", 5),            # 陇海线
    ("太原", "石家庄", 5),          # 石太线
    ("青岛北", "济南西", 4),        # 胶济线
    ("福州", "厦门北", 5),          # 福厦高铁
    ("合肥南", "杭州东", 5),        # 商合杭
    ("合肥南", "福州", 5),          # 合福高铁
    ("南昌西", "杭州东", 5),        # 昌赣 / 商合杭
    ("北京西", "深圳", 4),          # 京九线
    ("西安", "兰州", 5),            # 陇海西段
    ("兰州", "西宁", 4),            # 兰新
    ("昆明南", "南宁东", 4),        # 南昆
    ("拉萨", "西宁", 4),            # 青藏线
    ("西安", "成都东", 5),          # 西成高铁
    ("徐州东", "上海虹桥", 5),      # 沪宁第二通道
    ("武汉", "广州南", 6),          # 武广高铁
    ("天津", "济南", 4),            # 京沪普速北段
    ("长春", "沈阳", 4),            # 哈大普速
    ("南昌", "上海南", 4),          # 沪昆普速
]

COOKIES = {}


def http(url, data=None, referer=None):
    headers = {"User-Agent": UA}
    if referer:
        headers["Referer"] = referer
    if data is not None:
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    if COOKIES:
        headers["Cookie"] = "; ".join("%s=%s" % kv for kv in COOKIES.items())
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=25) as r:
        for h in r.getheaders():
            if h[0].lower() == "set-cookie":
                kv = h[1].split(";")[0]
                if "=" in kv:
                    k, v = kv.split("=", 1)
                    COOKIES[k.strip()] = v.strip()
        return json.loads(r.read().decode("utf-8"))


def init_session():
    req = urllib.request.Request(INIT_URL, headers={"User-Agent": UA, "Referer": INIT_URL})
    with urllib.request.urlopen(req, timeout=25) as r:
        for h in r.getheaders():
            if h[0].lower() == "set-cookie":
                kv = h[1].split(";")[0]
                if "=" in kv:
                    k, v = kv.split("=", 1)
                    COOKIES[k.strip()] = v.strip()


def query_trains(from_code, to_code, day):
    q = ("leftTicketDTO.train_date=%s&leftTicketDTO.from_station=%s"
         "&leftTicketDTO.to_station=%s&purpose_codes=ADULT") % (day, from_code, to_code)
    path = "query"
    for _ in range(2):
        url = LEFT_URL.format(path=path) + "?" + q
        j = http(url, referer=INIT_URL)
        if j.get("data") is None and j.get("c_url"):
            path = j["c_url"]
            continue
        rows = ((j.get("data") or {}).get("result")) or []
        out = []
        for row in rows:
            f = row.split("|")
            if len(f) > 7 and f[3].strip():
                out.append({"code": f[3].strip(), "no": f[2],
                            "start": f[4], "end": f[5]})
        return out
    return []


def fetch_stops(train_no, start, end, day):
    url = STOPS_URL.format(t=train_no, f=start, e=end, d=day)
    j = http(url, referer=INIT_URL)
    rows = ((j.get("data") or {}).get("data")) or []
    if not rows:
        return None
    stops = []
    for row in rows:
        # 12306 某些站名带对齐用的空格（如「贵  阳北」），一律清掉
        name = re.sub(r"\s+", "", row.get("station_name") or "")
        if name.endswith("站"):
            name = name[:-1]
        stops.append({
            "name": name,
            "arrive": None if row.get("arrive_time") in (None, "", "----") else row["arrive_time"],
            "depart": None if row.get("start_time") in (None, "", "----") else row["start_time"],
            "stopover": None if row.get("stopover_time") in (None, "", "----") else row["stopover_time"],
        })
    first = rows[0]
    origin = re.sub(r"\s+", "", first.get("start_station_name") or stops[0]["name"])
    dest = re.sub(r"\s+", "", first.get("end_station_name") or stops[-1]["name"])
    if origin.endswith("站"):
        origin = origin[:-1]
    if dest.endswith("站"):
        dest = dest[:-1]
    return {"trainCode": (first.get("station_train_code") or "").strip(),
            "trainNo": train_no,
            "origin": origin,
            "destination": dest,
            "stops": stops}


def main():
    stations = json.load(open(STATIONS, encoding="utf-8"))
    by_name = {}
    for code, f in stations.items():
        by_name.setdefault(f[0], code)

    print("==> 初始化会话")
    init_session()

    today = time.strftime("%Y-%m-%d")
    out = {}
    seen_codes = set()

    for i, (from_name, to_name, limit) in enumerate(INTERVALS, 1):
        fc = by_name.get(from_name)
        tc = by_name.get(to_name)
        if not fc or not tc:
            print("    [%2d/%d] 跳过 %s→%s（车站不在表里）" % (i, len(INTERVALS), from_name, to_name))
            continue
        try:
            trains = query_trains(fc, tc, today)
        except Exception as e:
            print("    [%2d/%d] %s→%s 查询失败：%s" % (i, len(INTERVALS), from_name, to_name, e))
            continue

        picked = 0
        for t in trains:
            if picked >= limit:
                break
            if t["code"] in seen_codes:
                continue
            try:
                stops = fetch_stops(t["no"], t["start"], t["end"], today)
            except Exception:
                continue
            if not stops or len(stops.get("stops") or []) < 2:
                continue
            stops["trainCode"] = t["code"]
            out[t["code"]] = stops
            seen_codes.add(t["code"])
            picked += 1
            time.sleep(0.35)
        print("    [%2d/%d] %s→%s  取到 %d 趟（累计 %d）" % (i, len(INTERVALS), from_name, to_name, picked, len(out)))

    payload = {"schemaVersion": 1, "routes": list(out.values())}
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))
    print("==> 写入 %s（%d 趟车）" % (OUT, len(out)))
    print("    体积 %.0f KB" % (os.path.getsize(OUT) / 1024))


if __name__ == "__main__":
    main()
