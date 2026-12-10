-- Athlete Intelligence prototype: Snowflake setup
-- Run in a Snowsight SQL worksheet as ACCOUNTADMIN (trial default) or a role that can create databases.

-- 1. Small warehouse that suspends after 60 seconds idle, to protect trial credits
CREATE WAREHOUSE IF NOT EXISTS ATHLETE_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;
USE WAREHOUSE ATHLETE_WH;

-- 2. Database and schema
CREATE DATABASE IF NOT EXISTS ATHLETE_INTEL;
CREATE SCHEMA IF NOT EXISTS ATHLETE_INTEL.CORE;
USE SCHEMA ATHLETE_INTEL.CORE;

-- 3. Tables (match the CSVs from fetch_data.py)
CREATE OR REPLACE TABLE ATHLETES (
  athlete_id   NUMBER PRIMARY KEY,
  athlete_name STRING,
  promotion    STRING,
  division     STRING
);

CREATE OR REPLACE TABLE BOUTS (
  bout_id        STRING PRIMARY KEY,
  athlete_id     NUMBER,
  bout_date      DATE,
  opponent       STRING,
  weight_class   STRING,
  result         STRING,   -- W / L / D
  method         STRING,
  is_win         NUMBER,
  is_finish_win  NUMBER,
  is_title_bout  NUMBER
);

CREATE OR REPLACE TABLE PAGEVIEWS_MONTHLY (
  athlete_id NUMBER,
  month      DATE,
  views      NUMBER
);

CREATE OR REPLACE TABLE SPONSORSHIPS (
  deal_id           NUMBER PRIMARY KEY,
  athlete_id        NUMBER,
  sponsor_category  STRING,
  start_date        DATE,
  end_date          DATE,
  annual_value_usd  NUMBER,
  data_note         STRING   -- every row says 'SYNTHETIC - demo only'
);

CREATE OR REPLACE TABLE CONTRACTS (
  contract_id      NUMBER PRIMARY KEY,
  athlete_id       NUMBER,
  start_date       DATE,
  end_date         DATE,
  bouts_total      NUMBER,
  bouts_remaining  NUMBER,
  base_purse_usd   NUMBER,   -- only TALENT_FINANCE sees this, through CONTRACTS_GOVERNED below
  win_bonus_usd    NUMBER,   -- same
  data_note        STRING    -- every row says 'SYNTHETIC - demo only'
) COMMENT = 'SYNTHETIC fight contracts for demonstration only. Not real purses or terms.';

-- Everyone reads contracts through this secure view, one current contract per athlete; the semantic
-- view uses it too. Purse and bonus
-- come back NULL unless the session role is TALENT_FINANCE (or the admin role, for the parity tests).
-- Works on Standard edition. On Enterprise you could use a masking policy on the table instead.
-- Roles and grants are in 07_contracts_governance.sql.
CREATE OR REPLACE SECURE VIEW CONTRACTS_GOVERNED
  COMMENT = 'SYNTHETIC contracts; purse and bonus visible to TALENT_FINANCE only'
AS
SELECT contract_id, athlete_id, start_date, end_date, bouts_total, bouts_remaining,
       IFF(CURRENT_ROLE() IN ('TALENT_FINANCE', 'ACCOUNTADMIN'), base_purse_usd, NULL) AS base_purse_usd,
       IFF(CURRENT_ROLE() IN ('TALENT_FINANCE', 'ACCOUNTADMIN'), win_bonus_usd,  NULL) AS win_bonus_usd,
       data_note
FROM CONTRACTS
-- One current contract per athlete (the latest-ending one), so the semantic view can key it on athlete_id
QUALIFY ROW_NUMBER() OVER (PARTITION BY athlete_id ORDER BY end_date DESC) = 1;

-- 4. Load the CSVs
-- Easiest: in Snowsight, open each table (Data > Databases > ATHLETE_INTEL > CORE)
-- and use "Load Data" to upload out/athletes.csv, out/bouts.csv,
-- out/pageviews.csv (into PAGEVIEWS_MONTHLY), out/sponsorships.csv and out/contracts.csv.
-- Choose "header row: skip 1" and comma delimiter.

-- 5. Quick check
SELECT 'athletes' t, COUNT(*) n FROM ATHLETES
UNION ALL SELECT 'bouts', COUNT(*) FROM BOUTS
UNION ALL SELECT 'pageviews', COUNT(*) FROM PAGEVIEWS_MONTHLY
UNION ALL SELECT 'sponsorships', COUNT(*) FROM SPONSORSHIPS
UNION ALL SELECT 'contracts', COUNT(*) FROM CONTRACTS;
