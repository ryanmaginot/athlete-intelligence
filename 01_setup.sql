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

-- 4. Load the CSVs
-- Easiest: in Snowsight, open each table (Data > Databases > ATHLETE_INTEL > CORE)
-- and use "Load Data" to upload out/athletes.csv, out/bouts.csv,
-- out/pageviews.csv (into PAGEVIEWS_MONTHLY) and out/sponsorships.csv.
-- Choose "header row: skip 1" and comma delimiter.

-- 5. Quick check
SELECT 'athletes' t, COUNT(*) n FROM ATHLETES
UNION ALL SELECT 'bouts', COUNT(*) FROM BOUTS
UNION ALL SELECT 'pageviews', COUNT(*) FROM PAGEVIEWS_MONTHLY
UNION ALL SELECT 'sponsorships', COUNT(*) FROM SPONSORSHIPS;
