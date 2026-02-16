library(dplyr)
library(lubridate)
library(readr)
library(ggplot2)
library(rjags)
library(fpp3)
library(scoringRules)
library(gridExtra)

# 1. Data Setup
data_path <- "waglan_island_ragasa_2025.csv"
if(!file.exists(data_path)) stop("Data file not found!")

# Suppress messages during read
raw_data <- suppressMessages(read_csv(data_path)) %>%
  rename(time = `Date time`, wind_speed = `10-Minute Mean Speed(km/hour)`) %>%
  select(time, wind_speed)

# Aggregate to Hourly Maximums
hourly_data <- raw_data %>%
  mutate(time = floor_date(time, "hour")) %>%
  group_by(time) %>%
  summarise(wind_speed = max(wind_speed, na.rm = TRUE), .groups = "drop") %>%
  as_tsibble(index = time)

hourly_data <- hourly_data %>% mutate(log_wind = log(wind_speed))

n_forecast <- 48
n_total <- nrow(hourly_data)

train_data <- hourly_data[1:(n_total - n_forecast), ]
test_data  <- hourly_data[(n_total - n_forecast + 1):n_total, ]

# --- MODEL 1: ARIMA (Frequentist) ---
print("Fitting ARIMA Model...")
arima_fit <- train_data %>% model(ARIMA(log_wind))
arima_fc <- arima_fit %>% forecast(h = n_forecast)

# --- MODEL 2: State Space Model (Bayesian DLM - Random Walk) ---
print("Fitting State Space Model (JAGS)...")

# Prepare data for JAGS
# We "hindcast" by treating the last 48 hours as missing (NA)
y_full <- hourly_data$log_wind
y_full[(n_total - n_forecast + 1):n_total] <- NA

# JAGS Loop Model
rw_model_code <- "
model {
  # Priors
  tau_obs ~ dgamma(0.01, 0.01)
  tau_add ~ dgamma(0.01, 0.01)
  
  # Initial State
  x[1] ~ dnorm(y_init, 0.01)

  # Process Model (Random Walk: x[t] depends on x[t-1])
  for(t in 2:n_obs) {
    x[t] ~ dnorm(x[t-1], tau_add)
  }

  # Observation Model (y[t] depends on x[t])
  for(t in 1:n_obs) {
    y[t] ~ dnorm(x[t], tau_obs)
  }
}"

cat(rw_model_code, file="rw_model_fixed.txt")

# Robust Initialization
y_init_val <- y_full[1]
if(is.na(y_init_val)) y_init_val <- mean(y_full, na.rm=TRUE)

jags_data <- list(
    y = y_full,
    n_obs = as.numeric(n_total),
    y_init = as.numeric(y_init_val)
)

# Initialize latent state x to mean to aid convergence
x_init <- rep(mean(y_full, na.rm=TRUE), n_total)
init <- list(x = x_init, tau_add = 1, tau_obs = 1)

print("Initializing JAGS model...")
j.model <- jags.model("rw_model_fixed.txt", data = jags_data, inits = init, n.chains = 3)

print("Running MCMC...")
j.out <- coda.samples(j.model, variable.names = c("x"), n.iter = 5000)
# Discard burn-in (first 1000)
dlm_params <- as.matrix(window(j.out, start=1001))

# Extract State Posteriors
x_cols <- grep("^x\\[", colnames(dlm_params))
x_post <- dlm_params[, x_cols]

dlm_median <- apply(x_post, 2, median)
dlm_lower  <- apply(x_post, 2, quantile, 0.025)
dlm_upper  <- apply(x_post, 2, quantile, 0.975)

# --- CRPS CALCULATION ---
print("Calculating CRPS...")
obs_test_log <- test_data$log_wind

# ARIMA CRPS (Normal approximation)
arima_dists <- arima_fc %>% filter(.model == "ARIMA(log_wind)")
arima_mu <- arima_dists$.mean
arima_sig <- sqrt(distributional::variance(arima_dists$log_wind))
crps_arima <- crps_norm(y = obs_test_log, mean = arima_mu, sd = arima_sig)

# DLM CRPS (Sample based)
test_indices <- (n_total - n_forecast + 1):n_total
dlm_test_samples <- x_post[, test_indices] 
crps_dlm <- crps_sample(y = obs_test_log, dat = t(dlm_test_samples))

