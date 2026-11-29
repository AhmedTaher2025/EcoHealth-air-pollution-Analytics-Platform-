# EcoHealth Analytics Platform - export from MySQL to Excel and to CSV files for Power BI
# -------------------------------------------------------------------------------------------
# What it does: reads the views and tables of the MySQL database "ecohealth" (built by 01-04 .sql files)
# and writes  1) EcoHealth_Master.xlsx   2) powerbi_tables/*.csv
# How to run:  pip install pandas sqlalchemy pymysql openpyxl
#              python export_from_mysql.py            (type your MySQL password when asked)
# Optional:    python export_from_mysql.py root 127.0.0.1   (user and host)

import sys, getpass
from pathlib import Path
from decimal import Decimal

import pandas as pd
from sqlalchemy import create_engine, text
from openpyxl import load_workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

USER = sys.argv[1] if len(sys.argv) > 1 else "root"
HOST = sys.argv[2] if len(sys.argv) > 2 else "127.0.0.1"
PASSWORD = sys.argv[3] if len(sys.argv) > 3 else getpass.getpass(f"MySQL password for {USER}: ")

engine = create_engine(f"mysql+pymysql://{USER}:{PASSWORD}@{HOST}/ecohealth")

def run_sql(query):
    # run a SELECT and return a table; MySQL DECIMAL values are turned into normal numbers
    df = pd.read_sql(text(query), engine)
    for col in df.columns:
        first = df[col].dropna()
        if len(first) and isinstance(first.iloc[0], Decimal):
            df[col] = df[col].astype(float)
    return df

# The validation table comes from 05_checks.sql (same query, so Excel and MySQL always agree)
checks_sql = Path(__file__).with_name("05_checks.sql").read_text()
checks_sql = checks_sql[checks_sql.index("SELECT check_name"):checks_sql.index(") checks;") + len(") checks")]
model_checks = run_sql(checks_sql)
assert (model_checks["status"] == "PASS").all(), "a validation check failed: run 05_checks.sql in MySQL"

readme = pd.DataFrame([
    ("Project", "EcoHealth Analytics Platform - DEPI Final Project"),
    ("Question", "How does air pollution in Egypt affect health, and what is the economic context?"),
    ("Coverage", "Egypt, national level, yearly, 1990 to 2023 (economy table runs to 2025)"),
    ("Pipeline", "Raw CSV files -> Python cleaning (01_Python_Cleaning.ipynb) -> SQL star schema in MySQL 8.0 (2_SQL_Model_MySQL/*.sql) -> this workbook -> Power BI"),
    ("Model", "Star schema: 7 dimension tables (dim_*) and 7 fact tables (fact_*). Keys: year_key, pollutant_key, measure_key, age_group_key, cause_key, sector_key, country_key"),
    ("Sheet: Master", "FLAT TABLE. One row per year, every measure in its own column (view v_master_year)"),
    ("Sheet: Exposure_vs_Health", "One row per year per pollutant (view v_exposure_vs_health). Best shape for a Pollutant slicer"),
    ("Sheet: Economic_Cost", "DALYs x GDP per capita, per pollutant (view v_economic_cost). An estimate, see the assumption"),
    ("Sheet: Egypt_vs_World", "Egypt's PM2.5 rank among all countries per year (view v_egypt_vs_world)"),
    ("Sheets: dim_*, fact_*", "The star schema tables exactly as stored in the database"),
    ("Documentation sheets", "Model_Checks, Relationships, Data_Dictionary"),
    ("Imputation", "Missing values were replaced by the MEDIAN of the published years of the same series. They are estimates, not published data, because no report exists for those years. Every estimate is flagged (is_imputed = 1) and the published value is kept in the *_raw column"),
    ("Limitation 1", "All data is national. There is no governorate level"),
    ("Limitation 2", "Deaths and DALYs are model estimates (Global Burden of Disease) derived from exposure, not hospital records. A correlation between exposure and attributable deaths is therefore partly built in"),
    ("Limitation 3", "Ozone is published to 2020 and NO2 has gaps. A median is a constant, so it hides any real trend in the estimated years. Do not read trends inside imputed years"),
    ("Limitation 4", "NO2 has DALYs only (no deaths measure). DALYs and deaths of different pollutants overlap and must never be added together"),
    ("Limitation 5", "Age, cause and source tables are single snapshots. The source files do not state their year"),
    ("Limitation 6", "GDP and health spending are in current US dollars and are affected by currency devaluation. The economic cost is an assumption-based estimate (DALY = GDP per capita x multiplier), not a measured cost"),
    ("Health expenditure check", "Health expenditure (% of GDP) was checked against the World Bank API (series SH.XPD.CHEX.GD.ZS): the 24 published years match. The World Bank has no value for 1990-1999"),
], columns=["Item", "Description"])

