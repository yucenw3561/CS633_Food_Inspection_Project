# 03_import_staging.py
# Run after 02_create_staging.sql
# Imports the 2019–2025 inspection dataset into the SQL Server staging table for further processing.
import os
from pathlib import Path
import pandas as pd
import pyodbc
from dotenv import load_dotenv

COLS = ['Inspection ID', 'DBA Name', 'AKA Name', 'License #', 'Facility Type',
        'Risk', 'Address', 'City', 'State', 'Zip', 'Inspection Date',
        'Inspection Type', 'Results', 'Violations', 'Latitude', 'Longitude', 'Location']
path = Path('data/food_inspections_2019_2025.csv')
if not path.exists():
    path = Path('food_inspections_2019_2025.csv')
df = pd.read_csv(path, dtype='string', keep_default_na=False, low_memory=False)
if list(df.columns) != COLS:
    raise ValueError(f'Unexpected CSV schema/order: {list(df.columns)}')
if len(df) != 123673:
    raise ValueError(f'Unexpected row count: {len(df)} (expected 123673)')
load_dotenv()
conn_str = os.environ['FOOD_SQL_CONNECTION_STRING']
conn = pyodbc.connect(conn_str, autocommit=False)
try:
    cur = conn.cursor()
    if cur.execute('SELECT DB_NAME()').fetchone()[0] != 'ChicagoFoodInspections':
        raise RuntimeError('Connect to ChicagoFoodInspections before importing.')
    count = cur.execute('SELECT COUNT_BIG(*) FROM dbo.food_inspections_raw WITH (TABLOCKX,HOLDLOCK)').fetchone()[0]
    if count != 0:
        raise RuntimeError(f'Staging table already has {count} rows; refusing to append.')
    sql = 'INSERT INTO dbo.food_inspections_raw (' + ','.join(f'[{c}]' for c in COLS) + ') VALUES (' + ','.join('?' for _ in COLS) + ')'
    for start in range(0, len(df), 1000):
        batch = [tuple(None if pd.isna(v) else str(v) for v in row)
                 for row in df.iloc[start:start+1000].itertuples(index=False, name=None)]
        cur.executemany(sql, batch)
    actual = cur.execute('SELECT COUNT_BIG(*) FROM dbo.food_inspections_raw').fetchone()[0]
    if actual != len(df):
        raise RuntimeError(f'Row-count mismatch: {actual} vs {len(df)}')
    conn.commit()
    print(f'Imported {actual:,} rows and {len(COLS)} attributes successfully.')
except Exception:
    conn.rollback()
    raise
finally:
    conn.close()
