"""
Athlete Intelligence prototype: build the five CSVs to load into Snowflake.

  export WIKI_CONTACT="your-email-or-site"   # Wikimedia asks API users to identify themselves
  python fetch_data.py --ufc-csv path/to/ufc-master.csv
  python fetch_data.py --contracts-only      # rebuild only the synthetic contracts (needs out/ from a full run)

Outputs (in ./out):
  athletes.csv     roster (from roster.csv)
  bouts.csv        one row per athlete per fight, from a public UFC results CSV
  pageviews.csv    monthly English Wikipedia pageviews per athlete (public Wikimedia API)
  sponsorships.csv SYNTHETIC deals, clearly labeled, to demo the commercial join
  contracts.csv    SYNTHETIC fight contracts, clearly labeled, to demo the contract join and column masking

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


# Purse bands by profile tier. Either star power (Wikipedia pageviews over the 24-month window) or
# championship record (title fights) earns a tier, the way purses tend to work: draws and champions get paid.
# Within a tier, the bigger audience gets the bigger purse.
# (tier, min pageviews, min title fights, base purse per fight choices, win bonus as a share of purse)
PURSE_TIERS = [
    ("Headliner",   3_500_000, 10, [1_500_000, 2_000_000, 3_000_000], 0.50),
    ("Contender",   1_500_000,  5, [750_000, 1_000_000, 1_250_000],   0.50),
    ("Established", 1_000_000,  2, [350_000, 500_000],                1.00),
    ("Prospect",            0,  0, [150_000, 250_000],                1.00),
]


def build_synthetic_contracts(roster, bouts, pageviews, seed=7):
    """SYNTHETIC data for the demo only: one current fight contract per athlete. Not real purses or terms;
    every row is labeled. Purse size follows each fighter's profile (PURSE_TIERS) so the numbers look plausible."""
    terms = random.Random(seed)        # dates and fight counts
    prof = roster[["athlete_id"]].copy()
    prof["views"] = prof.athlete_id.map(pageviews.groupby("athlete_id").views.sum()).fillna(0)
    prof["titles"] = prof.athlete_id.map(bouts.groupby("athlete_id").is_title_bout.sum()).fillna(0)
    prof["tier"] = [next(i for i, x in enumerate(PURSE_TIERS) if v >= x[1] or t >= x[2])
                    for v, t in zip(prof.views, prof.titles)]
    prof["in_tier"] = prof.groupby("tier").views.rank(pct=True, method="first")
    prof = prof.set_index("athlete_id")
    today = dt.date.today()
    rows = []
    for r in roster.itertuples():
        bouts_total = terms.choice([4, 4, 5, 6, 8])
        end = today + dt.timedelta(days=terms.randint(20, 900))
        start = end - dt.timedelta(days=365 * terms.choice([2, 3, 4]))
        a = prof.loc[r.athlete_id]
        _, _, _, purses, bonus_share = PURSE_TIERS[int(a.tier)]
        purse = purses[min(len(purses) - 1, int(a.in_tier * len(purses) - 1e-9))]
        rows.append({
            "contract_id": r.athlete_id,
            "athlete_id": r.athlete_id,
            "start_date": start.isoformat(),
            "end_date": end.isoformat(),
            "bouts_total": bouts_total,
            "bouts_remaining": terms.randint(1, bouts_total),
            "base_purse_usd": purse,
            "win_bonus_usd": int(purse * bonus_share),
            "data_note": "SYNTHETIC - demo only",
        })
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ufc-csv", help="Path to a public UFC results CSV, e.g. ufc-master.csv")
    ap.add_argument("--months", type=int, default=24)
    ap.add_argument("--contracts-only", action="store_true", help="Only rebuild out/contracts.csv")
    args = ap.parse_args()

    OUT.mkdir(exist_ok=True)
    roster = pd.read_csv("roster.csv")

    if args.contracts_only:
        # Reuse the fights and pageviews already in out/ (contracts are sized from them)
        missing = [f for f in ("bouts.csv", "pageviews.csv") if not (OUT / f).exists()]
        if missing:
            raise SystemExit(f"--contracts-only needs {missing} in out/; run the full build first")
        bouts, pv = pd.read_csv(OUT / "bouts.csv"), pd.read_csv(OUT / "pageviews.csv")
    else:
        if not args.ufc_csv:
            ap.error("--ufc-csv is required unless --contracts-only")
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

    ct = build_synthetic_contracts(roster, bouts, pv)
    ct.to_csv(OUT / "contracts.csv", index=False)
    print(f"contracts.csv: {len(ct)} rows (SYNTHETIC)")


if __name__ == "__main__":
    main()
