-- EcoHealth Analytics Platform - star schema (MySQL 8.0)
-- FILE 3 OF 6: fill the dimensions and the facts from the staging tables (INSERT ... SELECT).
-- Order matters: dimensions first, then facts, because a fact row needs the key of its dimension rows.

USE ecohealth;

-- ---------- dimensions ----------
-- A recursive CTE generates the list of years 1990-2025, so no CSV file is needed for dim_year
INSERT INTO dim_year (year_key, decade, period, has_health_data)
WITH RECURSIVE y(yr) AS (
    SELECT 1990 UNION ALL SELECT yr + 1 FROM y WHERE yr < 2025
)
SELECT
    yr,
    CONCAT(FLOOR(yr / 10) * 10, 's'),
    CASE WHEN yr < 2000 THEN '1990-1999'
         WHEN yr < 2010 THEN '2000-2009'
         WHEN yr < 2020 THEN '2010-2019'
         ELSE                '2020-2025' END,
    CASE WHEN yr <= 2023 THEN 1 ELSE 0 END
FROM y;

-- ORDER BY fixes the order of the generated keys (PM2.5 = 1, ozone = 2, NO2 = 3, household = 4)
INSERT INTO dim_pollutant (pollutant_code, pollutant_name, pollutant_type, exposure_units, has_death_measure)
SELECT
    p.pollutant_code,
    p.pollutant_name,
    CASE WHEN p.pollutant_code = 'hap' THEN 'Household' ELSE 'Ambient' END,
    p.exposure_units,
    CASE WHEN EXISTS (SELECT 1 FROM stg_burden b
                      WHERE b.pollutant_code = p.pollutant_code AND b.measure = 'death') THEN 1 ELSE 0 END
FROM stg_pollutant p
ORDER BY CASE p.pollutant_code WHEN 'pm25' THEN 1 WHEN 'ozone' THEN 2 WHEN 'no2' THEN 3 ELSE 4 END;

INSERT INTO dim_measure (measure_code, measure_name, measure_unit)
SELECT DISTINCT
    measure,
    CASE measure WHEN 'death' THEN 'Deaths' ELSE 'DALYs' END,
    CASE measure WHEN 'death' THEN 'deaths per year'
                 ELSE 'disability-adjusted life years per year' END
FROM stg_burden
ORDER BY measure;

INSERT INTO dim_age_group (age_group, age_order, age_band)
SELECT DISTINCT
    age_group,
    age_order,
    CASE WHEN age_order <= 4  THEN '1. Children under 10'
         WHEN age_order <= 12 THEN '2. Ages 10 to 49'
         WHEN age_order <= 15 THEN '3. Ages 50 to 64'
         ELSE                      '4. Ages 65 and over' END
FROM stg_deaths_by_age
ORDER BY age_order;

INSERT INTO dim_cause (cause)
SELECT DISTINCT cause FROM stg_cause_share ORDER BY cause;

INSERT INTO dim_sector (sector, origin)
SELECT sector,
       CASE WHEN sector = 'Windblown Dust' THEN 'Natural' ELSE 'Human activity and other' END
FROM stg_pm25_sources
ORDER BY contribution_pct DESC;

INSERT INTO dim_country (country_code, country_name, region, income_group)
SELECT DISTINCT country_code, country_name, region, income_group
FROM stg_pm25_country
ORDER BY country_name;

-- ---------- facts ----------
-- Each fact load joins the staging table to the dimension on the readable value and keeps only the key.
INSERT INTO fact_economy
    (year_key, population, gdp_current_usd, gdp_per_capita_usd, health_exp_pct_gdp,
     health_exp_pct_gdp_filled, health_exp_is_imputed, pop_65plus_pct)
SELECT year, population, gdp_current_usd, gdp_per_capita_usd,
       health_exp_pct_gdp, health_exp_pct_gdp_filled, health_exp_is_imputed, pop_65plus_pct
FROM stg_economy;

INSERT INTO fact_exposure
    (year_key, pollutant_key, exposure_mean, exposure_filled, is_imputed, exposure_lower, exposure_upper)
SELECT s.year, p.pollutant_key, s.exposure_mean, s.exposure_filled, s.is_imputed,
       s.exposure_lower, s.exposure_upper
FROM stg_exposure s
JOIN dim_pollutant p ON p.pollutant_code = s.pollutant_code;

INSERT INTO fact_burden
    (year_key, pollutant_key, measure_key, burden_mean, burden_lower, burden_upper)
SELECT s.year, p.pollutant_key, m.measure_key, s.burden_mean, s.burden_lower, s.burden_upper
FROM stg_burden s
JOIN dim_pollutant p ON p.pollutant_code = s.pollutant_code
JOIN dim_measure   m ON m.measure_code   = s.measure;

INSERT INTO fact_deaths_by_age (age_group_key, pollutant_key, deaths)
SELECT a.age_group_key, p.pollutant_key, s.deaths
FROM stg_deaths_by_age s
JOIN dim_age_group a ON a.age_group      = s.age_group
JOIN dim_pollutant p ON p.pollutant_code = s.pollutant_code;

INSERT INTO fact_cause_share (cause_key, pollutant_key, attributable_pct, not_attributable_pct)
SELECT c.cause_key, p.pollutant_key, s.attributable_pct, s.not_attributable_pct
FROM stg_cause_share s
JOIN dim_cause     c ON c.cause          = s.cause
JOIN dim_pollutant p ON p.pollutant_code = s.pollutant_code;

INSERT INTO fact_pm25_sources (sector_key, contribution_pct)
SELECT d.sector_key, s.contribution_pct
FROM stg_pm25_sources s
JOIN dim_sector d ON d.sector = s.sector;

INSERT INTO fact_pm25_country (country_key, year_key, pm25_exposure)
SELECT c.country_key, s.year, s.pm25_exposure
FROM stg_pm25_country s
JOIN dim_country c ON c.country_code = s.country_code;

INSERT INTO assumption (assumption_name, value, description) VALUES
  ('dalys_value_multiplier', 1.0,
   'Each DALY is valued at (multiplier x GDP per capita). 1.0 is the base case. Common sensitivity range: 1 to 3.');

-- Quick look: rows in every table
SELECT 'dim_year' AS table_name, COUNT(*) AS row_count FROM dim_year
UNION ALL SELECT 'dim_pollutant',      COUNT(*) FROM dim_pollutant
UNION ALL SELECT 'dim_measure',        COUNT(*) FROM dim_measure
UNION ALL SELECT 'dim_age_group',      COUNT(*) FROM dim_age_group
UNION ALL SELECT 'dim_cause',          COUNT(*) FROM dim_cause
UNION ALL SELECT 'dim_sector',         COUNT(*) FROM dim_sector
UNION ALL SELECT 'dim_country',        COUNT(*) FROM dim_country
UNION ALL SELECT 'fact_economy',       COUNT(*) FROM fact_economy
UNION ALL SELECT 'fact_exposure',      COUNT(*) FROM fact_exposure
UNION ALL SELECT 'fact_burden',        COUNT(*) FROM fact_burden
UNION ALL SELECT 'fact_deaths_by_age', COUNT(*) FROM fact_deaths_by_age
UNION ALL SELECT 'fact_cause_share',   COUNT(*) FROM fact_cause_share
UNION ALL SELECT 'fact_pm25_sources',  COUNT(*) FROM fact_pm25_sources
UNION ALL SELECT 'fact_pm25_country',  COUNT(*) FROM fact_pm25_country;
