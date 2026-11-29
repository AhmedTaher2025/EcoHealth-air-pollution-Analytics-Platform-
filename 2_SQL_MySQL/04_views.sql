-- EcoHealth Analytics Platform - star schema (MySQL 8.0)
-- FILE 4 OF 6: views over the star schema. A view is a saved query: it stores no data, so it can never
-- disagree with the tables underneath.
-- v_master_year is the FLAT TABLE (one row per year, every measure in its own column).

USE ecohealth;

DROP VIEW IF EXISTS v_master_year;
DROP VIEW IF EXISTS v_exposure_vs_health;
DROP VIEW IF EXISTS v_economic_cost;
DROP VIEW IF EXISTS v_egypt_vs_world;

-- ===== View 1: long format. One row per year per pollutant =====
CREATE VIEW v_exposure_vs_health AS
WITH burden_wide AS (               -- put deaths and DALYs side by side for each year and pollutant
    SELECT
        f.year_key,
        f.pollutant_key,
        MAX(CASE WHEN m.measure_code = 'death' THEN f.burden_mean END)  AS deaths,
        MAX(CASE WHEN m.measure_code = 'daly'  THEN f.burden_mean END)  AS dalys
    FROM fact_burden f
    JOIN dim_measure m ON m.measure_key = f.measure_key
    GROUP BY f.year_key, f.pollutant_key
)
SELECT
    x.year_key                                            AS year,
    y.period,
    p.pollutant_name,
    p.pollutant_code,
    p.pollutant_type,
    p.exposure_units,
    x.exposure_mean                                       AS exposure_raw,
    x.exposure_filled                                     AS exposure,
    x.is_imputed                                          AS exposure_is_imputed,
    b.deaths,
    ROUND(b.deaths * 100000.0 / e.population, 1)          AS deaths_per_100k,
    b.dalys,
    ROUND(b.dalys  * 100000.0 / e.population, 1)          AS dalys_per_100k,
    e.population
FROM fact_exposure x
JOIN dim_year y       ON y.year_key      = x.year_key
JOIN dim_pollutant p  ON p.pollutant_key = x.pollutant_key
JOIN fact_economy e   ON e.year_key      = x.year_key
LEFT JOIN burden_wide b ON b.year_key = x.year_key AND b.pollutant_key = x.pollutant_key
ORDER BY p.pollutant_code, x.year_key;

