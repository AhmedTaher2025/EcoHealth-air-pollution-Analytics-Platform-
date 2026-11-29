-- EcoHealth Analytics Platform - star schema (MySQL 8.0)
-- FILE 1 OF 6: create the database, the staging tables and the star schema tables.
-- Run this file first. It drops and recreates the database "ecohealth", so it is safe to run again.

DROP DATABASE IF EXISTS ecohealth;
CREATE DATABASE ecohealth DEFAULT CHARACTER SET utf8mb4;
USE ecohealth;

-- ===================== STAGING TABLES =====================
-- A staging table is a plain copy of one clean CSV file produced by the Python step.
-- No keys, no rules. The star schema is filled from these tables in file 3.
CREATE TABLE stg_pollutant (
    pollutant_code  VARCHAR(10),
    pollutant_name  VARCHAR(50),
    exposure_units  VARCHAR(30)
);

CREATE TABLE stg_economy (
    year                       INT,
    population                 INT,
    gdp_current_usd            DOUBLE,
    gdp_per_capita_usd         DOUBLE,
    health_exp_pct_gdp         DOUBLE,
    health_exp_pct_gdp_filled  DOUBLE,
    health_exp_is_imputed      TINYINT,
    pop_65plus_pct             DOUBLE
);

CREATE TABLE stg_exposure (
    year             INT,
    pollutant_code   VARCHAR(10),
    exposure_mean    DOUBLE,
    exposure_filled  DOUBLE,
    is_imputed       TINYINT,
    exposure_lower   DOUBLE,
    exposure_upper   DOUBLE,
    units            VARCHAR(30)
);

CREATE TABLE stg_burden (
    year            INT,
    pollutant_code  VARCHAR(10),
    measure         VARCHAR(10),
    metric          VARCHAR(20),
    sex             VARCHAR(10),
    cause           VARCHAR(40),
    age_group       VARCHAR(20),
    burden_mean     DOUBLE,
    burden_lower    DOUBLE,
    burden_upper    DOUBLE
);

CREATE TABLE stg_deaths_by_age (
    age_group       VARCHAR(20),
    age_order       INT,
    pollutant_code  VARCHAR(10),
    deaths          DOUBLE
);

CREATE TABLE stg_cause_share (
    pollutant_code        VARCHAR(10),
    cause                 VARCHAR(40),
    attributable_pct      DOUBLE,
    not_attributable_pct  DOUBLE
);

CREATE TABLE stg_pm25_sources (
    sector            VARCHAR(60),
    contribution_pct  DOUBLE
);

CREATE TABLE stg_pm25_country (
    country_name   VARCHAR(80),
    country_code   VARCHAR(5),
    year           INT,
    pm25_exposure  DOUBLE,
    region         VARCHAR(50),
    income_group   VARCHAR(30)
);

-- ===================== DIMENSIONS =====================
-- Dimensions describe things (who / what / when). Facts hold the numbers.
CREATE TABLE dim_year (
    year_key         INT PRIMARY KEY,              -- the calendar year itself
    decade           VARCHAR(10) NOT NULL,         -- 1990s, 2000s ...
    period           VARCHAR(10) NOT NULL,         -- 4 periods for grouping
    has_health_data  TINYINT     NOT NULL,
    CHECK (has_health_data IN (0, 1))
);

CREATE TABLE dim_pollutant (
    pollutant_key      INT AUTO_INCREMENT PRIMARY KEY,
    pollutant_code     VARCHAR(10) NOT NULL UNIQUE,   -- pm25, ozone, no2, hap
    pollutant_name     VARCHAR(50) NOT NULL,
    pollutant_type     VARCHAR(10) NOT NULL,          -- Ambient (outdoor) or Household (indoor cooking fuel)
    exposure_units     VARCHAR(30) NOT NULL,
    has_death_measure  TINYINT     NOT NULL,
    CHECK (has_death_measure IN (0, 1))
);

CREATE TABLE dim_measure (
    measure_key   INT AUTO_INCREMENT PRIMARY KEY,
    measure_code  VARCHAR(10) NOT NULL UNIQUE,        -- death, daly
    measure_name  VARCHAR(20) NOT NULL,
    measure_unit  VARCHAR(60) NOT NULL
);

CREATE TABLE dim_age_group (
    age_group_key  INT AUTO_INCREMENT PRIMARY KEY,
    age_group      VARCHAR(20) NOT NULL UNIQUE,
    age_order      INT         NOT NULL,              -- keeps age groups in order in charts
    age_band       VARCHAR(30) NOT NULL               -- 4 broad bands for readable charts
);

CREATE TABLE dim_cause (
    cause_key  INT AUTO_INCREMENT PRIMARY KEY,
    cause      VARCHAR(40) NOT NULL UNIQUE
);

