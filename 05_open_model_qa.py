"""
Open-model Q&A on governed definitions (run in a Snowflake Notebook, Python).

The open-weight model never sees raw tables. It reads the Ossie definitions, writes a query
against the governed semantic view, and Snowflake runs it. Swap the model and the answer
should not change, because the definitions live in the semantic layer, not in the model.

Pick an open-weight model your region offers in Cortex (AI & ML > model list in Snowsight,
or the Cortex AISQL docs), for example a Llama, Mistral or other open-weight model.
Trial accounts without a payment method get roughly ten Cortex credits a day; these prompts are small.
"""

import json
import re

from snowflake.snowpark.context import get_active_session

session = get_active_session()
session.sql("USE WAREHOUSE ATHLETE_WH").collect()

SEMANTIC_VIEW = "ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE"
# Two open-weight models from different vendors. Edit to models your region offers
# (mistral-large2, llama4-maverick and deepseek-v3 are retired in Cortex as of Dec 2026).
OPEN_MODELS = ["llama3.3-70b", "mistral-large3"]

# 1. The governed context: read the model back out of Snowflake as Ossie YAML
ossie_yaml = session.sql(
    f"SELECT SYSTEM$READ_OSSIE_YAML_FROM_SEMANTIC_VIEW('{SEMANTIC_VIEW}')"
).collect()[0][0]

PROMPT = """You write one Snowflake SQL query that answers a business question using ONLY the
semantic view below. Rules:
- Use exactly this shape:
  SELECT * FROM SEMANTIC_VIEW({sv} METRICS <metric names> DIMENSIONS <dataset.field names>)
  optionally followed by WHERE, ORDER BY and LIMIT on the output columns.
- Outside the parentheses, refer to output columns by their bare names, without the dataset
  prefix: ORDER BY total_bouts DESC, not ORDER BY bouts.total_bouts DESC.
- Every column used in WHERE or ORDER BY must also be listed in METRICS or DIMENSIONS.
- Use only metric and field names that appear in the model. Never query raw tables.
- Use the metric definitions as written; do not invent your own formulas.
- Return only the SQL, no explanation, no code fences.

Semantic model (Apache Ossie YAML):
{yaml}

Question: {question}
"""

READ_ONLY = re.compile(r"^\s*SELECT\b.*\bSEMANTIC_VIEW\s*\(", re.IGNORECASE | re.DOTALL)
FORBIDDEN = re.compile(r"\b(INSERT|UPDATE|DELETE|MERGE|DROP|CREATE|ALTER|GRANT|CALL|COPY|PUT)\b", re.IGNORECASE)


generated_sql = {}


def ask(question, model, retries=1):
    prompt = PROMPT.format(sv=SEMANTIC_VIEW, yaml=ossie_yaml, question=question)
    for attempt in range(retries + 1):
        sql = write_sql(model, prompt)
        try:
            return session.sql(sql).to_pandas()
        except Exception as e:
            if attempt == retries:
                raise
            # One self-correction: show the model Snowflake's error and its own SQL
            print(f"{model} attempt {attempt + 1} failed, retrying: {e}")
            prompt += f"\nYour previous SQL:\n{sql}\nSnowflake returned this error:\n{e}\nWrite a corrected query.\n"


def write_sql(model, prompt):
    sql = session.sql("SELECT AI_COMPLETE(?, ?)", params=[model, prompt]).collect()[0][0]
    if sql.lstrip().startswith('"'):  # AI_COMPLETE returns the reply as a JSON string
        sql = json.loads(sql)
    sql = sql.strip().strip("`").removeprefix("sql").strip().rstrip(";")
    generated_sql[model] = sql
    # Guardrail: read-only, one statement, governed view only
    if not READ_ONLY.match(sql) or FORBIDDEN.search(sql) or ";" in sql:
        raise ValueError(f"Rejected SQL from {model}:\n{sql}")
    print(f"--- {model}\n{sql}\n")
    return sql


QUESTION = "Which athletes are rising in audience but under-sponsored? Show the top 10 by audience growth."

results, errors = {}, {}
for m in OPEN_MODELS:
    try:
        results[m] = ask(QUESTION, m)
        print(results[m].head(10))
    except Exception as e:
        errors[m] = str(e)
        print(f"{m}: {e}")

# 2. The proof: different models, same governed answer.
# The models may add different supporting columns, so compare the answer itself:
# the same athletes, in the same order.
def athletes(df):
    col = next(c for c in df.columns if c.upper() == "ATHLETE_NAME")
    return list(df[col])


same = None
if len(results) == 2:
    a, b = (athletes(df) for df in results.values())
    same = a == b
    for m, df in results.items():
        print(m, "->", athletes(df))
    print("Both models returned the same governed answer:", same)

# 3. Audit trail: log every run (model, SQL it wrote, answer) so answers can be reviewed later

session.sql("""CREATE TABLE IF NOT EXISTS ATHLETE_INTEL.CORE.OPEN_MODEL_QA_RUNS (
  run_ts TIMESTAMP_LTZ, model STRING, question STRING, generated_sql STRING,
  row_count NUMBER, result_json VARIANT, error STRING, models_agree BOOLEAN)""").collect()
for m in OPEN_MODELS:
    df = results.get(m)
    session.sql(
        "INSERT INTO ATHLETE_INTEL.CORE.OPEN_MODEL_QA_RUNS "
        "SELECT CURRENT_TIMESTAMP(), ?, ?, ?, ?, PARSE_JSON(?), ?, ?",
        params=[m, QUESTION, generated_sql.get(m), None if df is None else len(df),
                None if df is None else df.to_json(orient="records"), errors.get(m), same],
    ).collect()
