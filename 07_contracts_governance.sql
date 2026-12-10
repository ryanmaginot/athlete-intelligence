-- Contract data governance: same semantic view for everyone, but only talent finance sees the money.
-- Contract data is SYNTHETIC (fetch_data.py --contracts-only). Run after the CONTRACTS table is loaded
-- and 03_semantic_view.sql has been re-run.
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE ATHLETE_WH;
USE SCHEMA ATHLETE_INTEL.CORE;

-- 1. Two business roles. Granted to SYSADMIN so an admin can switch into either to test.
CREATE ROLE IF NOT EXISTS PARTNERSHIPS_ANALYST COMMENT = 'Sees performance, audience, sponsorship and contract timing; no purse figures';
CREATE ROLE IF NOT EXISTS TALENT_FINANCE       COMMENT = 'Sees everything the analyst sees, plus contract purse and bonus figures';
GRANT ROLE PARTNERSHIPS_ANALYST TO ROLE SYSADMIN;
GRANT ROLE TALENT_FINANCE       TO ROLE SYSADMIN;

-- 2. Read access. Analysts get the public tables and the secure contracts view, never the raw
--    CONTRACTS table. The secure view (01_setup.sql) returns purse and bonus only to TALENT_FINANCE,
--    so the rule holds on every path to the data: raw SQL, the semantic view, Cortex Analyst, the
--    open-model notebook and the weekly brief. (On Enterprise edition, a masking policy on the table
--    does the same job.)
GRANT USAGE ON WAREHOUSE ATHLETE_WH TO ROLE PARTNERSHIPS_ANALYST;
GRANT USAGE ON WAREHOUSE ATHLETE_WH TO ROLE TALENT_FINANCE;
GRANT USAGE ON DATABASE ATHLETE_INTEL TO ROLE PARTNERSHIPS_ANALYST;
GRANT USAGE ON DATABASE ATHLETE_INTEL TO ROLE TALENT_FINANCE;
GRANT USAGE ON SCHEMA ATHLETE_INTEL.CORE TO ROLE PARTNERSHIPS_ANALYST;
GRANT USAGE ON SCHEMA ATHLETE_INTEL.CORE TO ROLE TALENT_FINANCE;
GRANT SELECT ON TABLE ATHLETES TO ROLE PARTNERSHIPS_ANALYST;
GRANT SELECT ON TABLE BOUTS TO ROLE PARTNERSHIPS_ANALYST;
GRANT SELECT ON TABLE PAGEVIEWS_MONTHLY TO ROLE PARTNERSHIPS_ANALYST;
GRANT SELECT ON TABLE SPONSORSHIPS TO ROLE PARTNERSHIPS_ANALYST;
GRANT SELECT ON TABLE ATHLETES TO ROLE TALENT_FINANCE;
GRANT SELECT ON TABLE BOUTS TO ROLE TALENT_FINANCE;
GRANT SELECT ON TABLE PAGEVIEWS_MONTHLY TO ROLE TALENT_FINANCE;
GRANT SELECT ON TABLE SPONSORSHIPS TO ROLE TALENT_FINANCE;
GRANT SELECT ON VIEW CONTRACTS_GOVERNED TO ROLE PARTNERSHIPS_ANALYST;
GRANT SELECT ON VIEW CONTRACTS_GOVERNED TO ROLE TALENT_FINANCE;
GRANT SELECT ON SEMANTIC VIEW ATHLETE_INTELLIGENCE TO ROLE PARTNERSHIPS_ANALYST;
GRANT SELECT ON SEMANTIC VIEW ATHLETE_INTELLIGENCE TO ROLE TALENT_FINANCE;

-- 3. The proof: "whose contracts are up for renewal, and what is left on them?" under each role.
--    PARTNERSHIPS_ANALYST: names, expiry and bouts remaining, but contract value comes back empty.
--    TALENT_FINANCE: the same rows with the dollar figures.
USE ROLE PARTNERSHIPS_ANALYST;
USE SECONDARY ROLES NONE;   -- test as a real analyst would be, without the admin's other roles
SELECT CURRENT_ROLE() AS role, *
FROM SEMANTIC_VIEW(ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE
  METRICS audience_growth, contract_bouts_remaining, remaining_contract_value_usd
  DIMENSIONS athletes.athlete_name, contracts.contract_end_date, contracts.is_expiring_soon,
             audience_trend.is_rising, commercial_status.is_under_sponsored)
WHERE is_expiring_soon
ORDER BY contract_end_date;

USE ROLE TALENT_FINANCE;
SELECT CURRENT_ROLE() AS role, *
FROM SEMANTIC_VIEW(ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE
  METRICS audience_growth, contract_bouts_remaining, remaining_contract_value_usd
  DIMENSIONS athletes.athlete_name, contracts.contract_end_date, contracts.is_expiring_soon,
             audience_trend.is_rising, commercial_status.is_under_sponsored)
WHERE is_expiring_soon
ORDER BY contract_end_date;

-- The analyst cannot read the raw table at all (expect "does not exist or not authorized"):
USE ROLE PARTNERSHIPS_ANALYST;
SELECT COUNT(*) FROM CONTRACTS;

USE ROLE ACCOUNTADMIN;
USE SECONDARY ROLES ALL;
