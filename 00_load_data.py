# 00_load_data.py
# This file downloads the original Chicago Food Inspections dataset and extracts inspection records from 2019 to 2025 
# while preserving the original data.
import argparse
import json
from datetime import datetime, timezone
from pathlib import Path
from urllib.request import Request, urlopen

import pandas as pd

URL = "https://data.cityofchicago.org/api/v3/views/4ijn-s7e5/export.csv?accessType=DOWNLOAD"
ROOT = Path(__file__).resolve().parent
RAW_PATH = ROOT / "data" / "food_inspections.csv"
SUBSET_PATH = ROOT / "data" / "food_inspections_2019_2025.csv"
META_PATH = ROOT / "data" / "dataset_snapshot.json"
START = pd.Timestamp("2019-01-01")
END_EXCLUSIVE = pd.Timestamp("2026-01-01")
REQUIRED_COLUMNS = [
    "Inspection ID", "DBA Name", "AKA Name", "License #", "Facility Type",
    "Risk", "Address", "City", "State", "Zip", "Inspection Date",
    "Inspection Type", "Results", "Violations", "Latitude", "Longitude", "Location",
]


def download_csv(path: Path) -> None:
    """Stream to disk to avoid loading the full CSV into RAM during download."""
    path.parent.mkdir(parents=True, exist_ok=True)
    temp_path = path.with_suffix(".download")
    request = Request(URL, headers={"User-Agent": "CS633-research/1.0"})
    try:
        with urlopen(request, timeout=120) as response, temp_path.open("wb") as target:
            while True:
                chunk = response.read(1024 * 1024)
                if not chunk:
                    break
                target.write(chunk)
        temp_path.replace(path)
    finally:
        temp_path.unlink(missing_ok=True)


def create_subset(raw_path: Path, subset_path: Path, chunksize: int) -> dict:
    raw_count = kept_count = invalid_date_count = 0
    date_min = date_max = None
    cols_seen = None
    subset_path.parent.mkdir(parents=True, exist_ok=True)
    temp_path = subset_path.with_suffix(".tmp")
    try:
        with temp_path.open("w", encoding="utf-8", newline="") as out:
            for chunk in pd.read_csv(raw_path, dtype=str, keep_default_na=False, chunksize=chunksize):
                if cols_seen is None:
                    cols_seen = list(chunk.columns)
                    missing = sorted(set(REQUIRED_COLUMNS) - set(cols_seen))
                    if missing:
                        raise ValueError(f"Source CSV missing expected columns: {missing}. Found: {cols_seen}")
                    # Do not silently add or remove columns: this is an M2 source snapshot.
                    if len(cols_seen) != 17:
                        print(f"WARNING: Expected 17 columns; source has {len(cols_seen)}. Profile will cover all columns.")
                raw_count += len(chunk)
                # Only use the parsed dates for filtering. Keep the original date text unchanged.
                dates = pd.to_datetime(chunk["Inspection Date"].str.strip(), errors="coerce")
                invalid_date_count += int(dates.isna().sum())
                mask = dates.ge(START) & dates.lt(END_EXCLUSIVE)
                selected = chunk.loc[mask]
                if len(selected):
                    smallest = dates.loc[mask].min()
                    largest = dates.loc[mask].max()
                    date_min = smallest if date_min is None else min(date_min, smallest)
                    date_max = largest if date_max is None else max(date_max, largest)
                selected.to_csv(out, index=False, header=(kept_count == 0))
                kept_count += len(selected)
            # In case no row matched, write an empty CSV with a header.
            if kept_count == 0 and cols_seen:
                pd.DataFrame(columns=cols_seen).to_csv(out, index=False)
        temp_path.replace(subset_path)
    finally:
        temp_path.unlink(missing_ok=True)
    return {
        "raw_rows": raw_count,
        "subset_rows": kept_count,
        "rows_excluded": raw_count - kept_count,
        "unparseable_or_missing_dates_in_raw": invalid_date_count,
        "first_selected_date": str(date_min.date()) if date_min is not None else None,
        "last_selected_date": str(date_max.date()) if date_max is not None else None,
        "source_columns": cols_seen or [],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Cache source CSV and create 2019-2025 subset")
    parser.add_argument("--raw", type=Path, default=RAW_PATH, help="Existing raw CSV; never overwritten unless --refresh")
    parser.add_argument("--subset", type=Path, default=SUBSET_PATH)
    parser.add_argument("--refresh", action="store_true", help="Re-download raw CSV and rebuild subset")
    parser.add_argument("--chunksize", type=int, default=50000)
    args = parser.parse_args()
    if args.chunksize < 1:
        parser.error("--chunksize must be positive")
    if args.refresh or not args.raw.exists():
        print(f"Downloading raw data to {args.raw} ...")
        download_csv(args.raw)
        was_downloaded = True
    else:
        print(f"Using existing raw CSV: {args.raw}")
        was_downloaded = False
    stats = create_subset(args.raw, args.subset, args.chunksize)
    snapshot = {
        "source_url": URL,
        "source_path": str(args.raw.resolve()),
        "subset_path": str(args.subset.resolve()),
        "study_start_inclusive": "2019-01-01",
        "study_end_inclusive": "2025-12-31",
        "processed_utc": datetime.now(timezone.utc).isoformat(),
        "raw_downloaded_this_run": was_downloaded,
        **stats,
    }
    META_PATH.parent.mkdir(parents=True, exist_ok=True)
    META_PATH.write_text(json.dumps(snapshot, indent=2), encoding="utf-8")
    print(json.dumps(snapshot, indent=2))


if __name__ == "__main__":
    main()
