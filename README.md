# Athlete Intelligence prototype

One governed definition of an athlete's performance, audience and commercial value, written once in
**Apache Ossie** (the open semantic standard), compiled into a **Snowflake semantic view**, and queried by
**open-weight models**. Swap the model and the answer stays the same, because the meaning lives in the
semantic layer, not in the model: own your semantics, rent your compute.

Public data only, plus clearly labeled synthetic sponsorship data. No employer data anywhere.

## What's in the kit

| File | What it does |
| --- | --- |
| `roster.csv` | 23 mixed martial arts athletes and their Wikipedia article titles |
| `fetch_data.py` | Builds the five CSVs: fights, monthly pageviews, synthetic sponsorships, synthetic contracts, athletes |
| `01_setup.sql` | Warehouse, database, schema and tables in Snowflake |
| `athlete_intelligence.ossie.yaml` | The governed model: 7 datasets, 6 relationships, 13 metrics, and the company flags `is_rising`, `is_under_sponsored` and `is_expiring_soon` |
| `03_semantic_view.sql` | Compiles the Ossie YAML into a Snowflake semantic view, reads it back, runs the first question |
| `build_sql.py` | Regenerates `03_semantic_view.sql` after you edit the YAML |
| `04_parity_tests.sql` | Proves the governed metrics match hand-written SQL (every test should return 0 diffs) |
| `05_open_model_qa.py` | Snowflake Notebook: open-weight models answer questions through the governed view, with a read-only guardrail |
| `07_contracts_governance.sql` | Two business roles; contract purse figures visible to talent finance only, on every path to the data |
| `06_weekly_brief.sql` | Weekly augmented-analytics email: governed metrics + open-model narrative, sent every Monday 7 AM Central |
| `08_agent.sql` | Snowflake Intelligence agent on the semantic view: chat follow-ups from the brief, with the same role-based contract access |

## Build it (about one evening)

1. **Snowflake trial.** Sign up at signup.snowflake.com: Enterprise edition, on AWS in a US region with broad
   Cortex coverage. You get 30 days and $400 of credits. The warehouse in the setup script is X-Small and
   auto-suspends after 60 seconds, so this prototype uses a small fraction of that.
2. **Fight data.** Download a public MMA fight results CSV (the widely used "ufc-master" dataset on Kaggle works).
   If its column names differ, edit `UFC_COLUMNS` at the top of `fetch_data.py`.
3. **Build the CSVs** on your laptop:
   ```
   pip install pandas requests
   export WIKI_CONTACT="you@example.com"   # Wikimedia asks API users to identify themselves
   python fetch_data.py --ufc-csv ufc-master.csv
   ```
   It prints any athlete it couldn't match; fix spelling in `roster.csv` and re-run.
4. **Snowflake setup.** Run `01_setup.sql` in a worksheet, then load the five CSVs from `out/` into their
   tables with Snowsight's Load Data (skip 1 header row).
5. **Compile the semantic model.** Run `03_semantic_view.sql`. It creates `ATHLETE_INTELLIGENCE`, reads it back
   out as Ossie YAML (the portability proof), and asks the first question.
6. **Prove the numbers.** Run `04_parity_tests.sql`; every test should return `diffs = 0`.
7. **Ask in plain English, two ways:**
   - **Cortex Analyst** (Snowsight > AI & ML > Cortex Analyst): pick the semantic view and ask
     "Which athletes are rising in audience but under-sponsored?"
   - **Open-weight models:** run `05_open_model_qa.py` as a Snowflake Notebook with two open-weight models
     your region offers (default `llama3.3-70b` and `mistral-large3`). It shows each model's SQL, retries once
     with Snowflake's error if a query fails, checks that both return the same athletes, and logs every run
     to `OPEN_MODEL_QA_RUNS`. On accounts that block warehouse notebooks, upload it as a notebook project and
     run it on `SYSTEM_COMPUTE_POOL_CPU` with runtime `V2.2-CPU-PY3.12`.

8. **Contract governance.** Run `07_contracts_governance.sql`. It creates `PARTNERSHIPS_ANALYST` and
   `TALENT_FINANCE`, grants the analyst the secure `CONTRACTS_GOVERNED` view but not the raw table, then asks
   "whose contracts are up for renewal, and what is left on them?" under each role. The analyst gets names,
   end dates and fights left with the dollar column empty; talent finance gets the dollars. The rule lives in
   the data layer, so Cortex Analyst, the notebook and the brief all inherit it. Contract data is synthetic.
   Purses are sized by profile so they read as plausible: either star power (pageviews) or championship
   record (title fights) earns a tier, and within a tier the bigger audience gets the bigger purse.
   Masking policies need Enterprise edition; on a Standard trial the secure view does the same job.

9. **Weekly brief.** Replace `you@example.com` in `06_weekly_brief.sql` with your verified Snowflake email
   (Snowsight > your profile > verify), run the file top to bottom, and check your inbox. It pulls audience
   risers, under-sponsored risers and top performers from the semantic view, has an open-weight model write
   3 to 5 insights with a recommended action each (numbers only from the governed results), and emails an HTML
   brief. Every send is logged in `BRIEF_LOG`. Suspend the task when the demo is over.

10. **Agent.** Run `08_agent.sql` (after step 8). It creates the Athlete Intelligence agent on the semantic view
    and adds it to Snowflake Intelligence. Open https://ai.snowflake.com, pick it, and ask a sample question.
    It runs with the asker's role: ask "whose contracts are up for renewal, and how much purse is left?" as
    `PARTNERSHIPS_ANALYST` and the dollars come back empty with an explanation; as `TALENT_FINANCE` you get them.
    The brief's button links here.

## If something doesn't work

- **The Ossie procedure isn't available on your trial.** The Ossie procedures are in preview. Ask in the
  Ossie Slack or Snowflake support, or create the view from Snowflake's native semantic view YAML in the
  meantime. Keep the Ossie file as the source of truth either way.
- **A field or metric is rejected.** The spec is version 0.1.1; compare against the examples on Snowflake's
  `SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSSIE_YAML` page, fix the YAML, re-run `python build_sql.py`.
- **`SEMANTIC_VIEW` query syntax errors.** Check clause order against Snowflake's SEMANTIC_VIEW docs.
- **Cortex model not found.** Model availability varies by region; pick another open-weight model from the list.

## Optional: the AWS Ergo swap test

AWS announced Ergo, its open-weight model, at re:Invent on December 1, 2026. It is a large
model aimed at coding and agentic work, so run it through a hosted service rather than on a laptop. When it is available
in Amazon Bedrock in your account, call it with the same prompt from `05_open_model_qa.py` and run the SQL it
returns in Snowflake. Same definitions, a third model, same answer. Check Bedrock's model catalog for its model ID
and pricing first.

## Next increments

- Add a second sport or league with the same model, so one set of definitions serves several properties.
- Add a decisions log: record which athletes were pitched to which sponsors and the outcome, to close the loop.
- Add forecasting: projected audience next quarter per athlete.
- Add an outside-intelligence section to the brief (sports and sponsorship headlines via an external access
  integration, scored for sentiment), kept separate from the governed metrics.
- Port the same Ossie file to dbt MetricFlow or Power BI with the project's converters to show it isn't locked to one tool.
