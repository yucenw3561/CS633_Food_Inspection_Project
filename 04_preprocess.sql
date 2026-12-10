/* 
04_preprocess.sql
Run after 03_import_staging.py. Please wait until the script completes before proceeding.

Cleans and standardizes the inspection data, including missing values, text formatting, inconsistent city names, 
data types, and unidentified license numbers while preserving the original records.
Createdbo.food_inspections_clean from dbo.food_inspections_raw for data cleaning.
*/

-- ============================================================
-- SECTION 0A: Validate raw import
-- Compare against Part A; no changes.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

SELECT COUNT_BIG(*) AS total_rows, COUNT(DISTINCT [Inspection ID]) AS unique_inspection_ids,
 SUM(CASE WHEN UPPER(TRIM([Facility Type]))=N'RESTAURANT' THEN 1 ELSE 0 END) AS restaurant_rows,
 MIN(TRY_CONVERT(date,[Inspection Date],101)) AS earliest_date,
 MAX(TRY_CONVERT(date,[Inspection Date],101)) AS latest_date
FROM dbo.food_inspections_raw;
-- Expected: 123673 rows, 123673 IDs, 86250 restaurants, dates 2019–2025.

IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_raw) <> 123673
 OR (SELECT COUNT(DISTINCT [Inspection ID]) FROM dbo.food_inspections_raw) <> 123673
 OR EXISTS (SELECT 1 FROM dbo.food_inspections_raw WHERE [Inspection ID] IS NULL OR TRIM([Inspection ID])=N'' OR [Inspection ID] COLLATE Latin1_General_100_BIN2 LIKE N'%[^0-9]%' OR DATALENGTH([Inspection ID])>100)
 OR (SELECT COUNT_BIG(*) FROM dbo.food_inspections_raw WHERE UPPER(TRIM([Facility Type]))=N'RESTAURANT') <> 86250
    THROW 50001, 'Raw validation failed; review Step 03.', 1;

-- Conclusion: 0 rows removed; raw table unchanged.
GO

-- ============================================================
-- SECTION 0B: Initialize / reset clean table
-- Reset discards previous clean-table changes, not raw data. Run only to start over.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_raw) <> 123673
 OR (SELECT COUNT(DISTINCT [Inspection ID]) FROM dbo.food_inspections_raw) <> 123673
 OR EXISTS (SELECT 1 FROM dbo.food_inspections_raw WHERE [Inspection ID] IS NULL OR TRIM([Inspection ID])=N'' OR [Inspection ID] COLLATE Latin1_General_100_BIN2 LIKE N'%[^0-9]%' OR DATALENGTH([Inspection ID])>100)
 OR (SELECT COUNT_BIG(*) FROM dbo.food_inspections_raw WHERE UPPER(TRIM([Facility Type]))=N'RESTAURANT') <> 86250
    THROW 50001, 'Raw validation failed; review Step 03.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

DROP TABLE IF EXISTS dbo.food_inspections_clean;
    EXEC sys.sp_executesql N'
        SELECT * INTO dbo.food_inspections_clean FROM dbo.food_inspections_raw;
        ALTER TABLE dbo.food_inspections_clean ALTER COLUMN [Inspection ID] nvarchar(50) NOT NULL;
        ALTER TABLE dbo.food_inspections_clean ADD CONSTRAINT PK_food_inspections_clean PRIMARY KEY ([Inspection ID]);';

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT COUNT_BIG(*) AS rows_retained, 0 AS source_rows_removed FROM dbo.food_inspections_clean;
-- Conclusion: raw records copied; expected 123673; previous derived table replaced.
GO

-- ============================================================
-- SECTION 1: Missing values
-- A2/A4 from 01_profile: 36905 blank Violations; no textual placeholders. NULL does not mean zero violations.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40)
    THROW 50012, 'Text stages must precede type conversion; reset using 0B if needed.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

DROP TABLE IF EXISTS #before;
SELECT [Inspection ID], [DBA Name], [AKA Name], [License #], [Facility Type], [Risk], [Address], [City], [State], [Zip], [Inspection Date], [Inspection Type], [Results], [Violations], [Latitude], [Longitude], [Location] INTO #before FROM dbo.food_inspections_clean;

PRINT 'Affected records before cleaning (per attribute)';

SELECT COUNT_BIG(CASE WHEN ([DBA Name] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([DBA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [DBA Name] END) IS NULL) OR DATALENGTH([DBA Name])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([DBA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [DBA Name] END) OR [DBA Name] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([DBA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [DBA Name] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [DBA Name],
 COUNT_BIG(CASE WHEN ([AKA Name] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([AKA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [AKA Name] END) IS NULL) OR DATALENGTH([AKA Name])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([AKA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [AKA Name] END) OR [AKA Name] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([AKA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [AKA Name] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [AKA Name],
 COUNT_BIG(CASE WHEN ([License #] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([License #],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [License #] END) IS NULL) OR DATALENGTH([License #])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([License #],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [License #] END) OR [License #] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([License #],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [License #] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [License #],
 COUNT_BIG(CASE WHEN ([Facility Type] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Facility Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Facility Type] END) IS NULL) OR DATALENGTH([Facility Type])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Facility Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Facility Type] END) OR [Facility Type] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Facility Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Facility Type] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN ([Risk] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Risk],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Risk] END) IS NULL) OR DATALENGTH([Risk])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Risk],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Risk] END) OR [Risk] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Risk],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Risk] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN ([Address] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Address],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Address] END) IS NULL) OR DATALENGTH([Address])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Address],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Address] END) OR [Address] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Address],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Address] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Address],
 COUNT_BIG(CASE WHEN ([City] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([City],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [City] END) IS NULL) OR DATALENGTH([City])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([City],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [City] END) OR [City] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([City],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [City] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN ([State] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([State],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [State] END) IS NULL) OR DATALENGTH([State])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([State],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [State] END) OR [State] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([State],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [State] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN ([Zip] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Zip],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Zip] END) IS NULL) OR DATALENGTH([Zip])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Zip],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Zip] END) OR [Zip] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Zip],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Zip] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Zip],
 COUNT_BIG(CASE WHEN ([Inspection Date] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Date],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Date] END) IS NULL) OR DATALENGTH([Inspection Date])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Date],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Date] END) OR [Inspection Date] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Date],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Date] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Inspection Date],
 COUNT_BIG(CASE WHEN ([Inspection Type] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Type] END) IS NULL) OR DATALENGTH([Inspection Type])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Type] END) OR [Inspection Type] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Type] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN ([Results] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Results],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Results] END) IS NULL) OR DATALENGTH([Results])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Results],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Results] END) OR [Results] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Results],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Results] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Results],
 COUNT_BIG(CASE WHEN ([Violations] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Violations],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Violations] END) IS NULL) OR DATALENGTH([Violations])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Violations],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Violations] END) OR [Violations] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Violations],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Violations] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Violations],
 COUNT_BIG(CASE WHEN ([Latitude] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Latitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Latitude] END) IS NULL) OR DATALENGTH([Latitude])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Latitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Latitude] END) OR [Latitude] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Latitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Latitude] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Latitude],
 COUNT_BIG(CASE WHEN ([Longitude] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Longitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Longitude] END) IS NULL) OR DATALENGTH([Longitude])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Longitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Longitude] END) OR [Longitude] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Longitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Longitude] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Longitude],
 COUNT_BIG(CASE WHEN ([Location] IS NOT NULL AND (CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Location],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Location] END) IS NULL) OR DATALENGTH([Location])<>DATALENGTH(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Location],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Location] END) OR [Location] COLLATE Latin1_General_100_BIN2<>(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Location],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Location] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Location]
