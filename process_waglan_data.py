import pandas as pd
import os
import re

# Configuration
DATA_DIR = r"c:/Users/yckwa/OneDrive/桌面/Typhoon Ragasa"
OUTPUT_FILE = r"C:\Users\yckwa\.gemini\antigravity\brain\ea8ff97e-bbd8-4155-a9cb-bb3bd92fd521\waglan_island_ragasa_2025.csv"
STATION_NAME = "Waglan Island"
DATE_PATTERN = r"2025092[2-5].*-latest_10min_wind.csv"

def process_data():
    print(f"Searching for files in {DATA_DIR} matching {DATE_PATTERN}...")
    
    regex = re.compile(DATE_PATTERN)
    all_files = []
    
    # Walk through directory
    for root, dirs, files in os.walk(DATA_DIR):
        for file in files:
            if regex.match(file):
                 all_files.append(os.path.join(root, file))
    
    print(f"Found {len(all_files)} files.")
    
    if not all_files:
        print("No files found. Exiting.")
        return

    dfs = []
    
    for file in all_files:
        try:
            # Read CSV
            df = pd.read_csv(file)
            
            if 'Automatic Weather Station' in df.columns:
                # Filter for Waglan Island
                waglan_df = df[df['Automatic Weather Station'] == STATION_NAME].copy()
                
                if not waglan_df.empty:
                    dfs.append(waglan_df)
            else:
                 print(f"Skipping {file}: 'Automatic Weather Station' not found")
                
        except Exception as e:
            print(f"Error processing {file}: {e}")

    if not dfs:
        print("No data found for Waglan Island.")
        return

    # Combine all dataframes
    final_df = pd.concat(dfs, ignore_index=True)
    
    # Convert Date time to datetime objects
    if 'Date time' in final_df.columns:
        final_df['Date time'] = pd.to_datetime(final_df['Date time'], format='%Y%m%d%H%M')
        final_df = final_df.sort_values('Date time')
        final_df = final_df.drop_duplicates(subset=['Date time'])
    else:
        print("Warning: 'Date time' column not found.")
    
    # Reset index
    final_df = final_df.reset_index(drop=True)
    
    print(f"Data processed. Rows: {len(final_df)}")
    if not final_df.empty:
        print(final_df.head())
        print(final_df.tail())
    
    # Save to CSV
    final_df.to_csv(OUTPUT_FILE, index=False)
    print(f"Saved to {OUTPUT_FILE}")

if __name__ == "__main__":
    process_data()
