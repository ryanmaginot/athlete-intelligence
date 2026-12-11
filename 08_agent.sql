-- Athlete Intelligence agent: a chat in Snowflake Intelligence (https://ai.snowflake.com) that answers
-- follow-up questions from the same governed semantic view as the weekly brief.
-- The agent runs with the asking user's role, so the contract rules in 07_contracts_governance.sql still apply:
-- a partnerships analyst who asks about purses gets empty values; talent finance gets the numbers.
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE ATHLETE_WH;
USE SCHEMA ATHLETE_INTEL.CORE;

-- 1. The agent
CREATE OR REPLACE AGENT ATHLETE_INTELLIGENCE_AGENT
  COMMENT = 'Answers athlete performance, audience, sponsorship and contract questions from the governed semantic view'
  PROFILE = '{"display_name": "Athlete Intelligence", "color": "red"}'
  FROM SPECIFICATION
  $$
  models:
    orchestration: auto

  orchestration:
    budget:
      seconds: 60
      tokens: 16000

  instructions:
    orchestration: >
      Answer every data question with the AthleteAnalyst tool, which queries the ATHLETE_INTELLIGENCE semantic
      view. Use the company definitions in that view as written: is_rising for rising athletes,
      is_under_sponsored for under-sponsored athletes, and is_expiring_soon for contracts up for renewal.
      Never invent your own thresholds. Use the chart tool when a comparison or trend is easier to see.
    response: >
      Be concise and lead with the answer. Show growth and rates as whole percentages (audience growth
      4.548841 is +455%; win rate 0.83 is 83%) and dollars with separators ($2,250,000). Say which definition you used
      (for example: "rising means audience growth above 10% on the prior 3 months"). Sponsorship and contract
      figures are synthetic demo data: label them that way whenever you cite them. If a contract dollar value
      comes back empty, explain that purse figures are visible to the talent finance role only. Win rates cover
      only the fights in this dataset. Do not make claims about careers, titles or popularity beyond the data.
    sample_questions:
      - question: "Which athletes are rising in audience but under-sponsored?"
      - question: "Whose contracts are up for renewal, and how many fights are left on them?"
      - question: "Compare win rate and finish rate for athletes with at least 5 fights."
      - question: "Show monthly pageviews for Kayla Harrison over the last year."

  tools:
    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "AthleteAnalyst"
        description: >
          Answers questions about UFC athletes: fight performance (wins, win rate, finish rate, title fights),
          audience (Wikipedia pageviews, audience growth, is_rising), sponsorships (synthetic) and fight contracts
          (synthetic; end dates, fights remaining, is_expiring_soon, and purse values for talent finance only).
    - tool_spec:
        type: "data_to_chart"
        name: "data_to_chart"

  tool_resources:
    AthleteAnalyst:
      semantic_view: "ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE"
      execution_environment:
        type: "warehouse"
        warehouse: "ATHLETE_WH"
  $$;

-- 2. Who can use it (each role still sees only what its grants allow)
GRANT USAGE ON AGENT ATHLETE_INTELLIGENCE_AGENT TO ROLE PARTNERSHIPS_ANALYST;
GRANT USAGE ON AGENT ATHLETE_INTELLIGENCE_AGENT TO ROLE TALENT_FINANCE;

-- 3. Show it in Snowflake Intelligence. One of these objects exists per account, with this fixed name.
CREATE SNOWFLAKE INTELLIGENCE IF NOT EXISTS SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT;
EXECUTE IMMEDIATE $$
BEGIN
  ALTER SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT ADD AGENT ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE_AGENT;
  RETURN 'Agent added to Snowflake Intelligence';
EXCEPTION
  WHEN OTHER THEN RETURN 'Agent was already in Snowflake Intelligence';  -- safe to re-run this script
END;
$$;
GRANT USAGE ON SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT TO ROLE PARTNERSHIPS_ANALYST;
GRANT USAGE ON SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT TO ROLE TALENT_FINANCE;

-- 4. Open https://ai.snowflake.com, pick "Athlete Intelligence", and ask a sample question.
--    The weekly brief's "Ask the Athlete Intelligence agent" button points there (CTA_URL in 06_weekly_brief.sql).
