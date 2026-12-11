-- Weekly Athlete Intelligence brief: governed metrics + open-model narrative, emailed every Monday.
-- Pattern: the insight comes to the user. Same definitions as the semantic view; nothing computed twice.
-- Replace you@example.com with your own verified email (Snowsight > profile > verify email).
-- Running it with the Snowflake CLI? Use `snow sql --enable-templating NONE -f 06_weekly_brief.sql`,
-- or the CLI reads parts of the email HTML as its own template syntax.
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


# Look and feel. Colors are a black, red and white palette for the demo, not official brand assets.
INK, RED, PAPER, MUTED, LINE, ZEBRA, GREEN = "#111111", "#D20A0A", "#FFFFFF", "#6B6B6B", "#E6E6E6", "#F7F7F7", "#1B7F3B"
FONT = "Arial,Helvetica,sans-serif"
# The call-to-action button opens Snowflake Intelligence, where the Athlete Intelligence agent (08_agent.sql)
# answers follow-up questions from the same semantic view as this brief.
CTA_URL = "https://ai.snowflake.com/"
CTA_LABEL = "Ask the Athlete Intelligence agent"


def table(df, cols, fmt, good=()):
    head = "".join(
        f"<th align='left' style='font:bold 11px {FONT};color:{MUTED};text-transform:uppercase;"
        f"letter-spacing:.5px;padding:8px 12px;border-bottom:2px solid {INK}'>{html.escape(label)}</th>"
        for _, label in cols)
    rows = ""
    for i, (_, r) in enumerate(df.iterrows()):
        bg = ZEBRA if i % 2 else PAPER
        cells = ""
        for j, (c, _) in enumerate(cols):
            val = html.escape(str(fmt.get(c, str)(r[c])))
            color = GREEN if c in good and val.startswith("+") else INK
            weight = "bold" if j == 0 else "normal"
            cells += (f"<td style='font:{weight} 14px {FONT};color:{color};padding:9px 12px;"
                      f"border-bottom:1px solid {LINE}'>{val}</td>")
        rows += f"<tr style='background:{bg}'>{cells}</tr>"
    return (f"<table role='presentation' width='100%' cellpadding='0' cellspacing='0' "
            f"style='border-collapse:collapse'><tr>{head}</tr>{rows}</table>")


def section(title, inner):
    return (f"<tr><td style='padding:28px 32px 0 32px'>"
            f"<div style='font:bold 13px {FONT};color:{RED};text-transform:uppercase;letter-spacing:1.5px;"
            f"margin-bottom:12px'>{html.escape(title)}</div>{inner}</td></tr>")


def stat(value, label):
    return (f"<td width='33%' align='center' style='padding:16px 8px;background:{ZEBRA};border-top:3px solid {RED}'>"
            f"<div style='font:bold 30px {FONT};color:{INK}'>{value}</div>"
            f"<div style='font:12px {FONT};color:{MUTED};margin-top:4px'>{html.escape(label)}</div></td>")


def insight_card(line):
    # "<athlete>: <finding> -> <action>"; fall back to the whole line if the model drifts
    name, _, rest = line.partition(":")
    finding, _, action = rest.partition("->")
    if not finding.strip():
        name, finding, action = "", line, ""
    name_html = f"<div style='font:bold 15px {FONT};color:{INK}'>{html.escape(name.strip())}</div>" if name else ""
    cap = lambda t: t.strip()[:1].upper() + t.strip()[1:]
    action_html = (f"<div style='font:bold 14px {FONT};color:{INK};margin-top:8px'>"
                   f"<span style='color:{RED}'>&#8594;</span> {html.escape(cap(action))}</div>") if action.strip() else ""
    return (f"<tr><td style='padding:14px 16px;border-left:4px solid {RED};background:{ZEBRA}'>{name_html}"
            f"<div style='font:14px {FONT};color:#333333;margin-top:4px'>{html.escape(cap(finding))}</div>"
            f"{action_html}</td></tr><tr><td style='height:10px;line-height:10px;font-size:0'>&nbsp;</td></tr>")