relationships = pd.DataFrame([
    ("fact_exposure", "dim_year", "year_key", "many to one", "Foreign key"),
    ("fact_exposure", "dim_pollutant", "pollutant_key", "many to one", "Foreign key"),
    ("fact_burden", "dim_year", "year_key", "many to one", "Foreign key"),
    ("fact_burden", "dim_pollutant", "pollutant_key", "many to one", "Foreign key"),
    ("fact_burden", "dim_measure", "measure_key", "many to one", "Foreign key"),
    ("fact_economy", "dim_year", "year_key", "one to one", "Foreign key and primary key"),
    ("fact_deaths_by_age", "dim_age_group", "age_group_key", "many to one", "Foreign key"),
    ("fact_deaths_by_age", "dim_pollutant", "pollutant_key", "many to one", "Foreign key"),
    ("fact_cause_share", "dim_cause", "cause_key", "many to one", "Foreign key"),
    ("fact_cause_share", "dim_pollutant", "pollutant_key", "many to one", "Foreign key"),
    ("fact_pm25_sources", "dim_sector", "sector_key", "one to one", "Foreign key and primary key"),
    ("fact_pm25_country", "dim_country", "country_key", "many to one", "Foreign key"),
    ("fact_pm25_country", "dim_year", "year_key", "many to one", "Foreign key"),
    ("fact_exposure and fact_burden", "each other", "year_key + pollutant_key", "one to many", "NOT a direct relationship in Power BI. Both connect through dim_year and dim_pollutant"),
], columns=["From table", "To table", "Linked on", "Relationship", "Note"])

SGA = "State of Global Air (Health Effects Institute / IHME Global Burden of Disease)"
WB = "World Bank, World Development Indicators"
CALC = "Calculated in SQL"
D = []                                    # (object, column, meaning, unit, source); object '*' applies everywhere
def add(obj, col, meaning, unit, source): D.append((obj, col, meaning, unit, source))