CREATE TABLE dim_sector (
    sector_key  INT AUTO_INCREMENT PRIMARY KEY,
    sector      VARCHAR(60) NOT NULL UNIQUE,
    origin      VARCHAR(30) NOT NULL                  -- Natural or Human activity and other
);

CREATE TABLE dim_country (
    country_key   INT AUTO_INCREMENT PRIMARY KEY,
    country_code  VARCHAR(5)  NOT NULL UNIQUE,
    country_name  VARCHAR(80) NOT NULL,
    region        VARCHAR(50),
    income_group  VARCHAR(30)
);

-- ===================== FACTS =====================
-- Egypt per year (grain: one row per year)
CREATE TABLE fact_economy (
    year_key                   INT PRIMARY KEY,
    population                 INT    NOT NULL,
    gdp_current_usd            DOUBLE,
    gdp_per_capita_usd         DOUBLE,
    health_exp_pct_gdp         DOUBLE,                -- as published (empty before 2000)
    health_exp_pct_gdp_filled  DOUBLE,                -- published value, or the median where it was empty
    health_exp_is_imputed      TINYINT NOT NULL,
    pop_65plus_pct             DOUBLE,
    FOREIGN KEY (year_key) REFERENCES dim_year (year_key),
    CHECK (health_exp_is_imputed IN (0, 1))
);

-- Exposure (grain: one row per year per pollutant)
CREATE TABLE fact_exposure (
    year_key         INT NOT NULL,
    pollutant_key    INT NOT NULL,
    exposure_mean    DOUBLE,                          -- as published. Empty where the source has no value
    exposure_filled  DOUBLE NOT NULL,                 -- published value, or the median where it was empty
    is_imputed       TINYINT NOT NULL,
    exposure_lower   DOUBLE,
    exposure_upper   DOUBLE,
    PRIMARY KEY (year_key, pollutant_key),
    FOREIGN KEY (year_key)      REFERENCES dim_year (year_key),
    FOREIGN KEY (pollutant_key) REFERENCES dim_pollutant (pollutant_key),
    -- an imputed row must have no published value, a published row must have one
    CHECK ((is_imputed = 1 AND exposure_mean IS NULL) OR (is_imputed = 0 AND exposure_mean IS NOT NULL))
);

-- Health burden (grain: one row per year per pollutant per measure)
CREATE TABLE fact_burden (
    year_key       INT    NOT NULL,
    pollutant_key  INT    NOT NULL,
    measure_key    INT    NOT NULL,
    burden_mean    DOUBLE NOT NULL,
    burden_lower   DOUBLE,
    burden_upper   DOUBLE,
    PRIMARY KEY (year_key, pollutant_key, measure_key),
    FOREIGN KEY (year_key)      REFERENCES dim_year (year_key),
    FOREIGN KEY (pollutant_key) REFERENCES dim_pollutant (pollutant_key),
    FOREIGN KEY (measure_key)   REFERENCES dim_measure (measure_key)
);

-- Snapshots (no year in the source files)
CREATE TABLE fact_deaths_by_age (
    age_group_key  INT    NOT NULL,
    pollutant_key  INT    NOT NULL,
    deaths         DOUBLE NOT NULL,
    PRIMARY KEY (age_group_key, pollutant_key),
    FOREIGN KEY (age_group_key) REFERENCES dim_age_group (age_group_key),
    FOREIGN KEY (pollutant_key) REFERENCES dim_pollutant (pollutant_key)
);

CREATE TABLE fact_cause_share (
    cause_key             INT    NOT NULL,
    pollutant_key         INT    NOT NULL,
    attributable_pct      DOUBLE NOT NULL,
    not_attributable_pct  DOUBLE NOT NULL,
    PRIMARY KEY (cause_key, pollutant_key),
    FOREIGN KEY (cause_key)     REFERENCES dim_cause (cause_key),
    FOREIGN KEY (pollutant_key) REFERENCES dim_pollutant (pollutant_key)
);

CREATE TABLE fact_pm25_sources (
    sector_key        INT PRIMARY KEY,
    contribution_pct  DOUBLE NOT NULL,
    FOREIGN KEY (sector_key) REFERENCES dim_sector (sector_key)
);

-- PM2.5 for every country (grain: one row per country per year)
CREATE TABLE fact_pm25_country (
    country_key    INT    NOT NULL,
    year_key       INT    NOT NULL,
    pm25_exposure  DOUBLE NOT NULL,
    PRIMARY KEY (country_key, year_key),
    FOREIGN KEY (country_key) REFERENCES dim_country (country_key),
    FOREIGN KEY (year_key)    REFERENCES dim_year (year_key)
);

-- Assumptions that are not data. Stored in the database so that they are visible and can be changed in one place
CREATE TABLE assumption (
    assumption_name  VARCHAR(50) PRIMARY KEY,
    value            DOUBLE       NOT NULL,
    description      VARCHAR(300) NOT NULL
);