scores <- data.frame(
  Model = c("ARIMA", "State Space Model"),
  Mean_CRPS = c(mean(crps_arima), mean(crps_dlm))
)
print("--- CRPS SCORES ---")
print(scores)
write_csv(scores, "crps_comparison.csv")

# Plotting - SEPARATE PLOTS (Base R)
print("Generating Plots...")

df_plot <- data.frame(
  Time = hourly_data$time,
  Observed = hourly_data$log_wind,
  DLM_Median = dlm_median,
  DLM_Lower = dlm_lower,
  DLM_Upper = dlm_upper
)

arima_int <- arima_fc %>% hilo(level = 95) %>% filter(.model == "ARIMA(log_wind)")
arima_df <- data.frame(
    Time = arima_int$time,
    ARIMA_Mean = arima_fc$.mean,
    ARIMA_Lower = arima_int$`95%`$lower,
    ARIMA_Upper = arima_int$`95%`$upper
)

df_plot <- left_join(df_plot, arima_df, by = "Time")
plot_start <- max(1, n_total - 100)
df_sub <- df_plot[plot_start:n_total, ]
hindcast_start <- min(test_data$time)

# 1. State Space Model Plot
png("forecast_dlm.png", width = 1000, height = 600)
# Setup plot area with observed data
plot(df_sub$Time, df_sub$Observed, lwd = 3, type = "l", col = "black",
     main = "State Space Model (DLM) Forecast", ylab = "Log Wind Speed", xlab = "Time",
     ylim = range(c(df_sub$Observed, df_sub$DLM_Lower, df_sub$DLM_Upper), na.rm=TRUE))

# Add Hindcast Line
abline(v = hindcast_start, lty = 2, col = "gray40", lwd = 2)
text(hindcast_start, max(df_sub$DLM_Upper, na.rm=T), "Hindcast Start", pos = 4, col="gray40")

# Add Forecast Lines
lines(df_sub$Time, df_sub$DLM_Median, lwd = 4, col = "red") # Median: Red Solid
lines(df_sub$Time, df_sub$DLM_Upper, lwd = 3, col = "red", lty = "dotted") # Upper: Red Dotted
lines(df_sub$Time, df_sub$DLM_Lower, lwd = 3, col = "blue", lty = "dotted") # Lower: Blue Dotted

legend("topleft", legend=c("Observed", "Median (Red Solid)", "Upper (Red Dotted)", "Lower (Blue Dotted)"),
       col=c("black", "red", "red", "blue"), lty=c(1,1,3,3), lwd=c(3,4,3,3))
dev.off()

# 2. ARIMA Plot
png("forecast_arima.png", width = 1000, height = 600)
# Setup plot area
plot(df_sub$Time, df_sub$Observed, lwd = 3, type = "l", col = "black",
     main = "ARIMA Forecast", ylab = "Log Wind Speed", xlab = "Time",
     ylim = range(c(df_sub$Observed, df_sub$ARIMA_Lower, df_sub$ARIMA_Upper), na.rm=TRUE))

# Add Hindcast Line
abline(v = hindcast_start, lty = 2, col = "gray40", lwd = 2)
text(hindcast_start, max(df_sub$ARIMA_Upper, na.rm=T), "Hindcast Start", pos = 4, col="gray40")

# Add Forecast Lines
lines(df_sub$Time, df_sub$ARIMA_Mean, lwd = 4, col = "red") # Mean: Red Solid (as requested)
lines(df_sub$Time, df_sub$ARIMA_Upper, lwd = 3, col = "red", lty = "dotted") # Upper: Red Dotted
lines(df_sub$Time, df_sub$ARIMA_Lower, lwd = 3, col = "blue", lty = "dotted") # Lower: Blue Dotted

legend("topleft", legend=c("Observed", "Mean (Red Solid)", "Upper (Red Dotted)", "Lower (Blue Dotted)"),
       col=c("black", "red", "red", "blue"), lty=c(1,1,3,3), lwd=c(3,4,3,3))
dev.off()

# Residuals
arima_res <- residuals(arima_fit)$.resid
dlm_res <- (hourly_data$log_wind - dlm_median)[1:(n_total - n_forecast)]

png("residuals_diagnostic.png", width=800, height=800)
par(mfrow=c(2,1))
acf(arima_res, main="ARIMA Residuals")
acf(dlm_res, main="DLM Residuals")
dev.off()

print("Script Finished.")
