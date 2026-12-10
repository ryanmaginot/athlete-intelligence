-- Compile the Ossie model into a Snowflake semantic view.
-- Generated from athlete_intelligence.ossie.yaml: edit the YAML, then re-run build_sql.py (or paste it between the $$ marks).
USE WAREHOUSE ATHLETE_WH;
USE SCHEMA ATHLETE_INTEL.CORE;

CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSSIE_YAML(
  'ATHLETE_INTEL.CORE',
  $$
# Athlete Intelligence: one governed definition of athlete performance, audience and commercial value.
# Apache Ossie (incubating) spec version 0.1.1. Written once; compiled into a Snowflake semantic view,
# and portable to other Ossie-compatible tools (dbt MetricFlow, Power BI, and others) via the project's converters.
version: "0.1.1"
name: ATHLETE_INTELLIGENCE
description: >
  Unified athlete view combining fight performance (public UFC results), audience attention
  (public Wikipedia pageviews), commercial deals and fight contracts (both SYNTHETIC demo data). Use it to answer
  which athletes are performing, which are gaining audience, and which are under-sponsored.
ai_context: "Synonyms: athlete 360, talent intelligence, fighter profile. Sponsorship and contract data are synthetic and exist only to demonstrate the commercial and contract joins."

datasets:
  - name: athletes
    source: ATHLETE_INTEL.CORE.ATHLETES
    primary_key: [athlete_id]
    description: One row per athlete on the roster. The unified athlete record every other dataset joins to.
    fields:
      - name: athlete_id
        description: Stable athlete identifier.
        dimension: {is_time: false}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: athlete_id}
      - name: athlete_name
        description: Full name of the athlete.
        dimension: {is_time: false}
        ai_context: "Synonyms: fighter, athlete, name"
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: athlete_name}
      - name: promotion
        description: Promotion the athlete competes in, for example UFC.
        dimension: {is_time: false}
        ai_context: "Synonyms: brand, league"
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: promotion}
      - name: division
        description: Weight division, for example Lightweight or Womens Flyweight.
        dimension: {is_time: false}
        ai_context: "Synonyms: weight class"
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: division}

  - name: bouts
    source: ATHLETE_INTEL.CORE.BOUTS
    primary_key: [bout_id]
    description: One row per athlete per fight, from public UFC results.
    fields:
      - name: bout_date
        description: Date of the fight.
        dimension: {is_time: true}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: bout_date}
      - name: result
        description: Fight result for this athlete, W (win), L (loss) or D (draw or no contest).
        dimension: {is_time: false}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: result}
      - name: method
        description: How the fight ended, for example KO/TKO, SUB or a decision.
        dimension: {is_time: false}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: method}
      - name: is_bout
        description: 1 for every fight; summed to count fights.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: "1"}
      - name: is_win
        description: 1 if the athlete won the fight.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: is_win}
      - name: is_finish_win
        description: 1 if the athlete won by knockout, technical knockout or submission.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: is_finish_win}
      - name: is_title_bout
        description: 1 if the fight was for a title.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: is_title_bout}

  - name: pageviews
    source: ATHLETE_INTEL.CORE.PAGEVIEWS_MONTHLY
    primary_key: [athlete_id, month]
    description: Monthly English Wikipedia pageviews per athlete, a public proxy for audience attention.
    fields:
      - name: month
        description: Calendar month of the pageviews.
        dimension: {is_time: true}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: month}
      - name: views
        description: Pageviews in the month.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: views}

  - name: audience_trend
    source: >
      WITH m AS (SELECT MAX(month) AS mx FROM ATHLETE_INTEL.CORE.PAGEVIEWS_MONTHLY)
      SELECT p.athlete_id,
             SUM(IFF(p.month > DATEADD(month, -3, m.mx), p.views, 0)) AS views_last_3m,
             SUM(IFF(p.month <= DATEADD(month, -3, m.mx) AND p.month > DATEADD(month, -6, m.mx), p.views, 0)) AS views_prior_3m
      FROM ATHLETE_INTEL.CORE.PAGEVIEWS_MONTHLY p CROSS JOIN m
      GROUP BY p.athlete_id
    primary_key: [athlete_id]
    description: Audience momentum per athlete, the latest 3 months of pageviews against the 3 months before.
    fields:
      - name: views_last_3m
        description: Pageviews in the latest 3 months of data.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: views_last_3m}
      - name: views_prior_3m
        description: Pageviews in the 3 months before that.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: views_prior_3m}
      - name: is_rising
        description: >
          The company definition of a rising athlete. TRUE when pageviews in the latest 3 months
          are more than 10 percent above the 3 months before (audience_growth above 0.10). Use this
          field whenever a question asks about rising, trending or gaining athletes; do not write
          your own growth threshold.
        dimension: {is_time: false}
        ai_context: "Synonyms: rising, riser, trending, gaining audience, momentum, heating up"
        expression:
          dialects:
            - {dialect: SNOWFLAKE, expression: "DIV0(views_last_3m - views_prior_3m, views_prior_3m) > 0.10"}
            - {dialect: ANSI_SQL, expression: "CASE WHEN views_prior_3m > 0 AND (views_last_3m - views_prior_3m) * 1.0 / views_prior_3m > 0.10 THEN TRUE ELSE FALSE END"}

  - name: sponsorships
    source: ATHLETE_INTEL.CORE.SPONSORSHIPS
    primary_key: [deal_id]
    description: SYNTHETIC sponsorship deals per athlete, for demonstration only.
    fields:
      - name: sponsor_category
        description: Category of the sponsor, for example Apparel or Energy drink.
        dimension: {is_time: false}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: sponsor_category}
      - name: is_active
        description: 1 if the deal is active today.
        expression:
          dialects:
            - {dialect: SNOWFLAKE, expression: "IFF(CURRENT_DATE BETWEEN start_date AND end_date, 1, 0)"}
            - {dialect: ANSI_SQL, expression: "CASE WHEN CURRENT_DATE BETWEEN start_date AND end_date THEN 1 ELSE 0 END"}
      - name: active_value_usd
        description: Annual deal value in US dollars if the deal is active today, otherwise 0.
        expression:
          dialects:
            - {dialect: SNOWFLAKE, expression: "IFF(CURRENT_DATE BETWEEN start_date AND end_date, annual_value_usd, 0)"}
            - {dialect: ANSI_SQL, expression: "CASE WHEN CURRENT_DATE BETWEEN start_date AND end_date THEN annual_value_usd ELSE 0 END"}

  - name: contracts
    source: ATHLETE_INTEL.CORE.CONTRACTS_GOVERNED
    primary_key: [athlete_id]
    description: >
      SYNTHETIC current fight contract per athlete, for demonstration only (not real purses or terms).
      Read through a secure view that returns purse and bonus only to the TALENT_FINANCE role.
    fields:
      - name: contract_end_date
        description: Date the current fight contract ends (SYNTHETIC data).
        dimension: {is_time: true}
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: end_date}
      - name: is_expiring_soon
        description: >
          The company definition of a contract up for renewal. TRUE when the current contract ends within
          the next 180 days. Use this field whenever a question asks about expiring contracts, renewals,
          free agency or contracts ending soon; do not write your own date window.
        dimension: {is_time: false}
        ai_context: "Synonyms: expiring, up for renewal, contract ending, free agent soon, renewal window"
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: "end_date BETWEEN CURRENT_DATE AND DATEADD(day, 180, CURRENT_DATE)"}
      - name: bouts_remaining
        description: Fights left on the current contract.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: bouts_remaining}
      - name: remaining_value_usd
        description: Guaranteed base purse left on the contract, fights remaining times base purse. NULL when masked.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: bouts_remaining * base_purse_usd}
      - name: base_purse_usd
        description: Base purse per fight in US dollars. NULL when masked.
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: base_purse_usd}

  - name: commercial_status
    source: >
      SELECT a.athlete_id,
             CASE
               WHEN COUNT(s.deal_id) = 0 THEN 'Never sponsored'
               WHEN SUM(IFF(CURRENT_DATE BETWEEN s.start_date AND s.end_date, s.annual_value_usd, 0)) = 0 THEN 'Lapsed'
               WHEN SUM(IFF(CURRENT_DATE BETWEEN s.start_date AND s.end_date, s.annual_value_usd, 0)) < 250000 THEN 'Low active value'
               ELSE 'Sponsored'
             END AS commercial_status
      FROM ATHLETE_INTEL.CORE.ATHLETES a
      LEFT JOIN ATHLETE_INTEL.CORE.SPONSORSHIPS s ON s.athlete_id = a.athlete_id
      GROUP BY a.athlete_id
    primary_key: [athlete_id]
    description: Commercial status of each athlete today, the company definition (sponsorship data is SYNTHETIC).
    fields:
      - name: commercial_status
        description: >
          Commercial tier of the athlete today. Never sponsored means no deals on record.
          Lapsed means past deals but none active today. Low active value means active deals
          worth less than 250,000 US dollars a year. Sponsored means active deals worth
          250,000 US dollars a year or more.
        dimension: {is_time: false}
        ai_context: "Synonyms: sponsorship status, commercial tier, lapsed, unsponsored"
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: commercial_status}
      - name: is_under_sponsored
        description: >
          The company definition of under-sponsored. TRUE when the athlete is Never sponsored,
          Lapsed or Low active value. Use this field whenever a question asks about under-sponsored
          athletes or sponsorship opportunities.
        dimension: {is_time: false}
        ai_context: "Synonyms: under-sponsored, sponsorship opportunity, needs a sponsor, commercial upside"
        expression:
          dialects:
            - {dialect: ANSI_SQL, expression: "commercial_status IN ('Never sponsored', 'Lapsed', 'Low active value')"}

