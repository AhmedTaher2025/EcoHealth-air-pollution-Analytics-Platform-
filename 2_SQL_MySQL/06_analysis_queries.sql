-- EcoHealth Analytics Platform - star schema (MySQL 8.0)
-- FILE 6 OF 6: business questions answered with SQL on the star schema and the views.
-- Each query answers one question. The comment under it says what the result means AND what it does not prove.
-- Run one query at a time (select it, then press Ctrl+Enter).

USE ecohealth;

-- ============================================================================================
-- Q1. Which pollutant causes the most deaths in Egypt?
-- ============================================================================================
SELECT
    pollutant_name,
    deaths           AS deaths_2023,
    deaths_per_100k
FROM v_exposure_vs_health
WHERE year = 2023 AND deaths IS NOT NULL
ORDER BY deaths DESC;
-- Reading: ambient PM2.5 is by far the largest of the three, with about 80 times the deaths of ozone and more than
-- 100 times those of household air pollution. NO2 is not listed because the source holds only DALYs for it, not deaths.
-- The three numbers must not be added together, because the same death can be linked to more than one pollutant.

-- ============================================================================================
-- Q2. Did the situation improve between 1990 and 2023?
-- Exposure is compared between the FIRST and LAST years that were actually published (not between 1990 and 2023),
-- because comparing against an imputed year would compare a real value with our own estimate.
-- ============================================================================================
WITH observed AS (
    SELECT pollutant_code, MIN(year) AS first_year, MAX(year) AS last_year
    FROM v_exposure_vs_health
    WHERE exposure_raw IS NOT NULL
    GROUP BY pollutant_code
)
SELECT
    a.pollutant_name,
    a.exposure_units,
    o.first_year,
    o.last_year,
    a.exposure_raw                                                               AS exposure_first,
    b.exposure_raw                                                               AS exposure_last,
    ROUND(100.0 * (b.exposure_raw - a.exposure_raw) / a.exposure_raw, 1)         AS exposure_change_pct,
    c.dalys_per_100k                                                             AS dalys_per_100k_1990,
    d.dalys_per_100k                                                             AS dalys_per_100k_2023,
    ROUND(100.0 * (d.dalys_per_100k - c.dalys_per_100k) / c.dalys_per_100k, 1)   AS daly_rate_change_pct
FROM observed o
JOIN v_exposure_vs_health a ON a.pollutant_code = o.pollutant_code AND a.year = o.first_year
JOIN v_exposure_vs_health b ON b.pollutant_code = o.pollutant_code AND b.year = o.last_year
JOIN v_exposure_vs_health c ON c.pollutant_code = o.pollutant_code AND c.year = 1990
JOIN v_exposure_vs_health d ON d.pollutant_code = o.pollutant_code AND d.year = 2023
ORDER BY a.pollutant_code;
-- Reading:
-- - Household air pollution is a clear success: the share of people cooking with solid fuels fell by almost 99%, and the DALY rate fell by about 96% with it.
-- - PM2.5 exposure fell slightly (about 7%) and the DALY rate per 100,000 fell by about 13%. But the number of deaths per 100,000 attributable to PM2.5 rose by about 37% (71 to 97, see Q7). Both can be true only if each death now costs fewer years of healthy life: DALYs per death fell from about 46 to about 29. That fits deaths moving toward older ages, but it can also reflect fewer deaths among young children. The age table in this project is a single snapshot, so the data here cannot show which one it is.
-- - Ozone exposure fell about 6% (1990 to 2020, the last published year) and NO2 exposure about 3%, with DALY rates down about 46% and 16%. Exposure moved little in both, so most of the fall in DALYs is not explained by exposure in these data.
-- - Lower exposure with a smaller fall (or a rise) in deaths is a pattern to investigate, not a conclusion. The health numbers are model estimates that depend on population age structure and baseline disease rates, not only on exposure.

-- ============================================================================================
-- Q3. How does Egypt compare with other countries? (view built with window functions)
-- ============================================================================================
SELECT
    MIN(egypt_rank)                        AS most_polluted_rank_reached,
    MAX(egypt_rank)                        AS least_polluted_rank_reached,
    ROUND(AVG(egypt_vs_average_ratio), 2)  AS average_ratio_to_world,
    MIN(countries_compared)                AS countries_compared
FROM v_egypt_vs_world;
-- Reading: in every year since 1990 Egypt has ranked between 7th and 26th most polluted of 200 countries for PM2.5,
-- at close to twice the average country. The average is a simple average of countries, not weighted by population.

