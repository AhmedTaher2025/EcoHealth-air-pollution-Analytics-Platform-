"""Backtest and forecast to 2026. Methods are deliberately simple so they can be explained and defended."""
# Inputs: the Power BI tables exported from MySQL (4_PowerBI_Tables). Outputs: 4 CSV files next to this script.
from pathlib import Path
import numpy as np, pandas as pd
HERE = Path(__file__).resolve().parent
TABLES = HERE.parent / "4_PowerBI_Tables"
m = pd.read_csv(TABLES / "master_flat.csv").set_index("year")           # flat table (view v_master_year)
eco = pd.read_csv(TABLES / "fact_economy.csv").set_index("year_key")    # economy fact table (runs to 2025)

def naive(y, h):            return np.repeat(y[-1], h)
def mean3(y, h):            return np.repeat(y[-3:].mean(), h)
def trend10(y, h):
    t = np.arange(10); b, a = np.polyfit(t, y[-10:], 1); return a + b * (10 - 1 + np.arange(1, h + 1))
def growth_trend(y, h):     # log-linear trend, for series that grow (population)
    t = np.arange(10); b, a = np.polyfit(t, np.log(y[-10:]), 1); return np.exp(a + b * (9 + np.arange(1, h + 1)))
def avg_growth(y, h):       # mean growth rate of the last 5 years, compounded (GDP per capita)
    g = np.mean(y[-5:] / y[-6:-1]) - 1; return y[-1] * (1 + g) ** np.arange(1, h + 1)

def backtest(series, methods, first_origin, last_origin, H=3):
    rows = []
    for o in range(first_origin, last_origin + 1):
        hist = series.loc[:o].dropna().values
        for h in range(1, H + 1):
            if o + h > series.dropna().index.max(): continue
            actual = series.loc[o + h]
            for name, f in methods.items():
                rows.append({"origin": o, "horizon": h, "method": name, "actual": actual,
                             "forecast": f(hist, h)[-1], "error": f(hist, h)[-1] - actual})
    return pd.DataFrame(rows)

targets = {
    "pm25_exposure_ugm3": (m["pm25_exposure_ugm3"], {"naive": naive, "mean_last3": mean3, "linear_trend_10y": trend10}, 2012, 2022),
    "population": (eco["population"].astype(float), {"naive": naive, "log_trend_10y": growth_trend}, 2012, 2024),
    "gdp_per_capita_usd": (eco["gdp_per_capita_usd"], {"naive": naive, "avg_growth_5y": avg_growth, "linear_trend_10y": trend10}, 2012, 2024),
}
bt_all, summ, fc_rows = [], [], []
for name, (s, methods, a, b) in targets.items():
    bt = backtest(s, methods, a, b); bt["series"] = name; bt_all.append(bt)
    sm = bt.assign(abs_pct=lambda d: (d["error"].abs() / d["actual"].abs() * 100)).groupby("method")["abs_pct"].agg(["mean", "count"]).round(2)
    sm["series"] = name; summ.append(sm.reset_index())
backtest_detail = pd.concat(bt_all); summary = pd.concat(summ).rename(columns={"mean": "mean_abs_pct_error", "count": "n_forecasts"})
backtest_detail.to_csv(HERE / "forecast_backtest_detail.csv", index=False)
summary.to_csv(HERE / "forecast_backtest_summary.csv", index=False)
print(summary.to_string(index=False))

# choose the method with the lowest backtest error for each series, forecast, add an empirical 80% interval
choice = summary.sort_values("mean_abs_pct_error").groupby("series").first()["method"].to_dict()
print("\nChosen:", choice)
for name, (s, methods, a, b) in targets.items():
    meth = choice[name]; last = int(s.dropna().index.max()); hist = s.dropna().values
    H = 2026 - last
    f = methods[meth](hist, H)
    errs = backtest_detail[(backtest_detail.series == name) & (backtest_detail.method == meth)]
    for h in range(1, H + 1):
        e_h = errs[errs.horizon == min(h, 3)]["error"]
        lo, hi = np.percentile(-e_h, [10, 90])     # forecast - actual = error, so actual = forecast - error
        fc_rows.append({"series": name, "year": last + h, "forecast": f[h - 1], "lower_80": f[h - 1] + lo, "upper_80": f[h - 1] + hi,
                        "method": meth, "last_actual_year": last, "type": "FORECAST"})
fc = pd.DataFrame(fc_rows); fc.to_csv(HERE / "forecast_2024_2026.csv", index=False)
print(fc.round(2).to_string(index=False))

# ------------------------------------------------------------------------------------------
# Scenarios for 2026 (PM2.5 cost). These are "what if" cases, not forecasts.
# Assumption (a strong simplification): DALYs change in proportion to PM2.5 exposure and to population.
#   DALYs_2026 = DALYs_2023 x (exposure_2026 / exposure_2023) x (population_2026 / population_2023)
# Cost = DALYs x GDP per capita (2025 actual, because GDP per capita in US$ cannot be forecast) x multiplier
exp23, daly23, pop23 = m.loc[2023, "pm25_exposure_ugm3"], m.loc[2023, "pm25_dalys"], eco.loc[2023, "population"]
pop26 = fc[(fc.series == "population") & (fc.year == 2026)]["forecast"].iloc[0]
gdp_pc = eco.loc[2025, "gdp_per_capita_usd"]
exp_forecast = fc[(fc.series == "pm25_exposure_ugm3") & (fc.year == 2026)]["forecast"].iloc[0]
cases = {"Exposure -10% vs 2023": exp23 * 0.9, "Forecast (about flat)": exp_forecast, "Exposure +10% vs 2023": exp23 * 1.1}
rows = []
for name, e26 in cases.items():
    dalys26 = daly23 * (e26 / exp23) * (pop26 / pop23)
    for mult in (1, 2, 3):
        rows.append({"scenario": name, "pm25_exposure_2026": round(e26, 1), "dalys_2026": round(dalys26),
                     "multiplier": mult, "cost_million_usd": round(dalys26 * gdp_pc * mult / 1e6), "gdp_per_capita_used": round(gdp_pc)})
pd.DataFrame(rows).to_csv(HERE / "scenarios_2026_pm25_cost.csv", index=False)
print(pd.DataFrame(rows).to_string(index=False))