def button(url, label):
    # Table-based "bulletproof" button so it renders in Gmail and Outlook
    return (f"<table role='presentation' cellpadding='0' cellspacing='0' align='center'><tr>"
            f"<td bgcolor='{RED}' style='border-radius:4px'>"
            f"<a href='{html.escape(url)}' target='_blank' style='display:inline-block;padding:14px 32px;"
            f"font:bold 15px {FONT};color:{PAPER};text-decoration:none;letter-spacing:.5px'>"
            f"{html.escape(label)} &#8594;</a></td></tr></table>")


def run(session, recipient, model):
    # Governed numbers, straight from the semantic view
    # "Rising" and "under-sponsored" are the company definitions in the semantic view
    # (audience_trend.is_rising, commercial_status.is_under_sponsored); no thresholds here.
    risers = q(session, "audience_growth, audience_last_3m, active_sponsorship_value_usd, win_rate",
               "athletes.athlete_name, athletes.division, audience_trend.is_rising, commercial_status.is_under_sponsored",
               "audience_growth DESC NULLS LAST", 8, where="is_rising")
    risers["active_sponsorship_value_usd"] = risers["active_sponsorship_value_usd"].fillna(0)
    opportunities = q(session, "audience_growth, active_sponsorship_value_usd, total_bouts",
                      "athletes.athlete_name, athletes.division, audience_trend.is_rising, commercial_status.is_under_sponsored",
                      "audience_growth DESC NULLS LAST", 10, where="is_rising AND is_under_sponsored")
    opportunities["active_sponsorship_value_usd"] = opportunities["active_sponsorship_value_usd"].fillna(0)
    performers = q(session, "win_rate, finish_rate, total_bouts",
                   "athletes.athlete_name, athletes.division", "win_rate DESC NULLS LAST", 8)
    performers = performers[performers["total_bouts"] >= 5]
    renewals = q(session, "contract_bouts_remaining",
                 "athletes.athlete_name, contracts.is_expiring_soon", "athlete_name", 50, where="is_expiring_soon")

    # Give the model numbers already formatted and labeled the way a reader sees them, so it cites them exactly
    def fmt(df, spec):
        return [{label: f(r[col]) for label, (col, f) in spec.items()} for _, r in df.iterrows()]

    count = lambda v: f"{v:,.0f}"
    facts = {
        "rising and under-sponsored": fmt(opportunities, {
            "athlete": ("athlete_name", str), "division": ("division", str),
            "audience growth": ("audience_growth", pct),
            "active sponsorship value": ("active_sponsorship_value_usd", usd),
            "fights in this dataset": ("total_bouts", count)}),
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
        "- Recommend a sponsorship or investment action only for athletes with 5 or more fights in this "
        "dataset. For an athlete with fewer than 5, pair the fight count with another number from the JSON "
        "(such as audience growth) in the finding, and make the action a concrete wait-and-see step. "
        "Example: 'Audience up +40% on only 3 fights in this dataset -> Track the next few fights before "
        "making a sponsorship offer.'\n"
        "- Write findings and actions the way a partnerships manager would say them: short, plain sentences, "
        "starting with a verb for the action. Actions contain no numbers or dollar amounts; never propose "
        "a deal size. Do not restate these rules or mention 'the sample' or "
        "'the JSON'.\n"
        "- Sponsorship dollar values are synthetic: when you quote one, write '(demo data)' right after the "
        "number, and nowhere else.\n"
        "- Plain text. No bullets, numbering, headings or extra lines.\n\n"
        + json.dumps(facts)
    )
    narrative = session.sql("SELECT AI_COMPLETE(?, ?)", params=[model, prompt]).collect()[0][0]
    if narrative.lstrip().startswith('"'):  # AI_COMPLETE returns the reply as a JSON string
        narrative = json.loads(narrative)
    lines = [re.sub(r"^\s*(?:[-*]|\d+[.)])\s*", "", ln).strip() for ln in narrative.splitlines()]
    cards = "".join(insight_card(ln) for ln in lines if ln)

    week = dt.date.today().strftime("%b %d, %Y")
    preheader = (f"{len(opportunities)} rising athletes are under-sponsored and {len(renewals)} contracts "
                 f"are up for renewal this week.")
    body = f"""<!DOCTYPE html><html><body style='margin:0;padding:0;background:#EDEDED'>
<div style='display:none;max-height:0;overflow:hidden'>{html.escape(preheader)}</div>
<table role='presentation' width='100%' cellpadding='0' cellspacing='0' style='background:#EDEDED'><tr><td align='center' style='padding:24px 12px'>
<table role='presentation' width='640' cellpadding='0' cellspacing='0' style='max-width:640px;width:100%;background:{PAPER}'>
  <tr><td style='background:{INK};padding:28px 32px 24px 32px'>
    <div style='font:bold 12px {FONT};color:{RED};letter-spacing:3px;text-transform:uppercase'>Weekly brief</div>
    <div style='font:bold 28px {FONT};color:{PAPER};margin-top:6px'>Athlete Intelligence</div>
    <div style='font:14px {FONT};color:#BBBBBB;margin-top:6px'>Week of {week} &middot; who is rising, who is under-sponsored, and what to do next</div>
  </td></tr>
  <tr><td style='height:4px;line-height:4px;font-size:0;background:{RED}'>&nbsp;</td></tr>
  <tr><td style='padding:24px 32px 0 32px'>
    <table role='presentation' width='100%' cellpadding='0' cellspacing='0'><tr>
      {stat(len(risers), "Rising athletes")}<td width='8'></td>
      {stat(len(opportunities), "Rising & under-sponsored")}<td width='8'></td>
      {stat(len(renewals), "Contracts up for renewal")}
    </tr></table>
  </td></tr>
  {section("This week's insights", f"<table role='presentation' width='100%' cellpadding='0' cellspacing='0'>{cards}</table>")}
  {section("Rising and under-sponsored", table(opportunities, [("athlete_name", "Athlete"), ("division", "Division"),
      ("audience_growth", "Audience growth"), ("active_sponsorship_value_usd", "Active deal value (demo)")],
      {"audience_growth": pct, "active_sponsorship_value_usd": usd}, good=("audience_growth",))
      if len(opportunities) else f"<p style='font:14px {FONT}'>None this week.</p>")}
  {section("Audience movers", table(risers, [("athlete_name", "Athlete"), ("audience_growth", "Growth"),
      ("audience_last_3m", "Pageviews, last 3 months")],
      {"audience_growth": pct, "audience_last_3m": lambda v: f"{v:,.0f}"}, good=("audience_growth",)))}
  {section("Top performers (5+ fights)", table(performers, [("athlete_name", "Athlete"), ("win_rate", "Win rate"),
      ("finish_rate", "Finish rate"), ("total_bouts", "Fights")],
      {"win_rate": lambda v: f"{v:.0%}", "finish_rate": lambda v: "" if v != v else f"{v:.0%}",
       "total_bouts": lambda v: f"{v:,.0f}"}))}
  <tr><td align='center' style='padding:36px 32px 8px 32px'>
    <div style='font:bold 18px {FONT};color:{INK};margin-bottom:6px'>Want to go deeper?</div>
    <div style='font:14px {FONT};color:{MUTED};margin-bottom:18px'>Ask about any athlete in plain English. The agent answers from the same governed definitions as this brief, and contract purse figures are visible to the talent finance role only.</div>
    {button(CTA_URL, CTA_LABEL)}
  </td></tr>
  <tr><td style='padding:28px 32px;border-top:1px solid {LINE}'>
    <div style='font:12px {FONT};color:{MUTED};line-height:18px'>
      Metrics come from the ATHLETE_INTELLIGENCE semantic view, defined once in Apache Ossie. Fight results and
      Wikipedia pageviews are public data; sponsorship and contract data are synthetic. Insights written by
      {html.escape(model)} from the governed numbers only. Prototype for demonstration; not affiliated with or
      endorsed by any league or promotion.
    </div>
  </td></tr>
</table></td></tr></table></body></html>"""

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