-- ============================================================================================
-- Q4. Who is most affected? (uses the age_band column of the dimension)
-- The grouping rule (22 age groups -> 4 bands) is stored once, in dim_age_group, and every report reuses it.
-- ============================================================================================
SELECT
    a.age_band,
    ROUND(SUM(f.deaths), 0)                                      AS pm25_deaths,
    ROUND(100.0 * SUM(f.deaths) / SUM(SUM(f.deaths)) OVER (), 1) AS share_pct
FROM fact_deaths_by_age f
JOIN dim_age_group a ON a.age_group_key = f.age_group_key
JOIN dim_pollutant p ON p.pollutant_key = f.pollutant_key
WHERE p.pollutant_code = 'pm25'
GROUP BY a.age_band
ORDER BY a.age_band;
-- Reading: people aged 65 and over carry about two thirds of PM2.5 deaths. This shows who is most affected, but see Q7
-- before concluding that ageing explains the rise in the death rate. The age table is a single snapshot and the source
-- file does not state its year.

-- ============================================================================================
-- Q5. Where does PM2.5 come from?
-- ============================================================================================
SELECT
    s.origin,
    ROUND(SUM(f.contribution_pct), 1) AS contribution_pct
FROM fact_pm25_sources f
JOIN dim_sector s ON s.sector_key = f.sector_key
GROUP BY s.origin
ORDER BY contribution_pct DESC;
-- Reading: about 42% of PM2.5 in Egypt is windblown desert dust, which policy cannot remove. Any recommendation should
-- target the remaining share: energy, anthropogenic dust, transport, waste and agriculture.

-- ============================================================================================
-- Q6. Economic context: health spending next to the death rate
-- Health expenditure is published only from 2000. For 1990-1999 the table shows the median-based ESTIMATE.
-- ============================================================================================
SELECT
    year,
    pm25_deaths,
    pm25_deaths_per_100k,
    health_exp_pct_gdp,
    CASE health_exp_is_imputed WHEN 1 THEN 'estimate' ELSE 'published' END AS health_exp_status,
    ROUND(health_exp_total_usd / 1e9, 2)                                   AS health_exp_billion_usd,
    ROUND(health_exp_total_usd / population, 0)                            AS health_exp_per_person_usd
FROM v_master_year
WHERE year IN (1995, 2000, 2005, 2010, 2015, 2020, 2023);
-- Reading: published health spending stays between about 4% and 5% of GDP from 2000 to 2023, and the 1995 row is our median estimate (4.76%), so it must not be read as a real figure. Spending per person rose from about 67 to 169 US dollars (current dollars, so devaluation and inflation affect the comparison), while the PM2.5 death rate is higher in 2023 (97 per 100,000) than in 2000 (80). This table shows context only: it does not show that spending was aimed at air pollution, and it does not measure the cost of air pollution.

-- ============================================================================================
-- Q7. Does the ageing of the population explain the rising death rate?
-- ============================================================================================
SELECT year, pm25_exposure_ugm3, pop_65plus_pct, pm25_deaths_per_100k
FROM v_master_year
WHERE year IN (1990, 2000, 2010, 2015, 2020, 2023);

-- Pearson correlation over the 34 yearly points (MySQL has no CORR function, so the formula is written out)
WITH m AS (
    SELECT pm25_deaths_per_100k AS y, pop_65plus_pct AS x_age, pm25_exposure_ugm3 AS x_pm25
    FROM v_master_year
)
SELECT
    ROUND((COUNT(*) * SUM(x_age * y) - SUM(x_age) * SUM(y)) /
          SQRT((COUNT(*) * SUM(x_age * x_age) - POW(SUM(x_age), 2)) * (COUNT(*) * SUM(y * y) - POW(SUM(y), 2))), 2)  AS corr_death_rate_with_65plus_share,
    ROUND((COUNT(*) * SUM(x_pm25 * y) - SUM(x_pm25) * SUM(y)) /
          SQRT((COUNT(*) * SUM(x_pm25 * x_pm25) - POW(SUM(x_pm25), 2)) * (COUNT(*) * SUM(y * y) - POW(SUM(y), 2))), 2) AS corr_death_rate_with_pm25_exposure
