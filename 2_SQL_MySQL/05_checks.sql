-- EcoHealth Analytics Platform - star schema (MySQL 8.0)
-- FILE 5 OF 6: validation. One result table: every row is one check, and status must be PASS everywhere.
-- Run it after files 1 to 4.

USE ecohealth;

SELECT check_name,
       result,
       expected,
       IF(result = expected, 'PASS', 'FAIL') AS status
FROM (
SELECT 'Row count: fact_economy = stg_economy' AS check_name,
       (SELECT COUNT(*) FROM fact_economy) AS result, (SELECT COUNT(*) FROM stg_economy) AS expected
UNION ALL
SELECT 'Row count: fact_exposure = stg_exposure' AS check_name,
       (SELECT COUNT(*) FROM fact_exposure) AS result, (SELECT COUNT(*) FROM stg_exposure) AS expected
UNION ALL
SELECT 'Row count: fact_burden = stg_burden' AS check_name,
       (SELECT COUNT(*) FROM fact_burden) AS result, (SELECT COUNT(*) FROM stg_burden) AS expected
UNION ALL
SELECT 'Row count: fact_deaths_by_age = stg_deaths_by_age' AS check_name,
       (SELECT COUNT(*) FROM fact_deaths_by_age) AS result, (SELECT COUNT(*) FROM stg_deaths_by_age) AS expected
UNION ALL
SELECT 'Row count: fact_cause_share = stg_cause_share' AS check_name,
       (SELECT COUNT(*) FROM fact_cause_share) AS result, (SELECT COUNT(*) FROM stg_cause_share) AS expected
UNION ALL
SELECT 'Row count: fact_pm25_sources = stg_pm25_sources' AS check_name,
       (SELECT COUNT(*) FROM fact_pm25_sources) AS result, (SELECT COUNT(*) FROM stg_pm25_sources) AS expected
UNION ALL
SELECT 'Row count: fact_pm25_country = stg_pm25_country' AS check_name,
       (SELECT COUNT(*) FROM fact_pm25_country) AS result, (SELECT COUNT(*) FROM stg_pm25_country) AS expected
UNION ALL
SELECT 'Sum of burden_mean: staging = fact',
       (SELECT ROUND(SUM(burden_mean), 2) FROM fact_burden), (SELECT ROUND(SUM(burden_mean), 2) FROM stg_burden)
UNION ALL
SELECT 'Sum of exposure_filled: staging = fact',
       (SELECT ROUND(SUM(exposure_filled), 4) FROM fact_exposure), (SELECT ROUND(SUM(exposure_filled), 4) FROM stg_exposure)
UNION ALL
SELECT 'Sum of population: staging = fact',
       (SELECT SUM(population) FROM fact_economy), (SELECT SUM(population) FROM stg_economy)
UNION ALL
SELECT 'Sum of pm25_exposure: staging = fact',
       (SELECT ROUND(SUM(pm25_exposure), 3) FROM fact_pm25_country), (SELECT ROUND(SUM(pm25_exposure), 3) FROM stg_pm25_country)
UNION ALL
SELECT 'Orphan fact rows (fact without a dimension row), all 13 relationships',
       (SELECT COUNT(*) FROM (
      SELECT f.year_key FROM fact_economy f LEFT JOIN dim_year d ON d.year_key = f.year_key WHERE d.year_key IS NULL
UNION ALL
      SELECT f.year_key FROM fact_exposure f LEFT JOIN dim_year d ON d.year_key = f.year_key WHERE d.year_key IS NULL
UNION ALL
      SELECT f.pollutant_key FROM fact_exposure f LEFT JOIN dim_pollutant d ON d.pollutant_key = f.pollutant_key WHERE d.pollutant_key IS NULL
UNION ALL
      SELECT f.year_key FROM fact_burden f LEFT JOIN dim_year d ON d.year_key = f.year_key WHERE d.year_key IS NULL
UNION ALL
      SELECT f.pollutant_key FROM fact_burden f LEFT JOIN dim_pollutant d ON d.pollutant_key = f.pollutant_key WHERE d.pollutant_key IS NULL
UNION ALL
      SELECT f.measure_key FROM fact_burden f LEFT JOIN dim_measure d ON d.measure_key = f.measure_key WHERE d.measure_key IS NULL
UNION ALL
      SELECT f.age_group_key FROM fact_deaths_by_age f LEFT JOIN dim_age_group d ON d.age_group_key = f.age_group_key WHERE d.age_group_key IS NULL
UNION ALL
      SELECT f.pollutant_key FROM fact_deaths_by_age f LEFT JOIN dim_pollutant d ON d.pollutant_key = f.pollutant_key WHERE d.pollutant_key IS NULL
UNION ALL
      SELECT f.cause_key FROM fact_cause_share f LEFT JOIN dim_cause d ON d.cause_key = f.cause_key WHERE d.cause_key IS NULL
UNION ALL
      SELECT f.pollutant_key FROM fact_cause_share f LEFT JOIN dim_pollutant d ON d.pollutant_key = f.pollutant_key WHERE d.pollutant_key IS NULL
UNION ALL
      SELECT f.sector_key FROM fact_pm25_sources f LEFT JOIN dim_sector d ON d.sector_key = f.sector_key WHERE d.sector_key IS NULL
UNION ALL
      SELECT f.country_key FROM fact_pm25_country f LEFT JOIN dim_country d ON d.country_key = f.country_key WHERE d.country_key IS NULL
UNION ALL
      SELECT f.year_key FROM fact_pm25_country f LEFT JOIN dim_year d ON d.year_key = f.year_key WHERE d.year_key IS NULL
      ) o), 0
UNION ALL
SELECT 'Imputed years: pm25 = 0',
       (SELECT SUM(f.is_imputed) FROM fact_exposure f JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key WHERE p.pollutant_code = 'pm25'), 0
UNION ALL
SELECT 'Imputed years: ozone = 3',
       (SELECT SUM(f.is_imputed) FROM fact_exposure f JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key WHERE p.pollutant_code = 'ozone'), 3
UNION ALL
SELECT 'Imputed years: no2 = 12',
       (SELECT SUM(f.is_imputed) FROM fact_exposure f JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key WHERE p.pollutant_code = 'no2'), 12
UNION ALL
SELECT 'Imputed years: hap = 0',
       (SELECT SUM(f.is_imputed) FROM fact_exposure f JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key WHERE p.pollutant_code = 'hap'), 0
UNION ALL
SELECT 'Imputed years: health expenditure (1990-2023) = 10',
       (SELECT SUM(health_exp_is_imputed) FROM fact_economy WHERE year_key <= 2023), 10
UNION ALL
SELECT 'Not imputed: filled value = published value (rows that differ)',
       (SELECT COUNT(*) FROM fact_exposure WHERE is_imputed = 0 AND exposure_filled <> exposure_mean), 0
UNION ALL
SELECT 'Empty exposure_filled values',
       (SELECT COUNT(*) FROM fact_exposure WHERE exposure_filled IS NULL), 0
UNION ALL
SELECT 'v_master_year: rows (one per year 1990-2023)',
       (SELECT COUNT(*) FROM v_master_year), 34
UNION ALL
SELECT 'v_master_year: distinct years',
       (SELECT COUNT(DISTINCT year) FROM v_master_year), 34
UNION ALL
SELECT 'v_exposure_vs_health: rows (one per year per pollutant)',
       (SELECT COUNT(*) FROM v_exposure_vs_health), 136
UNION ALL
SELECT 'Flat table and long view disagree on PM2.5 deaths (years)',
       (SELECT COUNT(*) FROM v_master_year m JOIN v_exposure_vs_health l ON l.year = m.year AND l.pollutant_code = 'pm25'
        WHERE m.pm25_deaths <> l.deaths), 0
) checks;

-- Does the database refuse wrong values?
-- Run each statement ONE BY ONE (select it, then press Ctrl+Enter). Each one must fail with the error shown.
-- If one succeeds, the rule is not working. (They are commented out so that running the whole file does not stop here.)

-- 1) a fact that points to a pollutant that does not exist             -> Error 1452 (foreign key)
-- INSERT INTO fact_exposure (year_key, pollutant_key, exposure_mean, exposure_filled, is_imputed) VALUES (2023, 99, 1.0, 1.0, 0);

-- 2) the same year and pollutant twice                                 -> Error 1062 (duplicate primary key)
-- INSERT INTO fact_exposure (year_key, pollutant_key, exposure_mean, exposure_filled, is_imputed) VALUES (2023, 1, 1.0, 1.0, 0);

-- 3) an imputed row that also has a published value                    -> Error 3819 (check constraint)
-- INSERT INTO fact_exposure (year_key, pollutant_key, exposure_mean, exposure_filled, is_imputed) VALUES (2024, 1, 5.0, 5.0, 1);
