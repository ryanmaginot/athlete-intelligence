-- Parity tests: the governed semantic view must match hand-written SQL over the raw tables.
-- Every test should return DIFFS = 0. Re-run after any change to the Ossie model.
USE WAREHOUSE ATHLETE_WH;
USE SCHEMA ATHLETE_INTEL.CORE;

-- Test 1: total pageviews per athlete
WITH sv AS (
  SELECT * FROM SEMANTIC_VIEW(ATHLETE_INTELLIGENCE METRICS total_pageviews DIMENSIONS athletes.athlete_name)
), raw AS (
  SELECT a.athlete_name, SUM(p.views) AS total_pageviews
  FROM ATHLETES a JOIN PAGEVIEWS_MONTHLY p USING (athlete_id)
  GROUP BY a.athlete_name
)
SELECT 'total_pageviews' AS test, COUNT(*) AS diffs
FROM sv FULL OUTER JOIN raw USING (athlete_name)
WHERE sv.total_pageviews IS DISTINCT FROM raw.total_pageviews;

-- Test 2: win rate per athlete
WITH sv AS (
  SELECT * FROM SEMANTIC_VIEW(ATHLETE_INTELLIGENCE METRICS win_rate DIMENSIONS athletes.athlete_name)
), raw AS (
  SELECT a.athlete_name, SUM(b.is_win) / NULLIF(COUNT(*), 0) AS win_rate
  FROM ATHLETES a JOIN BOUTS b USING (athlete_id)
  GROUP BY a.athlete_name
)
SELECT 'win_rate' AS test, COUNT(*) AS diffs
FROM sv FULL OUTER JOIN raw USING (athlete_name)
WHERE ROUND(sv.win_rate, 6) IS DISTINCT FROM ROUND(raw.win_rate, 6);

-- Test 3: active sponsorship value per athlete (SYNTHETIC data)
WITH sv AS (
  SELECT * FROM SEMANTIC_VIEW(ATHLETE_INTELLIGENCE METRICS active_sponsorship_value_usd DIMENSIONS athletes.athlete_name)
), raw AS (
  SELECT a.athlete_name,
         SUM(IFF(CURRENT_DATE BETWEEN s.start_date AND s.end_date, s.annual_value_usd, 0)) AS active_sponsorship_value_usd
  FROM ATHLETES a JOIN SPONSORSHIPS s USING (athlete_id)
  GROUP BY a.athlete_name
)
SELECT 'active_sponsorship_value_usd' AS test, COUNT(*) AS diffs
FROM sv FULL OUTER JOIN raw USING (athlete_name)
WHERE sv.active_sponsorship_value_usd IS DISTINCT FROM raw.active_sponsorship_value_usd;

-- Note: if a test shows diffs only for athletes with no rows in that table (NULL vs missing),
-- that is a join-coverage difference, not a definition error. Inspect before changing the model.