FROM m;
-- Reading: the 65+ share rose from 3.9% to 5.0% (+28%) while the PM2.5 death rate rose from 71 to 97 per 100,000 (+37%).
-- Most of the rise in the death rate happened between 1990 and 2010, when the 65+ share was almost flat. The correlation
-- of the death rate with the 65+ share is only about 0.35, and with PM2.5 exposure it is about -0.29. So ageing may
-- explain part of the rise, but not most of it. Both correlations are calculated over 34 yearly points that trend over
-- time, so they show that the series move together, not that one causes the other. The deaths are also model estimates
-- built from exposure and age structure, so a link with age is partly built in. The 65+ share is a national average.

-- ============================================================================================
-- Q8. What is the economic cost of the health burden?
-- Method (an ASSUMPTION, not a measurement): each DALY (one lost year of healthy life) is valued at one year of GDP per
-- capita. The multiplier is stored in the assumption table (base case 1.0). Cost is shown per pollutant and never
-- added across pollutants, because the DALYs of different pollutants overlap.
-- ============================================================================================
SELECT
    year,
    pollutant_name,
    ROUND(dalys, 0) AS dalys,
    gdp_per_capita_usd,
    cost_million_usd,
    cost_pct_of_gdp
FROM v_economic_cost
WHERE year IN (1990, 2000, 2010, 2020, 2023) AND pollutant_code IN ('pm25', 'hap')
ORDER BY pollutant_code, year;

-- Sensitivity: how much does the 2023 PM2.5 cost depend on the multiplier?
SELECT
    m.mult                                                                         AS dalys_value_multiplier,
    ROUND(h.dalys * e.gdp_per_capita_usd * m.mult / 1e6, 0)                        AS pm25_cost_million_usd_2023,
    ROUND(100.0 * h.dalys * e.gdp_per_capita_usd * m.mult / e.gdp_current_usd, 2)  AS pct_of_gdp
FROM v_exposure_vs_health h
JOIN fact_economy e ON e.year_key = h.year
CROSS JOIN (SELECT 1.0 AS mult UNION ALL SELECT 2.0 UNION ALL SELECT 3.0) m
WHERE h.year = 2023 AND h.pollutant_code = 'pm25';
-- Reading: at the base assumption (one DALY = one year of GDP per capita), the PM2.5 burden in 2023 is worth about 11.2 billion US dollars, or 2.8% of GDP. In 1990 it was 3.3% of GDP. The amount in dollars grew about eightfold, but GDP per capita grew almost fivefold and DALYs grew 71%, so as a share of GDP the burden is roughly stable. The household air pollution burden shrank from 1.8% of GDP to 0.08%. The sensitivity table shows how much the answer depends on the assumption: at 2 and 3 times GDP per capita the PM2.5 figure becomes 5.7% and 8.5% of GDP.
-- What this is not: it is not money spent and not a budget line. It is a standard way to put a value on lost healthy years, and any figure should be shown with the assumption beside it. DALYs of different pollutants overlap, so the pollutant costs must not be added together. GDP per capita is in current dollars, so the fall in 2020-2023 reflects the currency devaluation, not a smaller economy in real terms.

-- ============================================================================================
-- Q9. Does the median imputation change the story?
-- Imputed values are our estimates, not published data. How many were estimated, and does using them change the average?
-- ============================================================================================
SELECT
    pollutant_name,
    COUNT(*)                                                                    AS years,
    SUM(exposure_is_imputed)                                                    AS years_estimated,
    ROUND(AVG(exposure_raw), 2)                                                 AS average_published_only,
    ROUND(AVG(exposure), 2)                                                     AS average_with_estimates,
    ROUND(100.0 * (AVG(exposure) - AVG(exposure_raw)) / AVG(exposure_raw), 2)   AS difference_pct
FROM v_exposure_vs_health
GROUP BY pollutant_name, pollutant_code
ORDER BY pollutant_code;
-- Reading: 25 values were estimated: 12 for NO2, 3 for ozone (2021 to 2023, after the last published year) and, in the economy table, 10 for health expenditure (1990 to 1999). The averages move by less than 1%, which is expected, because a median fills gaps with a typical value and cannot move the average much. That does not mean the estimates are accurate: a separate check (described in the project documentation, Section 8) compared the median with the average of the neighbouring published years, and for NO2 the two methods differ by up to 17%, for ozone by 5% and for health expenditure by 3%. The right conclusion is that the estimated years are good enough for totals and averages, and not good enough for trends: a median is a constant, so inside the estimated years the series is flat by construction. In the dashboard, estimated years must be visibly marked.
