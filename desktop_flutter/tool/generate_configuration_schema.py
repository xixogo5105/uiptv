#!/usr/bin/env python3
"""Generate Dart schema mirrors from the bundled SQL baseline."""

from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[2]
BASELINE_SCHEMA = ROOT / "desktop_flutter/assets/db/migrations/0000_baseline.sql"
SCHEMA_OUTPUT = ROOT / "desktop_flutter/lib/backend/generated_database_schema.dart"
CONFIGURATION_OUTPUT = ROOT / "desktop_flutter/lib/backend/generated_configuration_schema.dart"


def declared_database_schema(sql: str) -> dict[str, list[str]]:
    """Read table columns from the canonical SQLite CREATE TABLE statements."""

    schema = {}
    declarations = re.compile(
        r"CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+([A-Za-z_][A-Za-z_0-9]*)\s*"
        r"\((.*?)\);",
        re.DOTALL | re.IGNORECASE,
    )
    table_constraints = {"PRIMARY", "FOREIGN", "UNIQUE", "CHECK", "CONSTRAINT"}
    for table_name, body in declarations.findall(sql):
        columns = []
        for declaration in body.split(","):
            match = re.search(r"\b([A-Za-z_][A-Za-z_0-9]*)\b", declaration)
            if match is None:
                continue
            column = match.group(1)
            if column.upper() not in table_constraints:
                columns.append(column)
        if not columns:
            raise ValueError(f"No columns found for {table_name}")
        schema[table_name] = columns
    if not schema:
        raise ValueError("No CREATE TABLE declarations were found in the SQL baseline")
    return schema


def render_database_schema(schema: dict[str, list[str]]) -> str:
    lines = [
        "// GENERATED CODE. DO NOT EDIT.",
        "// Generated from desktop_flutter/assets/db/migrations/0000_baseline.sql by",
        "// tool/generate_configuration_schema.py.",
        "const _generatedDatabaseTableColumnsEncoded = <String, String>{",
    ]
    for table, columns in schema.items():
        lines.append(f"  '{table}': '{' '.join(columns)}',")
    lines.extend([
        "};",
        "",
        "final generatedDatabaseTableColumns = {",
        "  for (final entry in _generatedDatabaseTableColumnsEncoded.entries)",
        "    entry.key: entry.value.split(' '),",
        "};",
        "",
    ])
    return "\n".join(lines)


def main() -> None:
    schema = declared_database_schema(BASELINE_SCHEMA.read_text(encoding="utf-8"))
    columns = schema["Configuration"]
    rendered = [
        "// GENERATED CODE. DO NOT EDIT.",
        "// Generated from desktop_flutter/assets/db/migrations/0000_baseline.sql by",
        "// tool/generate_configuration_schema.py.",
        "const generatedConfigurationColumns = <String>[",
        *(f"  '{column}'," for column in columns),
        "];",
        "",
    ]
    SCHEMA_OUTPUT.write_text(render_database_schema(schema), encoding="utf-8")
    CONFIGURATION_OUTPUT.write_text("\n".join(rendered), encoding="utf-8")
    print(f"Wrote {len(schema)} table declarations to {SCHEMA_OUTPUT}")
    print(f"Wrote {len(columns)} Configuration columns to {CONFIGURATION_OUTPUT}")


if __name__ == "__main__":
    main()