add("*", "year", "Calendar year. Key that links all yearly tables", "year", "-")
add("*", "year_key", "Calendar year used as the key of dim_year", "year", "-")
add("*", "period", "Group of years: 1990-1999, 2000-2009, 2010-2019, 2020-2025", "text", "dim_year")
add("*", "decade", "Decade of the year (1990s ...)", "text", "dim_year")
add("*", "has_health_data", "1 if pollution and health data exist for the year (1990-2023)", "0/1", "dim_year")
add("*", "population", "Total population of Egypt, midyear estimate", "persons", WB + " (SP.POP.TOTL)")
add("*", "pollutant_key", "Surrogate key of the pollutant", "integer", "dim_pollutant")
add("*", "pollutant_code", "Short code: pm25, ozone, no2, hap", "text", "dim_pollutant")
add("*", "pollutant_name", "Readable name of the pollutant", "text", "dim_pollutant")
add("*", "pollutant_type", "Ambient (outdoor air) or Household (indoor, cooking fuel)", "text", "dim_pollutant")
add("*", "exposure_units", "Unit of the exposure value. Differs by pollutant", "text", "dim_pollutant")
add("*", "has_death_measure", "1 if the source gives deaths for this pollutant. 0 for NO2", "0/1", "dim_pollutant")
add("*", "measure_key", "Surrogate key of the measure", "integer", "dim_measure")
add("*", "measure_code", "death or daly", "text", "dim_measure")
add("*", "measure_name", "Deaths or DALYs", "text", "dim_measure")
add("*", "measure_unit", "Unit of the measure", "text", "dim_measure")
add("*", "age_group_key", "Surrogate key of the age group", "integer", "dim_age_group")
add("*", "age_group", "Age band as published", "text", SGA)
add("*", "age_order", "Sort order of the age band, youngest = 1", "integer", "Added in cleaning")
add("*", "age_band", "Four broad age bands used for charts", "text", "dim_age_group")
add("*", "cause_key", "Surrogate key of the disease", "integer", "dim_cause")
add("*", "cause", "Disease the deaths are attributed to", "text", SGA)
add("*", "sector_key", "Surrogate key of the emitting sector", "integer", "dim_sector")
add("*", "sector", "Emitting sector of PM2.5", "text", SGA + ", GBD MAPS study")
add("*", "origin", "Natural (windblown dust) or Human activity and other", "text", "dim_sector")
add("*", "country_key", "Surrogate key of the country", "integer", "dim_country")
add("*", "country_code", "ISO country code", "text", WB)
add("*", "country_name", "Country name", "text", WB)
add("*", "region", "World Bank region", "text", WB + " country metadata")
add("*", "income_group", "World Bank income group", "text", WB + " country metadata")
add("*", "exposure_lower", "Lower bound of the exposure estimate (uncertainty interval)", "same as exposure", SGA)
add("*", "exposure_upper", "Upper bound of the exposure estimate (uncertainty interval)", "same as exposure", SGA)
add("*", "burden_lower", "Lower bound of the estimate. A negative value means high uncertainty", "number per year", SGA)
add("*", "burden_upper", "Upper bound of the estimate", "number per year", SGA)
add("*", "burden_mean", "Estimated number of deaths or DALYs (all ages, both sexes, all causes)", "number per year", SGA)
add("fact_exposure", "exposure_mean", "Exposure exactly as published. Empty where the source has no value", "see exposure_units", SGA)
add("fact_exposure", "exposure_filled", "Published value, or the MEDIAN of the published years where it is missing", "see exposure_units", SGA + "; median calculated in Python")
add("fact_exposure", "is_imputed", "1 = the value is our median estimate, 0 = published", "0/1", "Python cleaning step")
add("fact_economy", "gdp_current_usd", "Gross Domestic Product", "current US$", WB + " (NY.GDP.MKTP.CD)")
add("fact_economy", "gdp_per_capita_usd", "GDP divided by population", "current US$ per person", WB + " (NY.GDP.PCAP.CD)")
add("fact_economy", "health_exp_pct_gdp", "Current health expenditure as published. 2000-2023 only", "% of GDP", WB + " (SH.XPD.CHEX.GD.ZS)")
add("fact_economy", "health_exp_pct_gdp_filled", "Published value, or the median of the published years where missing", "% of GDP", "Median calculated in Python")
add("fact_economy", "health_exp_is_imputed", "1 = estimated with the median", "0/1", "Python cleaning step")
add("fact_economy", "pop_65plus_pct", "Share of the population aged 65 and over", "% of population", WB + " (SP.POP.65UP.TO.ZS), UN World Population Prospects")
add("fact_deaths_by_age", "deaths", "PM2.5 deaths in the age band. Single snapshot, year not stated in the source", "deaths", SGA)
add("fact_cause_share", "attributable_pct", "Share of deaths from the disease that is attributable to the pollutant", "%", SGA)
add("fact_cause_share", "not_attributable_pct", "100 minus attributable_pct", "%", SGA)
add("fact_pm25_sources", "contribution_pct", "Share of PM2.5 coming from the sector", "%", SGA + ", GBD MAPS study")
add("fact_pm25_country", "pm25_exposure", "PM2.5 exposure of the country in that year", "micrograms per cubic metre", WB + " (EN.ATM.PM25.MC.M3)")
add("assumption", "assumption_name", "Name of the assumption", "text", "Project decision")
add("assumption", "value", "Value of the assumption", "number", "Project decision")
add("assumption", "description", "What the assumption means", "text", "Project decision")
# long view
add("v_exposure_vs_health", "exposure_raw", "Exposure as published. Empty in imputed years", "see exposure_units", SGA)
add("v_exposure_vs_health", "exposure", "Exposure used in analysis (published, or median estimate)", "see exposure_units", "fact_exposure.exposure_filled")
add("v_exposure_vs_health", "exposure_is_imputed", "1 = estimate", "0/1", "fact_exposure.is_imputed")
add("v_exposure_vs_health", "deaths", "Deaths attributable to the pollutant. Empty for NO2", "deaths per year", SGA)
add("v_exposure_vs_health", "deaths_per_100k", "deaths x 100,000 / population", "per 100,000 people", CALC)
add("v_exposure_vs_health", "dalys", "Disability-adjusted life years attributable to the pollutant", "DALYs per year", SGA)
add("v_exposure_vs_health", "dalys_per_100k", "dalys x 100,000 / population", "per 100,000 people", CALC)
# economic cost
add("v_economic_cost", "dalys", "DALYs attributable to the pollutant", "DALYs per year", SGA)
add("v_economic_cost", "gdp_per_capita_usd", "GDP per capita of that year", "current US$", WB)
add("v_economic_cost", "dalys_value_multiplier", "Value of one DALY as a multiple of GDP per capita (assumption)", "multiple", "assumption table")
add("v_economic_cost", "cost_million_usd", "dalys x gdp_per_capita x multiplier / 1,000,000. An ESTIMATE. Never add across pollutants", "million current US$", CALC)
add("v_economic_cost", "cost_pct_of_gdp", "Estimated cost as a share of GDP", "% of GDP", CALC)
# egypt vs world
add("v_egypt_vs_world", "egypt_pm25", "Egypt's PM2.5 exposure", "micrograms per cubic metre", WB + " (EN.ATM.PM25.MC.M3)")
add("v_egypt_vs_world", "average_of_countries", "Simple average across countries, not weighted by population", "micrograms per cubic metre", CALC)
add("v_egypt_vs_world", "egypt_vs_average_ratio", "egypt_pm25 / average_of_countries", "ratio", CALC)
add("v_egypt_vs_world", "egypt_rank", "Egypt's position that year. 1 = most polluted country", "rank", CALC)
add("v_egypt_vs_world", "countries_compared", "Number of countries with a value that year", "count", CALC)
# master
add("v_master_year", "gdp_current_usd", "Gross Domestic Product", "current US$", WB + " (NY.GDP.MKTP.CD)")
add("v_master_year", "gdp_per_capita_usd", "GDP divided by population", "current US$ per person", WB + " (NY.GDP.PCAP.CD)")
add("v_master_year", "pop_65plus_pct", "Share of the population aged 65 and over", "% of population", WB)
add("v_master_year", "health_exp_pct_gdp_raw", "Health expenditure as published. Empty before 2000", "% of GDP", WB)
add("v_master_year", "health_exp_pct_gdp", "Health expenditure used in analysis (published, or median estimate)", "% of GDP", "Median calculated in Python")
add("v_master_year", "health_exp_is_imputed", "1 = estimate", "0/1", "Python cleaning step")
add("v_master_year", "health_exp_total_usd", "gdp_current_usd x health_exp_pct_gdp / 100. An estimate where health_exp_is_imputed = 1", "current US$", CALC)
for col, unit in [("pm25_exposure_ugm3", "micrograms per cubic metre"), ("ozone_exposure_ppb", "parts per billion"),
                  ("no2_exposure_ugm3", "micrograms per cubic metre"), ("household_solid_fuel_pct", "% of population")]:
    add("v_master_year", col + "_raw", "Exposure as published. Empty in imputed years", unit, SGA)
    add("v_master_year", col, "Exposure used in analysis (published, or median estimate)", unit, SGA + "; median calculated in Python")
    add("v_master_year", col + "_is_imputed", "1 = estimate (median), 0 = published", "0/1", "Python cleaning step")
