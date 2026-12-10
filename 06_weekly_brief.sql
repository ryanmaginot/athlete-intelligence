-- Weekly Athlete Intelligence brief: governed metrics + open-model narrative, emailed every Monday.
-- Pattern: the insight comes to the user. Same definitions as the semantic view; nothing computed twice.
-- Replace you@example.com with your own verified email (Snowsight > profile > verify email).
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE ATHLETE_WH;
USE SCHEMA ATHLETE_INTEL.CORE;

-- 1. Email integration (only listed recipients can receive)
CREATE NOTIFICATION INTEGRATION IF NOT EXISTS ATHLETE_BRIEF_EMAIL
  TYPE = EMAIL
  ENABLED = TRUE
  ALLOWED_RECIPIENTS = ('you@example.com');

-- 2. Log of every brief sent (what went out, which model wrote it)
CREATE TABLE IF NOT EXISTS BRIEF_LOG (
  sent_at   TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP(),
  recipient STRING,
  model     STRING,
  html      STRING
);

-- 3. The brief
CREATE OR REPLACE PROCEDURE SEND_WEEKLY_BRIEF(RECIPIENT STRING, MODEL STRING)
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('snowflake-snowpark-python', 'pandas', 'pyarrow')
HANDLER = 'run'
EXECUTE AS OWNER
AS
$$
import datetime as dt
import html
import json
import re

SV = "ATHLETE_INTEL.CORE.ATHLETE_INTELLIGENCE"


def q(session, metrics, dims, order, limit, where=None):
    sql = (f"SELECT * FROM SEMANTIC_VIEW({SV} METRICS {metrics} DIMENSIONS {dims}) "
           + (f"WHERE {where} " if where else "")
           + f"ORDER BY {order} LIMIT {limit}")
    df = session.sql(sql).to_pandas()
    df.columns = [c.lower() for c in df.columns]
    return df


def pct(x):
    return "" if x is None or x != x else f"{x:+.0%}"


def usd(x):
    return "$0" if x is None or x != x else f"${x:,.0f}"


def table(df, cols, fmt):
    head = "".join(f"<th style='text-align:left;padding:4px 10px;border-bottom:1px solid #ccc'>{html.escape(label)}</th>"
                   for _, label in cols)
    rows = ""
    for _, r in df.iterrows():
        cells = "".join(f"<td style='padding:4px 10px'>{html.escape(str(fmt.get(c, str)(r[c])))}</td>" for c, _ in cols)
        rows += f"<tr>{cells}</tr>"
    return f"<table style='border-collapse:collapse;font-size:14px'><tr>{head}</tr>{rows}</table>"


