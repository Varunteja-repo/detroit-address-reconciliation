"""Download Detroit address points, building footprints and parcels (attributes only) to data/*.csv.gz.

Source: City of Detroit Open Data (ArcGIS feature services, public).
Usage: python scripts/download.py [addresses buildings parcels]
"""
import csv
import gzip
import json
import sys
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

BASE = "https://services2.arcgis.com/qvkbeam7Wirps6zC/arcgis/rest/services"
LAYERS = {
    "addresses": ("BaseUnitFeatures/FeatureServer/0", "objectid", 2000, [
        "address_id", "unit_id", "building_id", "parcel_id", "street_number", "street_prefix",
        "street_name", "street_type", "unit_type", "unit_number", "zip_code", "council_district",
        "neighborhood", "geo_source"]),
    "buildings": ("BaseUnitFeatures/FeatureServer/2", "objectid", 2000, [
        "building_id", "parcel_id", "status"]),
    "parcels": ("parcel_file_current/FeatureServer/0", "object_id", 1000, [
        "parcel_id", "address", "zip_code", "street_number", "street_prefix", "street_name",
        "property_class_description", "num_buildings", "is_improved", "council_district",
        "neighborhood"]),
}
OUT = Path(__file__).resolve().parent.parent / "data"


def get(url, params):
    full = f"{BASE}/{url}/query?{urllib.parse.urlencode(params)}"
    for attempt in range(5):
        try:
            with urllib.request.urlopen(full, timeout=60) as r:
                data = json.load(r)
            if "error" in data:
                raise RuntimeError(data["error"])
            return data
        except Exception:
            if attempt == 4:
                raise
            time.sleep(2 ** attempt)


def download(name):
    url, order, page, fields = LAYERS[name]
    total = get(url, {"where": "1=1", "returnCountOnly": "true", "f": "json"})["count"]

    def fetch(offset):
        d = get(url, {"where": "1=1", "outFields": ",".join(fields), "returnGeometry": "false",
                      "orderByFields": order, "resultOffset": offset, "resultRecordCount": page,
                      "f": "json"})
        return [f["attributes"] for f in d["features"]]

    with ThreadPoolExecutor(8) as pool:
        rows = [r for chunk in pool.map(fetch, range(0, total, page)) for r in chunk]
    # Guard against silent paging gaps: every record must arrive exactly once.
    assert len(rows) == total, f"{name}: got {len(rows)} of {total}"
    # Values are written exactly as published (stray spaces and line breaks included);
    # cleaning happens in Snowflake so the data quality checks can see it.
    OUT.mkdir(parents=True, exist_ok=True)
    with gzip.open(OUT / f"{name}.csv.gz", "wt", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"{name}: {total:,} rows", flush=True)


if __name__ == "__main__":
    for layer in sys.argv[1:] or LAYERS:
        download(layer)