-- ===== View 2: the flat Master table. One row per year =====
CREATE VIEW v_master_year AS
WITH exposure_wide AS (
    SELECT
        f.year_key,
        MAX(CASE WHEN p.pollutant_code = 'pm25' THEN f.exposure_mean   END)  AS pm25_exposure_ugm3_raw,
        MAX(CASE WHEN p.pollutant_code = 'pm25' THEN f.exposure_filled END)  AS pm25_exposure_ugm3,
        MAX(CASE WHEN p.pollutant_code = 'pm25' THEN f.is_imputed      END)  AS pm25_exposure_ugm3_is_imputed,
        MAX(CASE WHEN p.pollutant_code = 'ozone' THEN f.exposure_mean   END)  AS ozone_exposure_ppb_raw,
        MAX(CASE WHEN p.pollutant_code = 'ozone' THEN f.exposure_filled END)  AS ozone_exposure_ppb,
        MAX(CASE WHEN p.pollutant_code = 'ozone' THEN f.is_imputed      END)  AS ozone_exposure_ppb_is_imputed,
        MAX(CASE WHEN p.pollutant_code = 'no2' THEN f.exposure_mean   END)  AS no2_exposure_ugm3_raw,
        MAX(CASE WHEN p.pollutant_code = 'no2' THEN f.exposure_filled END)  AS no2_exposure_ugm3,
        MAX(CASE WHEN p.pollutant_code = 'no2' THEN f.is_imputed      END)  AS no2_exposure_ugm3_is_imputed,
        MAX(CASE WHEN p.pollutant_code = 'hap' THEN f.exposure_mean   END)  AS household_solid_fuel_pct_raw,
        MAX(CASE WHEN p.pollutant_code = 'hap' THEN f.exposure_filled END)  AS household_solid_fuel_pct,
        MAX(CASE WHEN p.pollutant_code = 'hap' THEN f.is_imputed      END)  AS household_solid_fuel_pct_is_imputed
    FROM fact_exposure f
    JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key
    GROUP BY f.year_key
),
burden_wide AS (
    SELECT
        f.year_key,
        MAX(CASE WHEN p.pollutant_code = 'pm25' AND m.measure_code = 'death' THEN f.burden_mean END)  AS pm25_deaths,
        MAX(CASE WHEN p.pollutant_code = 'ozone' AND m.measure_code = 'death' THEN f.burden_mean END)  AS ozone_deaths,
        MAX(CASE WHEN p.pollutant_code = 'hap' AND m.measure_code = 'death' THEN f.burden_mean END)  AS household_deaths,
        MAX(CASE WHEN p.pollutant_code = 'pm25' AND m.measure_code = 'daly' THEN f.burden_mean END)  AS pm25_dalys,
        MAX(CASE WHEN p.pollutant_code = 'ozone' AND m.measure_code = 'daly' THEN f.burden_mean END)  AS ozone_dalys,
        MAX(CASE WHEN p.pollutant_code = 'no2' AND m.measure_code = 'daly' THEN f.burden_mean END)  AS no2_dalys,
        MAX(CASE WHEN p.pollutant_code = 'hap' AND m.measure_code = 'daly' THEN f.burden_mean END)  AS household_dalys
    FROM fact_burden f
    JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key
    JOIN dim_measure   m ON m.measure_key   = f.measure_key
    GROUP BY f.year_key
)
SELECT
    y.year_key                                   AS year,
    y.decade,
    y.period,
    e.population,
    e.gdp_current_usd,
    e.gdp_per_capita_usd,
    e.pop_65plus_pct,
    e.health_exp_pct_gdp                         AS health_exp_pct_gdp_raw,
    e.health_exp_pct_gdp_filled                  AS health_exp_pct_gdp,
    e.health_exp_is_imputed,
    ROUND(e.gdp_current_usd * e.health_exp_pct_gdp_filled / 100.0, 0)  AS health_exp_total_usd,
    x.pm25_exposure_ugm3_raw,
    x.pm25_exposure_ugm3,
    x.pm25_exposure_ugm3_is_imputed,
    x.ozone_exposure_ppb_raw,
    x.ozone_exposure_ppb,
    x.ozone_exposure_ppb_is_imputed,
    x.no2_exposure_ugm3_raw,
    x.no2_exposure_ugm3,
    x.no2_exposure_ugm3_is_imputed,
    x.household_solid_fuel_pct_raw,
    x.household_solid_fuel_pct,
    x.household_solid_fuel_pct_is_imputed,
    b.pm25_deaths,
    b.ozone_deaths,
    b.household_deaths,
    b.pm25_dalys,
    b.ozone_dalys,
    b.no2_dalys,
    b.household_dalys,
    ROUND(b.pm25_deaths * 100000.0 / e.population, 1)  AS pm25_deaths_per_100k,
    ROUND(b.ozone_deaths * 100000.0 / e.population, 1)  AS ozone_deaths_per_100k,
    ROUND(b.household_deaths * 100000.0 / e.population, 1)  AS household_deaths_per_100k,
    ROUND(b.pm25_dalys * 100000.0 / e.population, 1)  AS pm25_dalys_per_100k,
    ROUND(b.ozone_dalys * 100000.0 / e.population, 1)  AS ozone_dalys_per_100k,
    ROUND(b.no2_dalys * 100000.0 / e.population, 1)  AS no2_dalys_per_100k,
    ROUND(b.household_dalys * 100000.0 / e.population, 1)  AS household_dalys_per_100k
FROM dim_year y
JOIN fact_economy   e ON e.year_key = y.year_key
JOIN exposure_wide  x ON x.year_key = y.year_key
JOIN burden_wide    b ON b.year_key = y.year_key
WHERE y.has_health_data = 1
ORDER BY y.year_key;

-- ===== View 3: economic cost of the health burden (an estimate, see assumption table) =====
CREATE VIEW v_economic_cost AS
SELECT
    h.year,
    h.pollutant_name,
    h.pollutant_code,
    h.dalys,
    ROUND(e.gdp_per_capita_usd, 0)                                         AS gdp_per_capita_usd,
    a.value                                                                AS dalys_value_multiplier,
    ROUND(h.dalys * e.gdp_per_capita_usd * a.value / 1e6, 1)               AS cost_million_usd,
    ROUND(100.0 * h.dalys * e.gdp_per_capita_usd * a.value / e.gdp_current_usd, 2)  AS cost_pct_of_gdp
FROM v_exposure_vs_health h
JOIN fact_economy e ON e.year_key = h.year
CROSS JOIN (SELECT value FROM assumption WHERE assumption_name = 'dalys_value_multiplier') a
WHERE h.dalys IS NOT NULL
ORDER BY h.pollutant_code, h.year;

-- ===== View 4: Egypt against all other countries (window functions) =====
CREATE VIEW v_egypt_vs_world AS
WITH ranked AS (
    SELECT
        f.year_key,
        c.country_code,
        f.pm25_exposure,
        RANK()   OVER (PARTITION BY f.year_key ORDER BY f.pm25_exposure DESC)  AS pollution_rank,
        COUNT(*) OVER (PARTITION BY f.year_key)                                AS countries_compared,
        ROUND(AVG(f.pm25_exposure) OVER (PARTITION BY f.year_key), 1)          AS average_of_countries
    FROM fact_pm25_country f
    JOIN dim_country c ON c.country_key = f.country_key
)
SELECT
    year_key                                          AS year,
    ROUND(pm25_exposure, 1)                           AS egypt_pm25,
    average_of_countries,
    ROUND(pm25_exposure / average_of_countries, 2)    AS egypt_vs_average_ratio,
    pollution_rank                                    AS egypt_rank,
    countries_compared
FROM ranked
WHERE country_code = 'EGY'
ORDER BY year_key;
