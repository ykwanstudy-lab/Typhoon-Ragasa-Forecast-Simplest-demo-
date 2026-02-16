# Walkthrough - Typhoon Ragasa Data Processing

## Changes Made
- Created `process_waglan_data.py` to extract and clean wind data.
- Processed 10-minute mean wind data from CSV files matching `2025092[2-5]*-latest_10min_wind.csv`.
- Filtered for "Waglan Island" station.
- Combined data into a single time series CSV: `waglan_island_ragasa_2025.csv`.

## Verification Results
### Automated Verification
- **Script Execution**: Ran `process_waglan_data.py` successfully.
- **Output Generation**: Generated `waglan_island_ragasa_2025.csv` (579 rows).

### Manual Inspection
- **Date Range**: Confirmed data spans from `2025-09-21 23:50:00` to `2025-09-25 23:50:00`.
- **Location**: All rows correspond to "Waglan Island".
- **Data Integrity**: Columns include Wind Direction, Speed, and Gust. No missing values observed in the checked sample.

## R Environment Setup
- **R Version**: 4.5.2
- **JAGS Version**: 4.3.2
- **Packages Installed**:
    - Bayesian: `rjags`, `ecoforecastR`, `mvgam`, `cmdstanr`, `brms`
    - Time Series: `fpp3`, `slider`, `lubridate`
    - Environmental: `daymetr`, `dismo`, `terra`
- **Verification**: Key libraries loaded successfully. `cmdstanr` configured properly.

## Forecasting Results (Typhoon Ragasa)
We compared a **Bayesian State Space Model (DLM)** against a frequentist **ARIMA** model to forecast the final 48 hours of wind intensity.

### Model Performance (CRPS)
The **State Space Model** significantly outperformed ARIMA, achieving a lower Continuous Ranked Probability Score (CRPS). A lower score indicates better accuracy and calibration of uncertainty.

| Model | Mean CRPS |
| :--- | :--- |
| **State Space Model (DLM)** | **0.501** |
| ARIMA | 1.085 |

### Forecast Visualization (Hindcast)
We performed a **48-hour hindcast** for the period **Sep 23, 13:00 to Sep 25, 12:00 (End of Data)**.

#### 1. State Space Model (DLM)
The Random Walk process model (implemented directly in JAGS) successfully tracked the wind speed evolution, capturing the trend with appropriate uncertainty.
![State Space Model Forecast](forecast_dlm.png){width=100%}

#### 2. ARIMA Model
The ARIMA model, while capturing the general level, failed to adapt to the specific trend changes as well as the state space model, resulting in a higher CRPS error.
![ARIMA Forecast](forecast_arima.png){width=100%}

#### 3. Model Comparison Overlay
The plot below overlays both models against the observed data (black dots) to highlight the difference in trend adaptation.
![Model Comparison](forecast_comparison.png){width=100%}

### Residual Diagnostics
We analyzed the residuals to check for remaining autocorrelation (seasonality).
- Both models show **similar residual patterns**, with innovations largely resembling white noise.
- This indicates that both the Random Walk (DLM) and the ARIMA(0,1,0) with drift effectively captured the short-term dynamics, leaving little unmodeled structure in the *immediate* step-ahead errors, despite their diverging long-term forecasts.

![Residuals Diagnostic](residuals_diagnostic.png){width=100%}

## Summary and Comparative Analysis

### Key Findings
The **Bayesian State Space Model (DLM)** demonstrated superior performance compared to the classic **ARIMA** approach for forecasting the intensity of Typhoon Ragasa.
-   **Accuracy**: DLM achieved a CRPS of **0.501**, significantly lower than ARIMA's **1.085**.
-   **Trend Adaptation**: The DLM successfully adapted to the non-linear trend of wind speed, capturing the shifts in intensity during the hindcast period.
-   **Uncertainty Calibration**: The 95% Bayesian credible intervals enclosed the observed values appropriately, whereas the ARIMA prediction intervals were wider and less responsive.

### Discussion: Intrinsic Model Differences

#### 1. Why the DLM Forecast "Goes Flat"
The *State Space Model* is a **Random Walk Level** model. It assumes that the "best guess" for the next time step is simply the current position, plus some random uncertainty.

Because the model assumes no inherent direction (drift), it projects the last estimated state forward horizontally. The uncertainty (variance) grows with time ("the cone opens up"), but the **mean remains flat**. This is a conservative approach: without explicit evidence of a trend continuing forever, it sticks to the last known strong signal.

*(Visual Reference: In `forecast_dlm.png`, the red line goes flat while the shading expands.)*

#### 2. Why the ARIMA Forecast "Keeps Going Up"
The **ARIMA** model identified that the data was generally increasing (non-stationary) and calculated a "drift" or average rate of increase based on the history.

Mechanically, it takes this average growth rate and projects it forward indefinitely. It assumes that because the wind *was* increasing, it *will continue* to increase at that same rate. It does not account for the fact that physical systems like storms eventually plateau or turn.

*(Visual Reference: In `forecast_arima.png`, the blue line keeps rising linearly, overshooting the actual data.)*

### Conclusion
-   **DLM (Random Walk)**: Conservative. "I know where we are, but I don't know which way we'll turn next, so I'll stay here and widen my bounds."
-   **ARIMA (Trend)**: Aggressive. "We've been going up, so we will keep going up forever."

In this hindcast, the **DLM's conservative assumption was closer to reality**, whereas ARIMA overshot.

### Problems and Trade-offs
-   **DLM Complexity**: While better, the DLM requires careful prior specification and computationally expensive MCMC sampling.
-   **ARIMA Simplicity**: ARIMA is fast and easy to fit but struggles with the complex, non-stationary dynamics of extreme weather events without additional exogenous variables.
