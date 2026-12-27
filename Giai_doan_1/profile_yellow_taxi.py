"""Profile 24 Yellow Taxi parquet files (2023-2024), one file at a time."""
import os, sys, json, glob
import numpy as np, pandas as pd

raw = sys.argv[1]
out = sys.argv[2]
lookup = pd.read_csv(os.path.join(raw, "taxi_zone_lookup.csv"), keep_default_na=False)
boro = dict(zip(lookup.LocationID, lookup.Borough))

NUM = ["passenger_count", "trip_distance", "fare_amount", "extra", "mta_tax", "tip_amount",
       "tolls_amount", "improvement_surcharge", "total_amount", "congestion_surcharge", "airport_fee"]
CODES = ["VendorID", "RatecodeID", "payment_type", "store_and_fwd_flag", "passenger_count"]

def add(d, k, v):
    d[k] = d.get(k, 0) + int(v)

tot = {"rows": 0, "nulls": {}, "num": {}, "codes": {c: {} for c in CODES}, "rules": {},
       "dups": 0, "pu_boro": {}, "do_boro": {}, "by_month": {}, "files": []}

for path in sorted(glob.glob(os.path.join(raw, "yellow_tripdata_*.parquet"))):
    ym = os.path.basename(path)[16:23]
    df = pd.read_parquet(path)
    df.columns = [c if c != "Airport_fee" else "airport_fee" for c in df.columns]
    n = len(df)
    tot["rows"] += n
    for c in df.columns:
        add(tot["nulls"], c, df[c].isna().sum())
    for c in NUM:
        s = df[c].dropna()
        g = tot["num"].setdefault(c, {"min": None, "max": None, "sum": 0.0, "cnt": 0, "neg": 0, "zero": 0})
        if len(s):
            g["min"] = float(s.min()) if g["min"] is None else min(g["min"], float(s.min()))
            g["max"] = float(s.max()) if g["max"] is None else max(g["max"], float(s.max()))
        g["sum"] += float(s.sum()); g["cnt"] += int(len(s))
        g["neg"] += int((s < 0).sum()); g["zero"] += int((s == 0).sum())
    for c in CODES:
        for k, v in df[c].value_counts(dropna=False).items():
            key = "NULL" if pd.isna(k) else str(int(k) if isinstance(k, (float, np.floating)) else k)
            add(tot["codes"][c], key, v)

    pu, do = df.tpep_pickup_datetime, df.tpep_dropoff_datetime
    dur = (do - pu).dt.total_seconds()
    y, m = int(ym[:4]), int(ym[5:])
    rules = {
        "pickup_ngoai_2023_2024": (pu < "2023-01-01") | (pu >= "2025-01-01"),
        "pickup_khac_thang_cua_file": (pu.dt.year != y) | (pu.dt.month != m),
        "dropoff_truoc_pickup": dur < 0,
        "thoi_luong_bang_0": dur == 0,
        "thoi_luong_tren_24h": dur > 86400,
        "trip_distance_bang_0": df.trip_distance == 0,
        "trip_distance_am": df.trip_distance < 0,
        "trip_distance_tren_100_dam": df.trip_distance > 100,
        "fare_amount_am": df.fare_amount < 0,
        "fare_amount_bang_0": df.fare_amount == 0,
        "total_amount_am": df.total_amount < 0,
        "tip_amount_am": df.tip_amount < 0,
        "passenger_count_bang_0": df.passenger_count == 0,
        "passenger_count_null": df.passenger_count.isna(),
        "RatecodeID_ngoai_danh_muc": df.RatecodeID.notna() & ~df.RatecodeID.isin([1, 2, 3, 4, 5, 6, 99]),
        "payment_type_ngoai_danh_muc": ~df.payment_type.isin([0, 1, 2, 3, 4, 5, 6]),
        "VendorID_ngoai_danh_muc": ~df.VendorID.isin([1, 2, 6, 7]),
        "PU_264_265": df.PULocationID.isin([264, 265]),
        "DO_264_265": df.DOLocationID.isin([264, 265]),
        "PU_bang_DO": df.PULocationID == df.DOLocationID,
    }
    for k, mask in rules.items():
        add(tot["rules"], k, mask.sum())
    d = int(df.duplicated().sum())
    tot["dups"] += d
    for k, v in df.PULocationID.map(boro).value_counts().items(): add(tot["pu_boro"], k, v)
    for k, v in df.DOLocationID.map(boro).value_counts().items(): add(tot["do_boro"], k, v)
    for k, v in pu.dt.strftime("%Y-%m").value_counts().items(): add(tot["by_month"], k, v)
    tot["files"].append({"file": ym, "rows": n, "dups": d,
                         "pickup_khac_thang": int(rules["pickup_khac_thang_cua_file"].sum()),
                         "passenger_null": int(df.passenger_count.isna().sum())})
    print(ym, n, flush=True)
    del df

for g in tot["num"].values():
    g["mean"] = g["sum"] / g["cnt"] if g["cnt"] else None
json.dump(tot, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("done", tot["rows"])
