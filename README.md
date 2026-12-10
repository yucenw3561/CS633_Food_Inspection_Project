# CS633 — Chicago Food Inspections (2019–2025)

**Team:** Clean Plate Club
**Members:** Yucen Wang, Zi Fang, Joshua Hua

This project compares food safety violations in routine (Canvass) and Complaint inspections using Apriori and groups restaurants by their historical inspection profiles using K-means.

**Data source:** [City of Chicago — Food Inspections](https://data.cityofchicago.org/d/4ijn-s7e5)

## 1. Setup

Install Microsoft ODBC Driver 18 for SQL Server separately; on macOS, unixODBC is also required. The SQL Server instance must be running and your login must have permission to create the database and tables.

From the project root, create or activate the Python environment and install dependencies:

```bash
conda create -n cs633 python=3.11 -y
conda activate cs633
python -m pip install -r requirements.txt
```

If `cs633` already exists, skip the creation command. Select this environment as the Python interpreter and notebook kernel in VS Code.

Create a `.env` file in the project root with your own SQL Server credentials:

```dotenv
FOOD_SQL_CONNECTION_STRING="DRIVER={ODBC Driver 18 for SQL Server};SERVER=localhost,1433;DATABASE=ChicagoFoodInspections;UID=sa;PWD={YOUR_PASSWORD};Encrypt=yes;TrustServerCertificate=yes;"
```

Adjust the server, port and login as needed. This example uses a local development server. Never commit `.env` or real passwords to Git; add `.env` to `.gitignore`.

## 2. Running order

Run the files in numerical order, from **00 to 10**, using the latest corrected versions. Run Python scripts from the project root, SQL files using the MSSQL extension, and notebooks using **Run All** (or execute cells sequentially for review).

| Order | File | Purpose |
|---|---|---|
| 00 | `00_load_data.py` | Download/cache the source CSV and create the 2019–2025 subset. |
| 01 | `01_profile.ipynb` | Profile data quality, missing values, duplicates and text formats; document the cleaning plan. |
| 02 | `02_create_staging.sql` | Create the database and raw staging table. |
| 03 | `03_import_staging.py` | Import the subset CSV into SQL Server and validate row counts. |
| 04 | `04_preprocess.sql` | Standardize missing values, clean text and categories, convert data types and flag unidentified licenses. |
| 05 | `05_restaurant_filter.sql` | Keep only records classified as RESTAURANT and validate the filtered dataset. |
| 06 | `06_extract_violations.sql` | Split violation text, extract codes, descriptions and comments, and validate the occurrence table. |
| 07 | `07_create_star_schema.sql` | Create date, restaurant, inspection type and result dimensions, plus the inspection fact table; validate joins. |
| 08 | `08_apriori.ipynb` | Compare frequent violation combinations and association rules between Canvass and Complaint inspections. |
| 09 | `09_kmeans.ipynb` | Group restaurants using historical inspection features; evaluate cluster quality and stability. |
| 10 | `10_evaluation.ipynb` | Summarize findings, robustness checks and limitations of both techniques. |

Execute `.py` files with `python 00_load_data.py` or `python 03_import_staging.py`, respectively, at their positions in the sequence. Step 03 requires the connection string to be loaded; the final local version should include `load_dotenv(override=True)`. If using an older version, set `FOOD_SQL_CONNECTION_STRING` in the process environment before running it.

SQL files are intended to run as complete files on a fresh database in order. Review the Messages and Results tabs after each file; an error in one `GO` batch may not stop later batches. Stop and resolve errors before moving to the next file. For Step 06, review parsing and description consistency before publishing the final table if validation reveals unexpected results.

## 3. Expected validation counts

| Dataset | Records |
|---|---:|
| Raw 2019–2025 subset / general cleaned inspections | 123,673 |
| Restaurant inspections / inspection fact table | 86,250 |
| Individual violation occurrences | 319,513 |
| Distinct inspection/code pairs | 284,000 |
| Distinct violation codes | 64 |
| Apriori baskets (Canvass / Complaint) | 33,366 / 8,235 |
| K-means eligible restaurant licenses | 8,395 |

## 4. Reproducibility notes

- Use the original project data snapshot (`data/food_inspections_2019_2025.csv`) and keep `data/dataset_snapshot.json` if available. A fresh download from the live portal may change the counts and cause validation checks to fail.
- First-time execution is recommended on a fresh database.
- Step 10 documents the reported results; update it if the dataset or model settings change.
