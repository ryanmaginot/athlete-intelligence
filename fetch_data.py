"""
Athlete Intelligence prototype: build the four CSVs to load into Snowflake.

  export WIKI_CONTACT="your-email-or-site"   # Wikimedia asks API users to identify themselves
  python fetch_data.py --ufc-csv path/to/ufc-master.csv

Outputs (in ./out):
  athletes.csv     roster (from roster.csv)
  bouts.csv        one row per athlete per fight, from a public UFC results CSV
  pageviews.csv    monthly English Wikipedia pageviews per athlete (public Wikimedia API)
  sponsorships.csv SYNTHETIC deals, clearly labeled, to demo the commercial/contract join

Requires: Python 3.9+, pandas, requests (pip install pandas requests)
"""
import argparse
import datetime as dt
import os
import random
import time
from pathlib import Path

import pandas as pd
import requests

OUT = Path("out")
UA = f"AthleteIntelligencePrototype/0.1 (personal portfolio project; contact: {os.environ.get('WIKI_CONTACT', 'unset')})"
PAGEVIEW_URL = (
    "https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/"
    "en.wikipedia/all-access/user/{title}/monthly/{start}/{end}"
)

# Column names differ between versions of the public "ufc-master" dataset.
# Each key lists the names we accept for that field; the first match wins.
UFC_COLUMNS = {
    "red": ["RedFighter", "R_fighter", "red_fighter"],
    "blue": ["BlueFighter", "B_fighter", "blue_fighter"],
    "winner": ["Winner", "winner"],
    "date": ["Date", "date"],
    "weight_class": ["WeightClass", "weight_class"],
    "finish": ["Finish", "finish", "method"],
    "title_bout": ["TitleBout", "title_bout"],
}


def pick(df, key):
    for name in UFC_COLUMNS[key]:
        if name in df.columns:
            return name
    raise SystemExit(f"Could not find a '{key}' column. Edit UFC_COLUMNS to match your CSV: {list(df.columns)[:30]}")


def build_bouts(ufc_csv, roster):
    raw = pd.read_csv(ufc_csv)
    c = {k: pick(raw, k) for k in ["red", "blue", "winner", "date", "weight_class", "finish"]}
    title_col = next((n for n in UFC_COLUMNS["title_bout"] if n in raw.columns), None)
    name_to_id = {n.lower(): i for n, i in zip(roster.athlete_name, roster.athlete_id)}
    rows = []
    for idx, r in raw.iterrows():
        for corner, opp_corner in (("red", "blue"), ("blue", "red")):
            aid = name_to_id.get(str(r[c[corner]]).strip().lower())
            if aid is None:
                continue
            winner = str(r[c["winner"]]).strip().lower()
            result = ("W" if winner == corner else "L") if winner in ("red", "blue") else "D"
            finish = str(r[c["finish"]]).upper()
            rows.append({
                "bout_id": f"{idx}-{corner[0]}",
                "athlete_id": aid,
                "bout_date": pd.to_datetime(r[c["date"]]).date().isoformat(),
                "opponent": str(r[c[opp_corner]]).strip(),
                "weight_class": r[c["weight_class"]],
                "result": result,
                "method": finish,
                "is_win": int(result == "W"),
                "is_finish_win": int(result == "W" and any(k in finish for k in ("KO", "SUB"))),
                "is_title_bout": int(str(r[title_col]).strip().lower() in ("true", "1", "yes")) if title_col else 0,
            })
    bouts = pd.DataFrame(rows)
    matched = set(bouts.athlete_id) if len(bouts) else set()
    missing = sorted(n for n, i in zip(roster.athlete_name, roster.athlete_id) if i not in matched)
    if missing:
        print(f"No fights matched for: {missing} (check spelling against the CSV)")
    return bouts


def build_pageviews(roster, months=24):
    end = dt.date.today().replace(day=1) - dt.timedelta(days=1)          # last full month
    start = (pd.Timestamp(end.replace(day=1)) - pd.DateOffset(months=months - 1)).date()
    rows = []
    for r in roster.itertuples():
        url = PAGEVIEW_URL.format(title=r.wiki_title, start=start.strftime("%Y%m%d"), end=end.strftime("%Y%m%d"))
        resp = requests.get(url, headers={"User-Agent": UA}, timeout=30)
        if resp.status_code != 200:
            print(f"Pageviews not found for {r.athlete_name} ({r.wiki_title}): HTTP {resp.status_code}")
            continue
        for item in resp.json().get("items", []):
            ts = item["timestamp"]
            rows.append({"athlete_id": r.athlete_id, "month": f"{ts[0:4]}-{ts[4:6]}-01", "views": item["views"]})
        time.sleep(0.2)  # be polite to the public API
    return pd.DataFrame(rows)


def build_synthetic_sponsorships(roster, seed=42):
    """SYNTHETIC data for the demo only: random deals so the commercial join has something to show."""
    rng = random.Random(seed)
    categories = ["Apparel", "Energy drink", "Sportsbook", "Fitness tech", "Automotive", "Nutrition"]
    today = dt.date.today()
    rows, deal = [], 1
    for r in roster.itertuples():
        for _ in range(rng.choice([0, 0, 1, 1, 2, 3])):
            start = today - dt.timedelta(days=rng.randint(30, 700))
            rows.append({
                "deal_id": deal,
                "athlete_id": r.athlete_id,
                "sponsor_category": rng.choice(categories),
                "start_date": start.isoformat(),
                "end_date": (start + dt.timedelta(days=rng.choice([365, 730]))).isoformat(),
                "annual_value_usd": rng.choice([50_000, 100_000, 250_000, 500_000, 1_000_000]),
                "data_note": "SYNTHETIC - demo only",
            })
            deal += 1
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ufc-csv", required=True, help="Path to a public UFC results CSV, e.g. ufc-master.csv")
    ap.add_argument("--months", type=int, default=24)
    args = ap.parse_args()

    OUT.mkdir(exist_ok=True)
    roster = pd.read_csv("roster.csv")
    roster.drop(columns=["wiki_title"]).to_csv(OUT / "athletes.csv", index=False)

    bouts = build_bouts(args.ufc_csv, roster)
    bouts.to_csv(OUT / "bouts.csv", index=False)
    print(f"bouts.csv: {len(bouts)} rows")

    pv = build_pageviews(roster, args.months)
    pv.to_csv(OUT / "pageviews.csv", index=False)
    print(f"pageviews.csv: {len(pv)} rows")

    sp = build_synthetic_sponsorships(roster)
    sp.to_csv(OUT / "sponsorships.csv", index=False)
    print(f"sponsorships.csv: {len(sp)} rows (SYNTHETIC)")


if __name__ == "__main__":
    main()
