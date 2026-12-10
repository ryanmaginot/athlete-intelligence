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

-- Test 4: rising flag per athlete (pageviews up more than 10% on the prior 3 months)
WITH sv AS (
  SELECT * FROM SEMANTIC_VIEW(ATHLETE_INTELLIGENCE DIMENSIONS athletes.athlete_name, audience_trend.is_rising)
), raw AS (
  SELECT a.athlete_name,
         DIV0(t.last3 - t.prior3, t.prior3) > 0.10 AS is_rising
  FROM ATHLETES a
  JOIN (
    SELECT p.athlete_id,
           SUM(IFF(p.month > DATEADD(month, -3, m.mx), p.views, 0)) AS last3,
           SUM(IFF(p.month <= DATEADD(month, -3, m.mx) AND p.month > DATEADD(month, -6, m.mx), p.views, 0)) AS prior3
    FROM PAGEVIEWS_MONTHLY p CROSS JOIN (SELECT MAX(month) AS mx FROM PAGEVIEWS_MONTHLY) m
    GROUP BY p.athlete_id
  ) t USING (athlete_id)
)
SELECT 'is_rising' AS test, COUNT(*) AS diffs
FROM sv FULL OUTER JOIN raw USING (athlete_name)
WHERE sv.is_rising IS DISTINCT FROM raw.is_rising;

-- Test 5: remaining contract value per athlete (SYNTHETIC data; run as ACCOUNTADMIN or TALENT_FINANCE,
-- since other roles see NULL by design)
WITH sv AS (
  SELECT * FROM SEMANTIC_VIEW(ATHLETE_INTELLIGENCE METRICS remaining_contract_value_usd DIMENSIONS athletes.athlete_name)
), raw AS (
  SELECT a.athlete_name, SUM(c.bouts_remaining * c.base_purse_usd) AS remaining_contract_value_usd
  FROM ATHLETES a
  JOIN (SELECT * FROM CONTRACTS QUALIFY ROW_NUMBER() OVER (PARTITION BY athlete_id ORDER BY end_date DESC) = 1) c
    USING (athlete_id)
  GROUP BY a.athlete_name
)
SELECT 'remaining_contract_value_usd' AS test, COUNT(*) AS diffs
FROM sv FULL OUTER JOIN raw USING (athlete_name)
WHERE sv.remaining_contract_value_usd IS DISTINCT FROM raw.remaining_contract_value_usd;

-- Note: if a test shows diffs only for athletes with no rows in that table (NULL vs missing),
-- that is a join-coverage difference, not a definition error. Inspect before changing the model.