FROM dbo.food_inspections_clean;

UPDATE dbo.food_inspections_clean SET
 [DBA Name] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([DBA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [DBA Name] END,
 [AKA Name] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([AKA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [AKA Name] END,
 [License #] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([License #],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [License #] END,
 [Facility Type] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Facility Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Facility Type] END,
 [Risk] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Risk],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Risk] END,
 [Address] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Address],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Address] END,
 [City] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([City],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [City] END,
 [State] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([State],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [State] END,
 [Zip] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Zip],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Zip] END,
 [Inspection Date] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Date],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Date] END,
 [Inspection Type] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Inspection Type] END,
 [Results] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Results],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Results] END,
 [Violations] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Violations],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Violations] END,
 [Latitude] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Latitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Latitude] END,
 [Longitude] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Longitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Longitude] END,
 [Location] = CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Location],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN NULL ELSE [Location] END;

DROP TABLE IF EXISTS #changes;
SELECT b.[Inspection ID], v.attribute, v.old_value, v.new_value
INTO #changes
FROM #before b JOIN dbo.food_inspections_clean w ON b.[Inspection ID]=w.[Inspection ID]
CROSS APPLY (VALUES
(N'DBA Name', b.[DBA Name], w.[DBA Name]),
(N'AKA Name', b.[AKA Name], w.[AKA Name]),
(N'License #', b.[License #], w.[License #]),
(N'Facility Type', b.[Facility Type], w.[Facility Type]),
(N'Risk', b.[Risk], w.[Risk]),
(N'Address', b.[Address], w.[Address]),
(N'City', b.[City], w.[City]),
(N'State', b.[State], w.[State]),
(N'Zip', b.[Zip], w.[Zip]),
(N'Inspection Date', b.[Inspection Date], w.[Inspection Date]),
(N'Inspection Type', b.[Inspection Type], w.[Inspection Type]),
(N'Results', b.[Results], w.[Results]),
(N'Violations', b.[Violations], w.[Violations]),
(N'Latitude', b.[Latitude], w.[Latitude]),
(N'Longitude', b.[Longitude], w.[Longitude]),
(N'Location', b.[Location], w.[Location])
) v(attribute,old_value,new_value)
WHERE (v.old_value IS NULL AND v.new_value IS NOT NULL)
   OR (v.old_value IS NOT NULL AND v.new_value IS NULL)
   OR DATALENGTH(v.old_value)<>DATALENGTH(v.new_value)
   OR v.old_value COLLATE Latin1_General_100_BIN2<>v.new_value COLLATE Latin1_General_100_BIN2;
SELECT a.attribute, COUNT_BIG(c.attribute) AS rows_changed
FROM (VALUES (N'DBA Name'),(N'AKA Name'),(N'License #'),(N'Facility Type'),(N'Risk'),(N'Address'),(N'City'),(N'State'),(N'Zip'),(N'Inspection Date'),(N'Inspection Type'),(N'Results'),(N'Violations'),(N'Latitude'),(N'Longitude'),(N'Location')) a(attribute)
LEFT JOIN #changes c ON a.attribute=c.attribute GROUP BY a.attribute ORDER BY a.attribute;
SELECT COUNT(DISTINCT [Inspection ID]) AS distinct_rows_changed,
 (SELECT COUNT_BIG(*) FROM #before)-(SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_removed,
 (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_retained FROM #changes;
;WITH examples AS (
 SELECT *, ROW_NUMBER() OVER(PARTITION BY attribute ORDER BY [Inspection ID]) AS rn FROM #changes
)
SELECT [Inspection ID], attribute, LEFT(old_value,350) AS before_excerpt,
 LEFT(new_value,350) AS after_excerpt, DATALENGTH(old_value) AS before_bytes,
 DATALENGTH(new_value) AS after_bytes FROM examples WHERE rn<=3 ORDER BY attribute,rn;
DROP TABLE #changes;
DROP TABLE #before;

PRINT 'Remaining flagged records (per attribute)';

SELECT COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([DBA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [DBA Name],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([AKA Name],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [AKA Name],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([License #],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [License #],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Facility Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Risk],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Address],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Address],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([City],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([State],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Zip],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Zip],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Date],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Inspection Date],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Inspection Type],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Results],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Results],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Violations],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Violations],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Latitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Latitude],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Longitude],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Longitude],
 COUNT_BIG(CASE WHEN TRIM(REPLACE(REPLACE(REPLACE([Location],NCHAR(9),N' '),NCHAR(10),N' '),NCHAR(13),N' '))=N'' THEN 1 END) AS [Location]
FROM dbo.food_inspections_clean;

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: Blank ASCII spaces/tabs/CR/LF standardized to NULL; nonblank values retained. Expected rows removed: 0; retained: 123673.
GO

-- ============================================================
-- SECTION 2: Trim whitespace and normalize tabs
-- A6: 80576 Address edge-space flags; tabs also detected.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40)
    THROW 50012, 'Text stages must precede type conversion; reset using 0B if needed.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

DROP TABLE IF EXISTS #before;
SELECT [Inspection ID], [DBA Name], [AKA Name], [License #], [Facility Type], [Risk], [Address], [City], [State], [Zip], [Inspection Date], [Inspection Type], [Results], [Violations], [Latitude], [Longitude], [Location] INTO #before FROM dbo.food_inspections_clean;

PRINT 'Affected records before cleaning (per attribute)';

SELECT COUNT_BIG(CASE WHEN ([DBA Name] IS NOT NULL AND (TRIM(REPLACE([DBA Name],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([DBA Name])<>DATALENGTH(TRIM(REPLACE([DBA Name],NCHAR(9),N' '))) OR [DBA Name] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([DBA Name],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [DBA Name],
 COUNT_BIG(CASE WHEN ([AKA Name] IS NOT NULL AND (TRIM(REPLACE([AKA Name],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([AKA Name])<>DATALENGTH(TRIM(REPLACE([AKA Name],NCHAR(9),N' '))) OR [AKA Name] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([AKA Name],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [AKA Name],
 COUNT_BIG(CASE WHEN ([License #] IS NOT NULL AND (TRIM(REPLACE([License #],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([License #])<>DATALENGTH(TRIM(REPLACE([License #],NCHAR(9),N' '))) OR [License #] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([License #],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [License #],
 COUNT_BIG(CASE WHEN ([Facility Type] IS NOT NULL AND (TRIM(REPLACE([Facility Type],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Facility Type])<>DATALENGTH(TRIM(REPLACE([Facility Type],NCHAR(9),N' '))) OR [Facility Type] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Facility Type],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN ([Risk] IS NOT NULL AND (TRIM(REPLACE([Risk],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Risk])<>DATALENGTH(TRIM(REPLACE([Risk],NCHAR(9),N' '))) OR [Risk] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Risk],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN ([Address] IS NOT NULL AND (TRIM(REPLACE([Address],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Address])<>DATALENGTH(TRIM(REPLACE([Address],NCHAR(9),N' '))) OR [Address] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Address],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Address],
 COUNT_BIG(CASE WHEN ([City] IS NOT NULL AND (TRIM(REPLACE([City],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([City])<>DATALENGTH(TRIM(REPLACE([City],NCHAR(9),N' '))) OR [City] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([City],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN ([State] IS NOT NULL AND (TRIM(REPLACE([State],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([State])<>DATALENGTH(TRIM(REPLACE([State],NCHAR(9),N' '))) OR [State] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([State],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN ([Zip] IS NOT NULL AND (TRIM(REPLACE([Zip],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Zip])<>DATALENGTH(TRIM(REPLACE([Zip],NCHAR(9),N' '))) OR [Zip] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Zip],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Zip],
 COUNT_BIG(CASE WHEN ([Inspection Date] IS NOT NULL AND (TRIM(REPLACE([Inspection Date],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Inspection Date])<>DATALENGTH(TRIM(REPLACE([Inspection Date],NCHAR(9),N' '))) OR [Inspection Date] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Inspection Date],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Inspection Date],
 COUNT_BIG(CASE WHEN ([Inspection Type] IS NOT NULL AND (TRIM(REPLACE([Inspection Type],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Inspection Type])<>DATALENGTH(TRIM(REPLACE([Inspection Type],NCHAR(9),N' '))) OR [Inspection Type] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Inspection Type],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN ([Results] IS NOT NULL AND (TRIM(REPLACE([Results],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Results])<>DATALENGTH(TRIM(REPLACE([Results],NCHAR(9),N' '))) OR [Results] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Results],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Results],
 COUNT_BIG(CASE WHEN ([Violations] IS NOT NULL AND (TRIM(REPLACE([Violations],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Violations])<>DATALENGTH(TRIM(REPLACE([Violations],NCHAR(9),N' '))) OR [Violations] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Violations],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Violations],
 COUNT_BIG(CASE WHEN ([Latitude] IS NOT NULL AND (TRIM(REPLACE([Latitude],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Latitude])<>DATALENGTH(TRIM(REPLACE([Latitude],NCHAR(9),N' '))) OR [Latitude] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Latitude],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Latitude],
 COUNT_BIG(CASE WHEN ([Longitude] IS NOT NULL AND (TRIM(REPLACE([Longitude],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Longitude])<>DATALENGTH(TRIM(REPLACE([Longitude],NCHAR(9),N' '))) OR [Longitude] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Longitude],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Longitude],
 COUNT_BIG(CASE WHEN ([Location] IS NOT NULL AND (TRIM(REPLACE([Location],NCHAR(9),N' '))) IS NULL) OR DATALENGTH([Location])<>DATALENGTH(TRIM(REPLACE([Location],NCHAR(9),N' '))) OR [Location] COLLATE Latin1_General_100_BIN2<>(TRIM(REPLACE([Location],NCHAR(9),N' '))) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Location]
FROM dbo.food_inspections_clean;

UPDATE dbo.food_inspections_clean SET
 [DBA Name] = TRIM(REPLACE([DBA Name],NCHAR(9),N' ')),
 [AKA Name] = TRIM(REPLACE([AKA Name],NCHAR(9),N' ')),
 [License #] = TRIM(REPLACE([License #],NCHAR(9),N' ')),
 [Facility Type] = TRIM(REPLACE([Facility Type],NCHAR(9),N' ')),
 [Risk] = TRIM(REPLACE([Risk],NCHAR(9),N' ')),
 [Address] = TRIM(REPLACE([Address],NCHAR(9),N' ')),
 [City] = TRIM(REPLACE([City],NCHAR(9),N' ')),
 [State] = TRIM(REPLACE([State],NCHAR(9),N' ')),
 [Zip] = TRIM(REPLACE([Zip],NCHAR(9),N' ')),
 [Inspection Date] = TRIM(REPLACE([Inspection Date],NCHAR(9),N' ')),
 [Inspection Type] = TRIM(REPLACE([Inspection Type],NCHAR(9),N' ')),
 [Results] = TRIM(REPLACE([Results],NCHAR(9),N' ')),
 [Violations] = TRIM(REPLACE([Violations],NCHAR(9),N' ')),
 [Latitude] = TRIM(REPLACE([Latitude],NCHAR(9),N' ')),
 [Longitude] = TRIM(REPLACE([Longitude],NCHAR(9),N' ')),
 [Location] = TRIM(REPLACE([Location],NCHAR(9),N' '));

DROP TABLE IF EXISTS #changes;
SELECT b.[Inspection ID], v.attribute, v.old_value, v.new_value
INTO #changes
FROM #before b JOIN dbo.food_inspections_clean w ON b.[Inspection ID]=w.[Inspection ID]
CROSS APPLY (VALUES
(N'DBA Name', b.[DBA Name], w.[DBA Name]),
(N'AKA Name', b.[AKA Name], w.[AKA Name]),
(N'License #', b.[License #], w.[License #]),
(N'Facility Type', b.[Facility Type], w.[Facility Type]),
(N'Risk', b.[Risk], w.[Risk]),
(N'Address', b.[Address], w.[Address]),
(N'City', b.[City], w.[City]),
(N'State', b.[State], w.[State]),
(N'Zip', b.[Zip], w.[Zip]),
(N'Inspection Date', b.[Inspection Date], w.[Inspection Date]),
(N'Inspection Type', b.[Inspection Type], w.[Inspection Type]),
(N'Results', b.[Results], w.[Results]),
(N'Violations', b.[Violations], w.[Violations]),
(N'Latitude', b.[Latitude], w.[Latitude]),
(N'Longitude', b.[Longitude], w.[Longitude]),
(N'Location', b.[Location], w.[Location])
) v(attribute,old_value,new_value)
WHERE (v.old_value IS NULL AND v.new_value IS NOT NULL)
   OR (v.old_value IS NOT NULL AND v.new_value IS NULL)
   OR DATALENGTH(v.old_value)<>DATALENGTH(v.new_value)
   OR v.old_value COLLATE Latin1_General_100_BIN2<>v.new_value COLLATE Latin1_General_100_BIN2;
SELECT a.attribute, COUNT_BIG(c.attribute) AS rows_changed
FROM (VALUES (N'DBA Name'),(N'AKA Name'),(N'License #'),(N'Facility Type'),(N'Risk'),(N'Address'),(N'City'),(N'State'),(N'Zip'),(N'Inspection Date'),(N'Inspection Type'),(N'Results'),(N'Violations'),(N'Latitude'),(N'Longitude'),(N'Location')) a(attribute)
LEFT JOIN #changes c ON a.attribute=c.attribute GROUP BY a.attribute ORDER BY a.attribute;
SELECT COUNT(DISTINCT [Inspection ID]) AS distinct_rows_changed,
 (SELECT COUNT_BIG(*) FROM #before)-(SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_removed,
 (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_retained FROM #changes;
;WITH examples AS (
 SELECT *, ROW_NUMBER() OVER(PARTITION BY attribute ORDER BY [Inspection ID]) AS rn FROM #changes
)
SELECT [Inspection ID], attribute, LEFT(old_value,350) AS before_excerpt,
 LEFT(new_value,350) AS after_excerpt, DATALENGTH(old_value) AS before_bytes,
 DATALENGTH(new_value) AS after_bytes FROM examples WHERE rn<=3 ORDER BY attribute,rn;
DROP TABLE #changes;
DROP TABLE #before;

PRINT 'Remaining flagged records (per attribute)';

SELECT COUNT_BIG(CASE WHEN DATALENGTH([DBA Name])<>DATALENGTH(TRIM([DBA Name])) OR CHARINDEX(NCHAR(9),[DBA Name])>0 THEN 1 END) AS [DBA Name],
 COUNT_BIG(CASE WHEN DATALENGTH([AKA Name])<>DATALENGTH(TRIM([AKA Name])) OR CHARINDEX(NCHAR(9),[AKA Name])>0 THEN 1 END) AS [AKA Name],
 COUNT_BIG(CASE WHEN DATALENGTH([License #])<>DATALENGTH(TRIM([License #])) OR CHARINDEX(NCHAR(9),[License #])>0 THEN 1 END) AS [License #],
 COUNT_BIG(CASE WHEN DATALENGTH([Facility Type])<>DATALENGTH(TRIM([Facility Type])) OR CHARINDEX(NCHAR(9),[Facility Type])>0 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN DATALENGTH([Risk])<>DATALENGTH(TRIM([Risk])) OR CHARINDEX(NCHAR(9),[Risk])>0 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN DATALENGTH([Address])<>DATALENGTH(TRIM([Address])) OR CHARINDEX(NCHAR(9),[Address])>0 THEN 1 END) AS [Address],
 COUNT_BIG(CASE WHEN DATALENGTH([City])<>DATALENGTH(TRIM([City])) OR CHARINDEX(NCHAR(9),[City])>0 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN DATALENGTH([State])<>DATALENGTH(TRIM([State])) OR CHARINDEX(NCHAR(9),[State])>0 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN DATALENGTH([Zip])<>DATALENGTH(TRIM([Zip])) OR CHARINDEX(NCHAR(9),[Zip])>0 THEN 1 END) AS [Zip],
 COUNT_BIG(CASE WHEN DATALENGTH([Inspection Date])<>DATALENGTH(TRIM([Inspection Date])) OR CHARINDEX(NCHAR(9),[Inspection Date])>0 THEN 1 END) AS [Inspection Date],
 COUNT_BIG(CASE WHEN DATALENGTH([Inspection Type])<>DATALENGTH(TRIM([Inspection Type])) OR CHARINDEX(NCHAR(9),[Inspection Type])>0 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN DATALENGTH([Results])<>DATALENGTH(TRIM([Results])) OR CHARINDEX(NCHAR(9),[Results])>0 THEN 1 END) AS [Results],
 COUNT_BIG(CASE WHEN DATALENGTH([Violations])<>DATALENGTH(TRIM([Violations])) OR CHARINDEX(NCHAR(9),[Violations])>0 THEN 1 END) AS [Violations],
 COUNT_BIG(CASE WHEN DATALENGTH([Latitude])<>DATALENGTH(TRIM([Latitude])) OR CHARINDEX(NCHAR(9),[Latitude])>0 THEN 1 END) AS [Latitude],
 COUNT_BIG(CASE WHEN DATALENGTH([Longitude])<>DATALENGTH(TRIM([Longitude])) OR CHARINDEX(NCHAR(9),[Longitude])>0 THEN 1 END) AS [Longitude],
 COUNT_BIG(CASE WHEN DATALENGTH([Location])<>DATALENGTH(TRIM([Location])) OR CHARINDEX(NCHAR(9),[Location])>0 THEN 1 END) AS [Location]
FROM dbo.food_inspections_clean;

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: Spaces at edges and tabs normalized; line breaks and Unicode preserved. Expected rows removed: 0; retained: 123673.
GO

-- ============================================================
-- SECTION 2B: Collapse repeated horizontal spaces
-- A6: 44155 Violations and 1569 DBA Name repeated-space flags.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40) THROW 50012, 'Run text stages before conversion.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

DROP TABLE IF EXISTS #before;
SELECT [Inspection ID], [DBA Name], [AKA Name], [License #], [Facility Type], [Risk], [Address], [City], [State], [Zip], [Inspection Date], [Inspection Type], [Results], [Violations], [Latitude], [Longitude], [Location] INTO #before FROM dbo.food_inspections_clean;

PRINT 'Repeated-space flags before cleaning';

SELECT COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[DBA Name] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [DBA Name],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[AKA Name] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [AKA Name],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[License #] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [License #],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Facility Type] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Risk] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Address] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Address],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[City] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[State] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Zip] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Zip],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Inspection Date] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Inspection Date],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Inspection Type] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Results] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Results],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Violations] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Violations],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Latitude] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Latitude],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Longitude] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Longitude],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Location] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Location]
FROM dbo.food_inspections_clean;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[DBA Name] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [DBA Name]=REPLACE([DBA Name] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[DBA Name] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[AKA Name] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [AKA Name]=REPLACE([AKA Name] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[AKA Name] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[License #] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [License #]=REPLACE([License #] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[License #] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Facility Type] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Facility Type]=REPLACE([Facility Type] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Facility Type] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Risk] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Risk]=REPLACE([Risk] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Risk] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Address] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Address]=REPLACE([Address] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Address] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[City] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [City]=REPLACE([City] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[City] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[State] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [State]=REPLACE([State] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[State] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Zip] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Zip]=REPLACE([Zip] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Zip] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Inspection Date] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Inspection Date]=REPLACE([Inspection Date] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Inspection Date] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Inspection Type] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Inspection Type]=REPLACE([Inspection Type] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Inspection Type] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Results] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Results]=REPLACE([Results] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Results] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Violations] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Violations]=REPLACE([Violations] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Violations] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Latitude] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Latitude]=REPLACE([Latitude] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Latitude] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Longitude] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Longitude]=REPLACE([Longitude] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Longitude] COLLATE Latin1_General_100_BIN2)>0;

WHILE EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE CHARINDEX(N'  ',[Location] COLLATE Latin1_General_100_BIN2)>0)
    UPDATE dbo.food_inspections_clean SET [Location]=REPLACE([Location] COLLATE Latin1_General_100_BIN2,N'  ',N' ') WHERE CHARINDEX(N'  ',[Location] COLLATE Latin1_General_100_BIN2)>0;

DROP TABLE IF EXISTS #changes;
SELECT b.[Inspection ID], v.attribute, v.old_value, v.new_value
INTO #changes
FROM #before b JOIN dbo.food_inspections_clean w ON b.[Inspection ID]=w.[Inspection ID]
CROSS APPLY (VALUES
(N'DBA Name', b.[DBA Name], w.[DBA Name]),
(N'AKA Name', b.[AKA Name], w.[AKA Name]),
(N'License #', b.[License #], w.[License #]),
(N'Facility Type', b.[Facility Type], w.[Facility Type]),
(N'Risk', b.[Risk], w.[Risk]),
(N'Address', b.[Address], w.[Address]),
(N'City', b.[City], w.[City]),
(N'State', b.[State], w.[State]),
(N'Zip', b.[Zip], w.[Zip]),
(N'Inspection Date', b.[Inspection Date], w.[Inspection Date]),
(N'Inspection Type', b.[Inspection Type], w.[Inspection Type]),
(N'Results', b.[Results], w.[Results]),
(N'Violations', b.[Violations], w.[Violations]),
(N'Latitude', b.[Latitude], w.[Latitude]),
(N'Longitude', b.[Longitude], w.[Longitude]),
(N'Location', b.[Location], w.[Location])
) v(attribute,old_value,new_value)
WHERE (v.old_value IS NULL AND v.new_value IS NOT NULL)
   OR (v.old_value IS NOT NULL AND v.new_value IS NULL)
   OR DATALENGTH(v.old_value)<>DATALENGTH(v.new_value)
   OR v.old_value COLLATE Latin1_General_100_BIN2<>v.new_value COLLATE Latin1_General_100_BIN2;
SELECT a.attribute, COUNT_BIG(c.attribute) AS rows_changed
FROM (VALUES (N'DBA Name'),(N'AKA Name'),(N'License #'),(N'Facility Type'),(N'Risk'),(N'Address'),(N'City'),(N'State'),(N'Zip'),(N'Inspection Date'),(N'Inspection Type'),(N'Results'),(N'Violations'),(N'Latitude'),(N'Longitude'),(N'Location')) a(attribute)
LEFT JOIN #changes c ON a.attribute=c.attribute GROUP BY a.attribute ORDER BY a.attribute;
SELECT COUNT(DISTINCT [Inspection ID]) AS distinct_rows_changed,
 (SELECT COUNT_BIG(*) FROM #before)-(SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_removed,
 (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_retained FROM #changes;
;WITH examples AS (
 SELECT *, ROW_NUMBER() OVER(PARTITION BY attribute ORDER BY [Inspection ID]) AS rn FROM #changes
)
SELECT [Inspection ID], attribute, LEFT(old_value,350) AS before_excerpt,
 LEFT(new_value,350) AS after_excerpt, DATALENGTH(old_value) AS before_bytes,
 DATALENGTH(new_value) AS after_bytes FROM examples WHERE rn<=3 ORDER BY attribute,rn;
DROP TABLE #changes;
DROP TABLE #before;

PRINT 'Remaining repeated-space flags';

SELECT COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[DBA Name] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [DBA Name],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[AKA Name] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [AKA Name],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[License #] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [License #],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Facility Type] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Risk] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Address] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Address],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[City] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[State] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Zip] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Zip],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Inspection Date] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Inspection Date],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Inspection Type] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Results] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Results],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Violations] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Violations],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Latitude] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Latitude],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Longitude] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Longitude],
 COUNT_BIG(CASE WHEN CHARINDEX(N'  ',[Location] COLLATE Latin1_General_100_BIN2)>0 THEN 1 END) AS [Location]
FROM dbo.food_inspections_clean;

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: repeated ASCII spaces collapsed; 0 rows removed; 123673 retained.
GO

-- ============================================================
-- SECTION 3: Review control characters
-- A6: five Violations records flagged; preserve legitimate Unicode and punctuation.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

DROP TABLE IF EXISTS #control_review;
SELECT w.[Inspection ID], n.value AS position, u.codepoint,
 SUBSTRING(w.[Violations] COLLATE Latin1_General_100_BIN2, CASE WHEN n.value>35 THEN n.value-35 ELSE 1 END,71) AS context_text
INTO #control_review
FROM dbo.food_inspections_clean w
CROSS APPLY GENERATE_SERIES(1,CONVERT(int,COALESCE(DATALENGTH(w.[Violations]),0)/2),1) n
CROSS APPLY (VALUES(UNICODE(SUBSTRING(w.[Violations] COLLATE Latin1_General_100_BIN2,n.value,1)))) u(codepoint)
WHERE u.codepoint BETWEEN 0 AND 31 AND u.codepoint NOT IN (9,10,13);
SELECT * FROM #control_review ORDER BY [Inspection ID],position;
SELECT COUNT(DISTINCT [Inspection ID]) AS control_records_pending_review, COUNT_BIG(*) AS control_occurrences FROM #control_review;
SELECT COUNT_BIG(*) AS rows_retained, 0 AS rows_changed, 0 AS rows_removed FROM dbo.food_inspections_clean;
DROP TABLE #control_review;

GO

-- ========================================================
-- SECTION 3B: Clean confirmed unwanted control characters
-- ========================================================
-- Section 3 identified five records containing U+0002.
-- Replace this non-printable character with a regular space.
-- No inspection records will be removed.

USE [ChicagoFoodInspections];
GO

-- Before cleaning
SELECT [Inspection ID],
       REPLACE([Violations], NCHAR(2), N'[U+0002]')
           AS before_cleaning
FROM dbo.food_inspections_clean
WHERE CHARINDEX(NCHAR(2), [Violations]) > 0;

-- Replace the unwanted control character
UPDATE dbo.food_inspections_clean
SET [Violations] = REPLACE([Violations], NCHAR(2), N' ')
WHERE CHARINDEX(NCHAR(2), [Violations]) > 0;

SELECT @@ROWCOUNT AS rows_changed;

-- Validate remaining control characters of this type
SELECT COUNT_BIG(*) AS remaining_flagged_records
FROM dbo.food_inspections_clean
WHERE CHARINDEX(NCHAR(2), [Violations]) > 0;

-- Validate retained records
SELECT COUNT_BIG(*) AS rows_retained,
       0 AS rows_removed
FROM dbo.food_inspections_clean;
-- Conclusion:
-- Expected records modified: 5
-- Expected records removed: 0
-- Expected records retained: 123673
GO

-- ============================================================
-- SECTION 4: Categorical capitalization
-- A7: 21 Facility Type variant groups; no semantic merging.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40)
    THROW 50012, 'Text stages must precede type conversion; reset using 0B if needed.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

DROP TABLE IF EXISTS #before;
SELECT [Inspection ID], [Facility Type], [Risk], [City], [State], [Inspection Type], [Results] INTO #before FROM dbo.food_inspections_clean;

PRINT 'Affected records before cleaning (per attribute)';

SELECT COUNT_BIG(CASE WHEN ([Facility Type] IS NOT NULL AND (UPPER([Facility Type])) IS NULL) OR DATALENGTH([Facility Type])<>DATALENGTH(UPPER([Facility Type])) OR [Facility Type] COLLATE Latin1_General_100_BIN2<>(UPPER([Facility Type])) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN ([Risk] IS NOT NULL AND (UPPER([Risk])) IS NULL) OR DATALENGTH([Risk])<>DATALENGTH(UPPER([Risk])) OR [Risk] COLLATE Latin1_General_100_BIN2<>(UPPER([Risk])) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN ([City] IS NOT NULL AND (UPPER([City])) IS NULL) OR DATALENGTH([City])<>DATALENGTH(UPPER([City])) OR [City] COLLATE Latin1_General_100_BIN2<>(UPPER([City])) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN ([State] IS NOT NULL AND (UPPER([State])) IS NULL) OR DATALENGTH([State])<>DATALENGTH(UPPER([State])) OR [State] COLLATE Latin1_General_100_BIN2<>(UPPER([State])) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN ([Inspection Type] IS NOT NULL AND (UPPER([Inspection Type])) IS NULL) OR DATALENGTH([Inspection Type])<>DATALENGTH(UPPER([Inspection Type])) OR [Inspection Type] COLLATE Latin1_General_100_BIN2<>(UPPER([Inspection Type])) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN ([Results] IS NOT NULL AND (UPPER([Results])) IS NULL) OR DATALENGTH([Results])<>DATALENGTH(UPPER([Results])) OR [Results] COLLATE Latin1_General_100_BIN2<>(UPPER([Results])) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Results]
FROM dbo.food_inspections_clean;

UPDATE dbo.food_inspections_clean SET
 [Facility Type] = UPPER([Facility Type]),
 [Risk] = UPPER([Risk]),
 [City] = UPPER([City]),
 [State] = UPPER([State]),
 [Inspection Type] = UPPER([Inspection Type]),
 [Results] = UPPER([Results]);

DROP TABLE IF EXISTS #changes;
SELECT b.[Inspection ID], v.attribute, v.old_value, v.new_value
INTO #changes
FROM #before b JOIN dbo.food_inspections_clean w ON b.[Inspection ID]=w.[Inspection ID]
CROSS APPLY (VALUES
(N'Facility Type', b.[Facility Type], w.[Facility Type]),
(N'Risk', b.[Risk], w.[Risk]),
(N'City', b.[City], w.[City]),
(N'State', b.[State], w.[State]),
(N'Inspection Type', b.[Inspection Type], w.[Inspection Type]),
(N'Results', b.[Results], w.[Results])
) v(attribute,old_value,new_value)
WHERE (v.old_value IS NULL AND v.new_value IS NOT NULL)
   OR (v.old_value IS NOT NULL AND v.new_value IS NULL)
   OR DATALENGTH(v.old_value)<>DATALENGTH(v.new_value)
   OR v.old_value COLLATE Latin1_General_100_BIN2<>v.new_value COLLATE Latin1_General_100_BIN2;
SELECT a.attribute, COUNT_BIG(c.attribute) AS rows_changed
FROM (VALUES (N'Facility Type'),(N'Risk'),(N'City'),(N'State'),(N'Inspection Type'),(N'Results')) a(attribute)
LEFT JOIN #changes c ON a.attribute=c.attribute GROUP BY a.attribute ORDER BY a.attribute;
SELECT COUNT(DISTINCT [Inspection ID]) AS distinct_rows_changed,
 (SELECT COUNT_BIG(*) FROM #before)-(SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_removed,
 (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_retained FROM #changes;
;WITH examples AS (
 SELECT *, ROW_NUMBER() OVER(PARTITION BY attribute ORDER BY [Inspection ID]) AS rn FROM #changes
)
SELECT [Inspection ID], attribute, LEFT(old_value,350) AS before_excerpt,
 LEFT(new_value,350) AS after_excerpt, DATALENGTH(old_value) AS before_bytes,
 DATALENGTH(new_value) AS after_bytes FROM examples WHERE rn<=3 ORDER BY attribute,rn;
DROP TABLE #changes;
DROP TABLE #before;

PRINT 'Remaining flagged records (per attribute)';

SELECT COUNT_BIG(CASE WHEN [Facility Type] COLLATE Latin1_General_100_BIN2<>UPPER([Facility Type]) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Facility Type],
 COUNT_BIG(CASE WHEN [Risk] COLLATE Latin1_General_100_BIN2<>UPPER([Risk]) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Risk],
 COUNT_BIG(CASE WHEN [City] COLLATE Latin1_General_100_BIN2<>UPPER([City]) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [City],
 COUNT_BIG(CASE WHEN [State] COLLATE Latin1_General_100_BIN2<>UPPER([State]) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [State],
 COUNT_BIG(CASE WHEN [Inspection Type] COLLATE Latin1_General_100_BIN2<>UPPER([Inspection Type]) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Inspection Type],
 COUNT_BIG(CASE WHEN [Results] COLLATE Latin1_General_100_BIN2<>UPPER([Results]) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [Results]
FROM dbo.food_inspections_clean;

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: Category capitalization standardized; original labels available in raw. Expected rows removed: 0; retained: 123673.
GO

-- ============================================================
-- SECTION 4B: Explicit City spelling corrections
-- A7: Normalize Chicago records.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40)
    THROW 50012, 'Text stages must precede type conversion; reset using 0B if needed.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

DROP TABLE IF EXISTS #before;
SELECT [Inspection ID], [City] INTO #before FROM dbo.food_inspections_clean;

PRINT 'Affected records before cleaning (per attribute)';

SELECT COUNT_BIG(CASE WHEN ([City] IS NOT NULL AND (CASE WHEN [City] COLLATE Latin1_General_100_BIN2 IN (N'CCHICAGO',N'CHICAGOO',N'CHICAGOCHICAGO',N'CHICAGO.') THEN N'CHICAGO' ELSE [City] END) IS NULL) OR DATALENGTH([City])<>DATALENGTH(CASE WHEN [City] COLLATE Latin1_General_100_BIN2 IN (N'CCHICAGO',N'CHICAGOO',N'CHICAGOCHICAGO',N'CHICAGO.') THEN N'CHICAGO' ELSE [City] END) OR [City] COLLATE Latin1_General_100_BIN2<>(CASE WHEN [City] COLLATE Latin1_General_100_BIN2 IN (N'CCHICAGO',N'CHICAGOO',N'CHICAGOCHICAGO',N'CHICAGO.') THEN N'CHICAGO' ELSE [City] END) COLLATE Latin1_General_100_BIN2 THEN 1 END) AS [City]
FROM dbo.food_inspections_clean;

UPDATE dbo.food_inspections_clean SET
 [City] = CASE WHEN [City] COLLATE Latin1_General_100_BIN2 IN (N'CCHICAGO',N'CHICAGOO',N'CHICAGOCHICAGO',N'CHICAGO.') THEN N'CHICAGO' ELSE [City] END;

DROP TABLE IF EXISTS #changes;
SELECT b.[Inspection ID], v.attribute, v.old_value, v.new_value
INTO #changes
FROM #before b JOIN dbo.food_inspections_clean w ON b.[Inspection ID]=w.[Inspection ID]
CROSS APPLY (VALUES
(N'City', b.[City], w.[City])
) v(attribute,old_value,new_value)
WHERE (v.old_value IS NULL AND v.new_value IS NOT NULL)
   OR (v.old_value IS NOT NULL AND v.new_value IS NULL)
   OR DATALENGTH(v.old_value)<>DATALENGTH(v.new_value)
   OR v.old_value COLLATE Latin1_General_100_BIN2<>v.new_value COLLATE Latin1_General_100_BIN2;
SELECT a.attribute, COUNT_BIG(c.attribute) AS rows_changed
FROM (VALUES (N'City')) a(attribute)
LEFT JOIN #changes c ON a.attribute=c.attribute GROUP BY a.attribute ORDER BY a.attribute;
SELECT COUNT(DISTINCT [Inspection ID]) AS distinct_rows_changed,
 (SELECT COUNT_BIG(*) FROM #before)-(SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_removed,
 (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) AS rows_retained FROM #changes;
;WITH examples AS (
 SELECT *, ROW_NUMBER() OVER(PARTITION BY attribute ORDER BY [Inspection ID]) AS rn FROM #changes
)
SELECT [Inspection ID], attribute, LEFT(old_value,350) AS before_excerpt,
 LEFT(new_value,350) AS after_excerpt, DATALENGTH(old_value) AS before_bytes,
 DATALENGTH(new_value) AS after_bytes FROM examples WHERE rn<=3 ORDER BY attribute,rn;
DROP TABLE #changes;
DROP TABLE #before;

PRINT 'Remaining flagged records (per attribute)';

SELECT COUNT_BIG(CASE WHEN [City] COLLATE Latin1_General_100_BIN2 IN (N'CCHICAGO',N'CHICAGOO',N'CHICAGOCHICAGO',N'CHICAGO.') THEN 1 END) AS [City]
FROM dbo.food_inspections_clean;

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: Only three affected records; Expected rows removed: 0; retained: 123673.
GO

-- ============================================================
-- SECTION 5: Validate and convert types
-- A8 checked restaurant rows; Convert Inspection Date to date, Latitude and Longitude to decimal(18,12).
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40)
    THROW 50013, 'Types already converted; skip Section 5 or reset with 0B.', 1;
SET DATEFORMAT mdy;

BEGIN TRY
    BEGIN TRANSACTION;

SELECT COUNT_BIG(CASE WHEN TRY_CONVERT(date,[Inspection Date],101) IS NULL OR TRY_CONVERT(date,[Inspection Date],101) NOT BETWEEN '20190101' AND '20251231' THEN 1 END) AS invalid_dates,
 COUNT_BIG(CASE WHEN [Latitude] IS NOT NULL AND (TRY_CONVERT(decimal(18,12),[Latitude]) IS NULL OR TRY_CONVERT(decimal(18,12),[Latitude]) NOT BETWEEN -90 AND 90) THEN 1 END) AS invalid_latitudes,
 COUNT_BIG(CASE WHEN [Longitude] IS NOT NULL AND (TRY_CONVERT(decimal(18,12),[Longitude]) IS NULL OR TRY_CONVERT(decimal(18,12),[Longitude]) NOT BETWEEN -180 AND 180) THEN 1 END) AS invalid_longitudes
FROM dbo.food_inspections_clean;
IF EXISTS (SELECT 1 FROM dbo.food_inspections_clean WHERE TRY_CONVERT(date,[Inspection Date],101) IS NULL OR TRY_CONVERT(date,[Inspection Date],101) NOT BETWEEN '20190101' AND '20251231'
 OR ([Latitude] IS NOT NULL AND (TRY_CONVERT(decimal(18,12),[Latitude]) IS NULL OR TRY_CONVERT(decimal(18,12),[Latitude]) NOT BETWEEN -90 AND 90))
 OR ([Longitude] IS NOT NULL AND (TRY_CONVERT(decimal(18,12),[Longitude]) IS NULL OR TRY_CONVERT(decimal(18,12),[Longitude]) NOT BETWEEN -180 AND 180)))
 THROW 50002,'Type validation failed; review values before converting.',1;
SELECT COUNT_BIG([Inspection Date]) AS dates_to_convert, COUNT_BIG([Latitude]) AS latitudes_to_convert, COUNT_BIG([Longitude]) AS longitudes_to_convert FROM dbo.food_inspections_clean;
UPDATE dbo.food_inspections_clean SET [Inspection Date]=CONVERT(nvarchar(8),TRY_CONVERT(date,[Inspection Date],101),112);
ALTER TABLE dbo.food_inspections_clean ALTER COLUMN [Inspection Date] date NOT NULL;
ALTER TABLE dbo.food_inspections_clean ALTER COLUMN [Latitude] decimal(18,12) NULL;
ALTER TABLE dbo.food_inspections_clean ALTER COLUMN [Longitude] decimal(18,12) NULL;
SELECT name AS attribute, TYPE_NAME(system_type_id) AS data_type, precision, scale FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name IN (N'Inspection Date',N'Latitude',N'Longitude');
SELECT TOP (5) r.[Inspection ID],r.[Inspection Date] AS raw_date,c.[Inspection Date] AS clean_date,r.[Latitude] AS raw_latitude,c.[Latitude] AS clean_latitude,r.[Longitude] AS raw_longitude,c.[Longitude] AS clean_longitude FROM dbo.food_inspections_raw r JOIN dbo.food_inspections_clean c ON r.[Inspection ID]=c.[Inspection ID] ORDER BY r.[Inspection ID];
SELECT COUNT_BIG(*) AS rows_retained,0 AS rows_removed FROM dbo.food_inspections_clean;

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: 123673 dates and 123258 latitudes and longitudes are affected; identifiers remain strings; 0 rows removed.
GO

-- ============================================================
-- SECTION 6: Identity and license flag
-- A5: no confirmed duplicates. A11: 91 zero and 1 blank restaurant licenses.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.food_inspections_clean',N'license_unidentified') IS NULL
    ALTER TABLE dbo.food_inspections_clean ADD license_unidentified bit NOT NULL CONSTRAINT DF_food_inspections_clean_license DEFAULT (0);
EXEC sys.sp_executesql N'
 UPDATE dbo.food_inspections_clean SET license_unidentified=CASE WHEN [License #] IS NULL OR [License #]=N''0'' THEN 1 ELSE 0 END
 WHERE license_unidentified<>CASE WHEN [License #] IS NULL OR [License #]=N''0'' THEN 1 ELSE 0 END;
 SELECT @@ROWCOUNT AS rows_flag_changed;
 SELECT COUNT_BIG(*) AS rows_retained, 0 AS rows_removed, COUNT_BIG(CASE WHEN license_unidentified=1 THEN 1 END) AS unidentified_all,
 COUNT_BIG(CASE WHEN [Facility Type]=N''RESTAURANT'' AND license_unidentified=1 THEN 1 END) AS unidentified_restaurant FROM dbo.food_inspections_clean;
 SELECT TOP (10) [Inspection ID],[License #],[DBA Name],[Address],license_unidentified FROM dbo.food_inspections_clean WHERE license_unidentified=1 ORDER BY [Inspection ID];';

COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Conclusion: no imputation or deduplication; 0 rows removed. Expected restaurant with unidentified license number count 92.
GO

-- ============================================================
-- SECTION 7: Final reconciliation
-- Confirm counts, identities, types, and restaurant scope before Step 05.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

IF COL_LENGTH(N'dbo.food_inspections_clean',N'license_unidentified') IS NULL THROW 50014,'Run Section 6 first.',1;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND name=N'Inspection Date' AND system_type_id=40) THROW 50015,'Run Section 5 first.',1;
SELECT COUNT_BIG(*) AS cleaned_rows, COUNT(DISTINCT [Inspection ID]) AS unique_ids,
 COUNT_BIG(CASE WHEN [Facility Type]=N'RESTAURANT' THEN 1 END) AS restaurant_rows,
 COUNT_BIG(CASE WHEN [Facility Type]=N'RESTAURANT' AND license_unidentified=1 THEN 1 END) AS restaurant_unidentified,
 COUNT_BIG(CASE WHEN [Facility Type]=N'RESTAURANT' AND [Violations] IS NULL THEN 1 END) AS restaurant_blank_violations,
 MIN([Inspection Date]) AS earliest_date,MAX([Inspection Date]) AS latest_date
FROM dbo.food_inspections_clean;
SELECT COUNT_BIG(*) AS raw_ids_missing_from_clean FROM dbo.food_inspections_raw r WHERE NOT EXISTS(SELECT 1 FROM dbo.food_inspections_clean c WHERE c.[Inspection ID]=r.[Inspection ID]);
SELECT COUNT_BIG(*) AS clean_ids_missing_from_raw FROM dbo.food_inspections_clean c WHERE NOT EXISTS(SELECT 1 FROM dbo.food_inspections_raw r WHERE r.[Inspection ID]=c.[Inspection ID]);
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean WHERE [Facility Type]=N'RESTAURANT')<>86250
 THROW 50004,'Restaurant count differs from Part A.',1;
-- Conclusion: expected 123673 rows, 86250 restaurant rows, 92 unidentified restaurant licenses, 25629 blank restaurant violations. 0 rows removed.
GO

-- ============================================================
-- SECTION 8: Final before/after examples
-- Use raw table as reference; detailed validation continues in Step 06.
-- ============================================================
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.food_inspections_clean', N'U') IS NULL
    THROW 50010, 'Run Section 0B first.', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.food_inspections_clean) <> 123673
    THROW 50011, 'Unexpected clean row count; review before continuing.', 1;

SELECT TOP (10) r.[Inspection ID], N'['+r.[Address]+N']' AS raw_address,N'['+c.[Address]+N']' AS clean_address, DATALENGTH(r.[Address]) AS raw_bytes,DATALENGTH(c.[Address]) AS clean_bytes
FROM dbo.food_inspections_raw r JOIN dbo.food_inspections_clean c ON r.[Inspection ID]=c.[Inspection ID]
WHERE DATALENGTH(r.[Address])<>DATALENGTH(c.[Address]) ORDER BY r.[Inspection ID];
SELECT TOP (10) r.[Inspection ID],r.[City] AS raw_city,c.[City] AS clean_city FROM dbo.food_inspections_raw r JOIN dbo.food_inspections_clean c ON r.[Inspection ID]=c.[Inspection ID] WHERE r.[City] COLLATE Latin1_General_100_BIN2<>c.[City] COLLATE Latin1_General_100_BIN2 ORDER BY r.[Inspection ID];
SELECT TOP (10) r.[Inspection ID],r.[DBA Name] AS raw_name,c.[DBA Name] AS clean_name FROM dbo.food_inspections_raw r JOIN dbo.food_inspections_clean c ON r.[Inspection ID]=c.[Inspection ID] WHERE DATALENGTH(r.[DBA Name])<>DATALENGTH(c.[DBA Name]) ORDER BY r.[Inspection ID];
SELECT TOP (10) r.[Inspection ID],LEFT(r.[Violations],350) AS raw_excerpt,LEFT(c.[Violations],350) AS clean_excerpt,DATALENGTH(r.[Violations]) AS raw_bytes,DATALENGTH(c.[Violations]) AS clean_bytes FROM dbo.food_inspections_raw r JOIN dbo.food_inspections_clean c ON r.[Inspection ID]=c.[Inspection ID] WHERE DATALENGTH(r.[Violations])<>DATALENGTH(c.[Violations]) ORDER BY r.[Inspection ID];
SELECT COUNT_BIG(*) AS rows_retained,0 AS rows_removed FROM dbo.food_inspections_clean;
-- Conclusion: review examples; 0 rows removed.

GO

-- Script completion message
PRINT '========================================';
PRINT 'Script execution finished.';
PRINT '========================================';
GO