for n, label in [("pm25_deaths", "ambient PM2.5"), ("ozone_deaths", "ambient ozone"), ("household_deaths", "household air pollution")]:
    add("v_master_year", n, f"Deaths attributable to {label}", "deaths per year", SGA)
    add("v_master_year", n + "_per_100k", f"{n} x 100,000 / population", "per 100,000 people", CALC)
for n, label in [("pm25_dalys", "ambient PM2.5"), ("ozone_dalys", "ambient ozone"), ("no2_dalys", "NO2"), ("household_dalys", "household air pollution")]:
    add("v_master_year", n, f"DALYs attributable to {label}", "DALYs per year", SGA)
    add("v_master_year", n + "_per_100k", f"{n} x 100,000 / population", "per 100,000 people", CALC)
dictionary = pd.DataFrame(D, columns=["Object", "Column", "Meaning", "Unit", "Source"])


# every column of every table and view must be documented
info = run_sql("""
    SELECT table_name AS obj, column_name AS col
    FROM information_schema.columns
    WHERE table_schema = 'ecohealth' AND table_name NOT LIKE 'stg\\_%'
""")
missing = []
for obj, col in zip(info["obj"], info["col"]):
    documented = set(dictionary.loc[dictionary["Object"].isin([obj, "*"]), "Column"])
    if col not in documented:
        missing.append((obj, col))
assert not missing, missing
print("Data dictionary rows:", len(dictionary), "| objects documented:", info["obj"].nunique())

ORDER_BY = {"fact_economy": "year_key", "fact_exposure": "year_key, pollutant_key", "fact_burden": "year_key, pollutant_key, measure_key",
            "fact_deaths_by_age": "age_group_key, pollutant_key", "fact_cause_share": "cause_key, pollutant_key",
            "fact_pm25_sources": "sector_key", "fact_pm25_country": "country_key, year_key"}
