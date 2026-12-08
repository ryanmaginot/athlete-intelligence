"""Regenerate 03_semantic_view.sql after editing the Ossie YAML."""
from pathlib import Path
yaml_text = Path("athlete_intelligence.ossie.yaml").read_text()
assert "$$" not in yaml_text, "YAML must not contain $$"
sql = Path("03_semantic_view.sql").read_text()
start = sql.index("$$\n") + 3
end = sql.index("$$\n);")
Path("03_semantic_view.sql").write_text(sql[:start] + yaml_text + sql[end:])
print("03_semantic_view.sql updated")
