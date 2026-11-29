# Turns the 8 clean CSV files made by 01_Python_Cleaning.ipynb into the SQL file 02_load_staging_data.sql
# Use it when the clean data changes: run it, then run the new file in MySQL Workbench (after 01_create_schema.sql).
#
#   python make_staging_sql.py  path/to/data_clean      (unzip clean_output.zip to get the data_clean folder)
import csv, sys
from pathlib import Path

clean = Path(sys.argv[1] if len(sys.argv) > 1 else "data_clean")

# csv file name, staging table, columns that hold text (all other columns are numbers)
TABLES = [
    ("pollutant",     "stg_pollutant",     {"pollutant_code", "pollutant_name", "exposure_units"}),
    ("economy",       "stg_economy",       set()),
    ("exposure",      "stg_exposure",      {"pollutant_code", "units"}),
    ("burden",        "stg_burden",        {"pollutant_code", "measure", "metric", "sex", "cause", "age_group"}),
    ("deaths_by_age", "stg_deaths_by_age", {"age_group", "pollutant_code"}),
    ("cause_share",   "stg_cause_share",   {"pollutant_code", "cause"}),
    ("pm25_sources",  "stg_pm25_sources",  {"sector"}),
    ("pm25_country",  "stg_pm25_country",  {"country_name", "country_code", "region", "income_group"}),
]

def sql_value(value, is_text):
    if value == "":                      # an empty cell becomes NULL
        return "NULL"
    if is_text:                          # text goes between quotes; a quote inside the text is doubled
        return "'" + value.replace("\\", "\\\\").replace("'", "''") + "'"
    float(value)                         # stops with an error if a number is not a number
    return value

lines = [
    "-- EcoHealth Analytics Platform - star schema (MySQL 8.0)",
    "-- FILE 2 OF 6: load the cleaned data (output of 01_Python_Cleaning.ipynb) into the staging tables.",
    "-- The values below are the rows of the 8 CSV files in clean_output.zip, written as INSERT statements.",
    "-- Run this file after file 1. It only fills the stg_* tables.",
    "",
    "USE ecohealth;",
    "",
]
for name, table, text_columns in TABLES:
    with open(clean / f"{name}.csv", newline="", encoding="utf-8") as f:
        rows = list(csv.reader(f))
    header, body = rows[0], rows[1:]
    lines.append(f"-- {table}: {len(body)} rows")
    for start in range(0, len(body), 400):          # 400 rows per INSERT keeps each statement small
        chunk = body[start:start + 400]
        values = ",\n".join("  (" + ", ".join(sql_value(v, h in text_columns) for h, v in zip(header, r)) + ")" for r in chunk)
        lines.append(f"INSERT INTO {table} ({', '.join(header)}) VALUES\n{values};")
    lines.append("")

Path("02_load_staging_data.sql").write_text("\n".join(lines), encoding="utf-8")
print("Written 02_load_staging_data.sql")