relationships:
  - {name: bouts_to_athletes, from: bouts, to: athletes, from_columns: [athlete_id], to_columns: [athlete_id]}
  - {name: pageviews_to_athletes, from: pageviews, to: athletes, from_columns: [athlete_id], to_columns: [athlete_id]}
  - {name: trend_to_athletes, from: audience_trend, to: athletes, from_columns: [athlete_id], to_columns: [athlete_id]}
  - {name: sponsorships_to_athletes, from: sponsorships, to: athletes, from_columns: [athlete_id], to_columns: [athlete_id]}
  - {name: status_to_athletes, from: commercial_status, to: athletes, from_columns: [athlete_id], to_columns: [athlete_id]}
  - {name: contracts_to_athletes, from: contracts, to: athletes, from_columns: [athlete_id], to_columns: [athlete_id]}

metrics:
  - name: total_bouts
    description: Number of fights.
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(bouts.is_bout)}
  - name: wins
    description: Number of fights won.
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(bouts.is_win)}
  - name: win_rate
    description: Share of fights won. The company definition, draws and no contests count as fights not won.
    ai_context: "Synonyms: winning percentage, record"
    expression:
      dialects:
        - {dialect: SNOWFLAKE, expression: "DIV0(SUM(bouts.is_win), SUM(bouts.is_bout))"}
        - {dialect: ANSI_SQL, expression: "SUM(bouts.is_win) / NULLIF(SUM(bouts.is_bout), 0)"}
  - name: finish_rate
    description: Share of wins that came by knockout, technical knockout or submission.
    ai_context: "Synonyms: finishing rate, excitement"
    expression:
      dialects:
        - {dialect: SNOWFLAKE, expression: "DIV0(SUM(bouts.is_finish_win), SUM(bouts.is_win))"}
        - {dialect: ANSI_SQL, expression: "SUM(bouts.is_finish_win) / NULLIF(SUM(bouts.is_win), 0)"}
  - name: title_bouts
    description: Number of title fights.
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(bouts.is_title_bout)}
  - name: total_pageviews
    description: Total Wikipedia pageviews over the loaded period.
    ai_context: "Synonyms: audience, attention, popularity"
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(pageviews.views)}
  - name: audience_last_3m
    description: Wikipedia pageviews in the latest 3 months of data.
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(audience_trend.views_last_3m)}
  - name: audience_growth
    description: >
      Audience momentum, the company definition. Change in pageviews in the latest 3 months
      against the 3 months before, as a share. To decide whether an athlete counts as rising,
      use the audience_trend.is_rising field (growth above 10 percent), not your own threshold.
    ai_context: "Synonyms: audience momentum, growth rate, marketability trend"
    expression:
      dialects:
        - {dialect: SNOWFLAKE, expression: "DIV0(SUM(audience_trend.views_last_3m) - SUM(audience_trend.views_prior_3m), SUM(audience_trend.views_prior_3m))"}
        - {dialect: ANSI_SQL, expression: "(SUM(audience_trend.views_last_3m) - SUM(audience_trend.views_prior_3m)) / NULLIF(SUM(audience_trend.views_prior_3m), 0)"}
  - name: active_sponsorships
    description: Number of sponsorship deals active today (SYNTHETIC data).
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(sponsorships.is_active)}
  - name: active_sponsorship_value_usd
    description: Annual value of sponsorship deals active today in US dollars (SYNTHETIC data). Low value means under-sponsored.
    ai_context: "Synonyms: sponsorship value, commercial value, under-sponsored"
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(sponsorships.active_value_usd)}
  - name: contract_bouts_remaining
    description: Fights left on current contracts (SYNTHETIC data).
    ai_context: "Synonyms: fights left, bouts left on deal"
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(contracts.bouts_remaining)}
  - name: remaining_contract_value_usd
    description: >
      Guaranteed base purse left on current contracts in US dollars, fights remaining times base purse
      (SYNTHETIC data). Visible only to TALENT_FINANCE; other roles get NULL.
    ai_context: "Synonyms: contract value, purse commitment, money left on the deal"
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: SUM(contracts.remaining_value_usd)}
  - name: avg_base_purse_usd
    description: Average base purse per fight in US dollars (SYNTHETIC data). Visible only to TALENT_FINANCE.
    ai_context: "Synonyms: purse, fight pay, show money"
    expression:
      dialects:
        - {dialect: ANSI_SQL, expression: AVG(contracts.base_purse_usd)}
$$
);

-- Confirm it exists and inspect it
SHOW SEMANTIC VIEWS IN SCHEMA ATHLETE_INTEL.CORE;
DESCRIBE SEMANTIC VIEW ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE;

-- Round-trip: read the governed model back out as Ossie YAML (proves portability)
SELECT SYSTEM$READ_OSSIE_YAML_FROM_SEMANTIC_VIEW('ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE');

-- First governed query: who is rising in audience but under-sponsored?
SELECT *
FROM SEMANTIC_VIEW(
  ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE
  METRICS audience_growth, audience_last_3m, active_sponsorship_value_usd, win_rate
  DIMENSIONS athletes.athlete_name, athletes.division
)
ORDER BY audience_growth DESC NULLS LAST
LIMIT 10;

-- Rising and under-sponsored, using the governed commercial_status definition
SELECT *
FROM SEMANTIC_VIEW(
  ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE
  METRICS audience_growth, active_sponsorship_value_usd, win_rate, total_bouts
  DIMENSIONS athletes.athlete_name, athletes.division, commercial_status.commercial_status, commercial_status.is_under_sponsored
)
WHERE audience_growth > 0
  AND is_under_sponsored
ORDER BY audience_growth DESC;