dims = ["dim_year", "dim_pollutant", "dim_measure", "dim_age_group", "dim_cause", "dim_sector", "dim_country"]
facts = ["fact_economy", "fact_exposure", "fact_burden", "fact_deaths_by_age", "fact_cause_share", "fact_pm25_sources", "fact_pm25_country"]
model_checks_sheet = model_checks.rename(columns={"check_name": "Check", "result": "Result", "expected": "Expected", "status": "Status"})

sheets = [
    ("README", readme),
    ("Master", run_sql("SELECT * FROM v_master_year")),
    ("Exposure_vs_Health", run_sql("SELECT * FROM v_exposure_vs_health")),
    ("Economic_Cost", run_sql("SELECT * FROM v_economic_cost")),
    ("Egypt_vs_World", run_sql("SELECT * FROM v_egypt_vs_world")),
    ("Model_Checks", model_checks_sheet),
    ("Relationships", relationships),
    ("Data_Dictionary", dictionary),
] + [(t, run_sql(f"SELECT * FROM {t} ORDER BY {ORDER_BY.get(t, 1)}")) for t in dims + facts] + [("assumption", run_sql("SELECT * FROM assumption"))]
DOC_SHEETS = {"README", "Model_Checks", "Relationships", "Data_Dictionary"}

with pd.ExcelWriter("EcoHealth_Master.xlsx", engine="openpyxl") as writer:
    for name, df in sheets:
        df.to_excel(writer, sheet_name=name[:31], index=False)

# Formatting only: header style, column widths, frozen header, number formats
wb = load_workbook("EcoHealth_Master.xlsx")
for ws in wb.worksheets:
    is_doc = ws.title in DOC_SHEETS
    is_model = ws.title.startswith(("dim_", "fact_")) or ws.title == "assumption"
    for row in ws.iter_rows():
        for c in row:
            c.font = Font(name="Arial", size=10)
            if is_doc:
                c.alignment = Alignment(wrap_text=True, vertical="top")
    color = "2E7D32" if is_doc else ("7F7F7F" if is_model else "1F3864")
    for c in ws[1]:
        c.font = Font(name="Arial", size=10, bold=True, color="FFFFFF")
        c.fill = PatternFill("solid", fgColor=color)
        c.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
    ws.row_dimensions[1].height = 40
    ws.freeze_panes = "A2" if is_doc else "B2"
    ws.sheet_properties.tabColor = color
    for i, col in enumerate(ws.columns, 1):
        longest = max((len(str(c.value)) for c in col[1:80] if c.value is not None), default=8)
        ws.column_dimensions[get_column_letter(i)].width = min(max(longest + 3, 12), 75 if is_doc else 30)
    for row in ws.iter_rows(min_row=2):
        for c in row:
            header = str(ws.cell(1, c.column).value)
            if header in ("year", "year_key", "first_year", "last_year") or header.endswith("_key") or header.endswith("_is_imputed") or header == "is_imputed":
                c.number_format = "0"
            elif isinstance(c.value, (int, float)) and not isinstance(c.value, bool) and abs(c.value) >= 1000:
                c.number_format = "#,##0"
for c in wb["README"]["A"][1:]:
    c.font = Font(name="Arial", size=10, bold=True)
wb.save("EcoHealth_Master.xlsx")

# CSV files for Power BI
Path("powerbi_tables").mkdir(exist_ok=True)
for t in dims + facts:
    run_sql(f"SELECT * FROM {t} ORDER BY {ORDER_BY.get(t, 1)}").to_csv(Path("powerbi_tables") / f"{t}.csv", index=False)
run_sql("SELECT * FROM v_master_year").to_csv(Path("powerbi_tables") / "master_flat.csv", index=False)
run_sql("SELECT * FROM v_exposure_vs_health").to_csv(Path("powerbi_tables") / "exposure_vs_health.csv", index=False)
run_sql("SELECT * FROM v_egypt_vs_world").to_csv(Path("powerbi_tables") / "egypt_vs_world.csv", index=False)

print("Saved EcoHealth_Master.xlsx with", len(sheets), "sheets")
print("Saved", len(list(Path("powerbi_tables").glob("*.csv"))), "CSV files in powerbi_tables/")
print("Validation checks passed:", int((model_checks["status"] == "PASS").sum()), "of", len(model_checks))
