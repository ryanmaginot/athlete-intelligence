"""
Open-model Q&A on governed definitions (run in a Snowflake Notebook, Python).

The open-weight model never sees raw tables. It reads the Ossie definitions, writes a query
against the governed semantic view, and Snowflake runs it. Swap the model and the answer
should not change, because the definitions live in the semantic layer, not in the model.

Pick an open-weight model your region offers in Cortex (AI & ML > model list in Snowsight,
or the Cortex AISQL docs), for example a Llama, Mistral or other open-weight model.
Trial accounts without a payment method get roughly ten Cortex credits a day; these prompts are small.
"""
import re

from snowflake.snowpark.context import get_active_session

session = get_active_session()
session.sql("USE WAREHOUSE ATHLETE_WH").collect()

SEMANTIC_VIEW = "ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE"
OPEN_MODELS = ["llama3.3-70b", "mistral-large2"]   # edit to open-weight models available in your region

# 1. The governed context: read the model back out of Snowflake as Ossie YAML
ossie_yaml = session.sql(
    f"SELECT SYSTEM$READ_OSSIE_YAML_FROM_SEMANTIC_VIEW('{SEMANTIC_VIEW}')"
).collect()[0][0]

PROMPT = """You write one Snowflake SQL query that answers a business question using ONLY the
semantic view below. Rules:
- Use exactly this shape:
  SELECT * FROM SEMANTIC_VIEW({sv} METRICS <metric names> DIMENSIONS <dataset.field names>)
  optionally followed by WHERE, ORDER BY and LIMIT on the output columns.
- Use only metric and field names that appear in the model. Never query raw tables.
- Use the metric definitions as written; do not invent your own formulas.
- Return only the SQL, no explanation, no code fences.

Semantic model (Apache Ossie YAML):
{yaml}

Question: {question}
"""

READ_ONLY = re.compile(r"^\s*SELECT\b.*\bSEMANTIC_VIEW\s*\(", re.IGNORECASE | re.DOTALL)
FORBIDDEN = re.compile(r"\b(INSERT|UPDATE|DELETE|MERGE|DROP|CREATE|ALTER|GRANT|CALL|COPY|PUT)\b", re.IGNORECASE)


def ask(question, model):
    prompt = PROMPT.format(sv=SEMANTIC_VIEW, yaml=ossie_yaml, question=question)
    sql = session.sql("SELECT AI_COMPLETE(?, ?)", params=[model, prompt]).collect()[0][0]
    sql = sql.strip().strip("`").removeprefix("sql").strip().rstrip(";")
    # Guardrail: read-only, one statement, governed view only
    if not READ_ONLY.match(sql) or FORBIDDEN.search(sql) or ";" in sql:
        raise ValueError(f"Rejected SQL from {model}:\n{sql}")
    print(f"--- {model}\n{sql}\n")
    return session.sql(sql).to_pandas()


QUESTION = "Which athletes are rising in audience but under-sponsored? Show the top 10 by audience growth."

results = {}
for m in OPEN_MODELS:
    try:
        results[m] = ask(QUESTION, m)
        print(results[m].head(10))
    except Exception as e:
        print(f"{m}: {e}")

# 2. The proof: different models, same governed answer
if len(results) == 2:
    a, b = list(results.values())
    same = a.round(6).sort_values(list(a.columns)).reset_index(drop=True).equals(
        b.round(6).sort_values(list(b.columns)).reset_index(drop=True)
    )
    print("Both models returned the same governed answer:", same)