def run(session, recipient, model):
    # Governed numbers, straight from the semantic view
    # "Rising" and "under-sponsored" are the company definitions in the semantic view
    # (audience_trend.is_rising, commercial_status.is_under_sponsored); no thresholds here.
    risers = q(session, "audience_growth, audience_last_3m, active_sponsorship_value_usd, win_rate",
               "athletes.athlete_name, athletes.division, audience_trend.is_rising, commercial_status.is_under_sponsored",
               "audience_growth DESC NULLS LAST", 8, where="is_rising")
    risers["active_sponsorship_value_usd"] = risers["active_sponsorship_value_usd"].fillna(0)
    opportunities = q(session, "audience_growth, active_sponsorship_value_usd",
                      "athletes.athlete_name, athletes.division, audience_trend.is_rising, commercial_status.is_under_sponsored",
                      "audience_growth DESC NULLS LAST", 10, where="is_rising AND is_under_sponsored")
    opportunities["active_sponsorship_value_usd"] = opportunities["active_sponsorship_value_usd"].fillna(0)
    performers = q(session, "win_rate, finish_rate, total_bouts",
                   "athletes.athlete_name, athletes.division", "win_rate DESC NULLS LAST", 8)
    performers = performers[performers["total_bouts"] >= 5]

    # Give the model numbers already formatted and labeled the way a reader sees them, so it cites them exactly
    def fmt(df, spec):
        return [{label: f(r[col]) for label, (col, f) in spec.items()} for _, r in df.iterrows()]

    count = lambda v: f"{v:,.0f}"
    facts = {
        "rising and under-sponsored": fmt(opportunities, {
            "athlete": ("athlete_name", str), "division": ("division", str),
            "audience growth": ("audience_growth", pct),
            "active sponsorship value": ("active_sponsorship_value_usd", usd)}),
        "rising athletes": fmt(risers, {
            "athlete": ("athlete_name", str), "audience growth": ("audience_growth", pct),
            "pageviews in the last 3 months": ("audience_last_3m", count)}),
        "top performers, 5+ fights in this dataset": fmt(performers, {
            "athlete": ("athlete_name", str), "win rate": ("win_rate", lambda v: f"{v:.0%}"),
            "fights": ("total_bouts", count)}),
    }

    # Open-weight model writes the narrative from the governed numbers only
    prompt = (
        "You are writing a weekly brief for a sports partnerships team. Write exactly 3 insights from the JSON "
        "below.\n"
        "Format: one line per insight, written as: <athlete name>: <finding, quoting the number exactly as it "
        "appears in the JSON> -> <one recommended action>.\n"
        "Rules:\n"
        "- Use only names and numbers from the JSON, copied exactly. Do not calculate new numbers.\n"
        "- Describe only what the numbers show. No claims about careers, records, titles, popularity or fan "
        "bases beyond the JSON (never say undefeated or champion).\n"
        "- Win rates cover only the fights in this dataset; say 'in this dataset' if you cite one.\n"
        "- Sponsorship dollar values are synthetic: when you quote one, write '(demo data)' right after the "
        "number, and nowhere else.\n"
        "- Plain text. No bullets, numbering, headings or extra lines.\n\n"
        + json.dumps(facts)
    )
    narrative = session.sql("SELECT AI_COMPLETE(?, ?)", params=[model, prompt]).collect()[0][0]
    if narrative.lstrip().startswith('"'):  # AI_COMPLETE returns the reply as a JSON string
        narrative = json.loads(narrative)
    lines = [re.sub(r"^\s*(?:[-*]|\d+[.)])\s*", "", ln).strip() for ln in narrative.splitlines()]
    insights = "".join(f"<li style='margin-bottom:6px'>{html.escape(ln)}</li>" for ln in lines if ln)

    week = dt.date.today().strftime("%b %d, %Y")
    body = f"""
    <div style='font-family:Arial,Helvetica,sans-serif;color:#1a1a1a;max-width:680px'>
      <h2 style='margin-bottom:4px'>Athlete Intelligence: week of {week}</h2>
      <p style='color:#555;margin-top:0'>Who is rising, who is under-sponsored, and what to do about it.</p>
      <h3>This week's insights</h3>
      <ul>{insights}</ul>
      <h3>Under-sponsored risers</h3>
      {table(opportunities, [("athlete_name", "Athlete"), ("division", "Division"), ("audience_growth", "Audience growth"),
                             ("active_sponsorship_value_usd", "Active deals (demo)")],
             {"audience_growth": pct, "active_sponsorship_value_usd": usd}) if len(opportunities) else "<p>None this week.</p>"}
      <h3>Audience movers</h3>
      {table(risers, [("athlete_name", "Athlete"), ("audience_growth", "Growth"), ("audience_last_3m", "Pageviews, last 3 months")],
             {"audience_growth": pct, "audience_last_3m": lambda v: f"{v:,.0f}"})}
      <h3>Top performers (5+ fights)</h3>
      {table(performers, [("athlete_name", "Athlete"), ("win_rate", "Win rate"), ("finish_rate", "Finish rate"), ("total_bouts", "Fights")],
             {"win_rate": lambda v: f"{v:.0%}", "finish_rate": lambda v: "" if v != v else f"{v:.0%}", "total_bouts": lambda v: f"{v:,.0f}"})}
      <p style='color:#777;font-size:12px;margin-top:24px'>
        Metrics come from the ATHLETE_INTELLIGENCE semantic view, defined once in Apache Ossie. Fight results and
        Wikipedia pageviews are public data; sponsorship data is synthetic for demonstration. Narrative written by {html.escape(model)}.
      </p>
    </div>"""

    subject = f"Athlete Intelligence weekly brief: {week}"
    session.sql(
        "CALL SYSTEM$SEND_SNOWFLAKE_NOTIFICATION("
        "SNOWFLAKE.NOTIFICATION.TEXT_HTML(?), "
        "SNOWFLAKE.NOTIFICATION.EMAIL_INTEGRATION_CONFIG('ATHLETE_BRIEF_EMAIL', ?, ARRAY_CONSTRUCT(?)))",
        params=[body, subject, recipient],
    ).collect()
    session.sql("INSERT INTO BRIEF_LOG (recipient, model, html) VALUES (?, ?, ?)",
                params=[recipient, model, body]).collect()
    return f"Sent '{subject}' to {recipient} using {model}"
$$;

-- 4. Test it now (pick an open-weight model your region offers in Cortex)
CALL SEND_WEEKLY_BRIEF('you@example.com', 'llama3.3-70b');

-- 5. Schedule it: every Monday at 7:00 AM Central
CREATE OR REPLACE TASK WEEKLY_ATHLETE_BRIEF
  WAREHOUSE = ATHLETE_WH
  SCHEDULE = 'USING CRON 0 7 * * MON America/Chicago'
AS
  CALL SEND_WEEKLY_BRIEF('you@example.com', 'llama3.3-70b');

ALTER TASK WEEKLY_ATHLETE_BRIEF RESUME;

-- Run it on demand and check history
EXECUTE TASK WEEKLY_ATHLETE_BRIEF;
SELECT name, state, scheduled_time, error_message
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'WEEKLY_ATHLETE_BRIEF'))
ORDER BY scheduled_time DESC LIMIT 5;

-- When the trial or demo is over, stop it so it doesn't use credits:
-- ALTER TASK WEEKLY_ATHLETE_BRIEF SUSPEND;
