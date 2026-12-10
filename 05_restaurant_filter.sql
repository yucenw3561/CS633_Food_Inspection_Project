/*
05_restaurant_filter.sql
Run after 04_preprocess.sql. Please wait until the script completes before proceeding.

Filters the cleaned dataset to include only restaurant inspections, establishing the target population for the data mining 
analysis.
Objective: create dbo.restaurant_inspections_clean from dbo.food_inspections_clean.
*/

-- SECTION 0: Validate source.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
IF OBJECT_ID(N'dbo.food_inspections_clean',N'U') IS NULL
    THROW 50100, 'Complete Step 04 first.', 1;
SELECT COUNT_BIG(*) AS source_rows, COUNT(DISTINCT [Inspection ID]) AS unique_ids,
       COUNT_BIG(CASE WHEN [Facility Type]=N'RESTAURANT' THEN 1 END) AS restaurant_rows,
       MIN([Inspection Date]) AS earliest_date, MAX([Inspection Date]) AS latest_date
FROM dbo.food_inspections_clean;
SELECT name AS attribute, TYPE_NAME(user_type_id) AS data_type, max_length, precision, scale, is_nullable
FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') ORDER BY column_id;
-- Conclusion: validate 123673 unique source IDs, 86250 restaurant rows and 18 attributes.
-- Records removed: 0; source retained: 123673 expected.
GO

-- SECTION 1: Review facility type distribution.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SELECT [Facility Type], COUNT_BIG(*) AS inspections,
       CASE WHEN [Facility Type]=N'RESTAURANT' THEN N'Retain'
            WHEN [Facility Type] IS NULL THEN N'Exclude: missing classification'
            ELSE N'Exclude: outside research scope' END AS decision
FROM dbo.food_inspections_clean
GROUP BY [Facility Type]
ORDER BY inspections DESC;
-- Conclusion: identify the research population before filtering; no changes or deletions.
GO

-- SECTION 2: Reset the restaurant-only table.
-- Reason: research questions concern restaurants, not all food establishments.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    IF OBJECT_ID(N'dbo.food_inspections_clean',N'U') IS NULL
        THROW 50100, 'Complete Step 04 first.', 1;
    IF COL_LENGTH(N'dbo.food_inspections_clean',N'license_unidentified') IS NULL
        THROW 50101, 'Missing license flag; complete Step 04 Section 6.', 1;
    IF (SELECT COUNT(*) FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean'))<>18
        THROW 50102, 'Expected 18 cleaned attributes.', 1;
    IF (SELECT COUNT(*) FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.food_inspections_clean') AND ((name=N'Inspection Date' AND system_type_id=40) OR (name IN (N'Latitude',N'Longitude') AND system_type_id IN (106,108) AND precision=18 AND scale=12)))<>3
        THROW 50103, 'Complete Step 04 data type conversion first.', 1;
    DECLARE @source bigint, @expected bigint, @retained bigint;
    SELECT @source=COUNT_BIG(*), @expected=COUNT_BIG(CASE WHEN [Facility Type]=N'RESTAURANT' THEN 1 END)
    FROM dbo.food_inspections_clean WITH (TABLOCK,HOLDLOCK);
    IF @source<>123673 OR @expected<>86250
        THROW 50104, 'Source or restaurant count differs from Part A; investigate before filtering.', 1;
    IF (SELECT COUNT(DISTINCT [Inspection ID]) FROM dbo.food_inspections_clean)<>@source
       OR EXISTS(SELECT 1 FROM dbo.food_inspections_clean WHERE [Inspection ID] IS NULL OR TRIM([Inspection ID])=N'')
        THROW 50105, 'Source inspection identity validation failed.', 1;
    IF EXISTS(SELECT 1 FROM dbo.food_inspections_clean WHERE [Inspection Date] IS NULL OR [Inspection Date] NOT BETWEEN '20190101' AND '20251231')
        THROW 50106, 'Source date validation failed.', 1;

    DROP TABLE IF EXISTS dbo.restaurant_inspections_clean;
    SELECT * INTO dbo.restaurant_inspections_clean
    FROM dbo.food_inspections_clean WHERE [Facility Type]=N'RESTAURANT';
    -- SELECT INTO copies values and data types, not primary key constraints.
    ALTER TABLE dbo.restaurant_inspections_clean ALTER COLUMN [Inspection ID] nvarchar(50) NOT NULL;
    ALTER TABLE dbo.restaurant_inspections_clean ADD CONSTRAINT PK_restaurant_inspections_clean PRIMARY KEY ([Inspection ID]);
    SELECT @retained=COUNT_BIG(*) FROM dbo.restaurant_inspections_clean;
    IF @retained<>@expected OR EXISTS(SELECT 1 FROM dbo.restaurant_inspections_clean WHERE [Facility Type] IS NULL OR [Facility Type]<>N'RESTAURANT')
        THROW 50107, 'Target population validation failed.', 1;
    COMMIT TRANSACTION;
    SELECT @source AS source_rows, @retained AS rows_retained,
           @source-@retained AS rows_excluded_from_target,
           CAST(100.0*@retained/NULLIF(@source,0) AS decimal(6,2)) AS retained_pct,
           0 AS source_rows_deleted;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
-- Conclusion: expected 86250 retained, 37423 excluded from the new table only.
GO

-- SECTION 3: Exclusion summary.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SELECT CASE WHEN [Facility Type] IS NULL THEN N'Missing facility classification'
            ELSE N'Non-restaurant facility' END AS exclusion_reason,
       COUNT_BIG(*) AS rows_excluded
FROM dbo.food_inspections_clean
WHERE [Facility Type] IS NULL OR [Facility Type]<>N'RESTAURANT'
GROUP BY CASE WHEN [Facility Type] IS NULL THEN N'Missing facility classification' ELSE N'Non-restaurant facility' END;
SELECT [Facility Type],COUNT_BIG(*) AS rows_excluded
FROM dbo.food_inspections_clean
WHERE [Facility Type] IS NULL OR [Facility Type]<>N'RESTAURANT'
GROUP BY [Facility Type] ORDER BY rows_excluded DESC;
-- Conclusion: expected total exclusions 37423; each exclusion is due to research scope.
GO

-- SECTION 4: Validate target population (read only).
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
IF OBJECT_ID(N'dbo.restaurant_inspections_clean',N'U') IS NULL
    THROW 50108, 'Run Section 2 first.', 1;
SELECT COUNT_BIG(*) AS restaurant_rows,
       COUNT(DISTINCT [Inspection ID]) AS unique_ids,
       COUNT_BIG(CASE WHEN [Inspection ID] IS NULL OR TRIM([Inspection ID])=N'' THEN 1 END) AS blank_ids,
       COUNT_BIG(CASE WHEN [Facility Type] IS NULL THEN 1 END) AS missing_facility_type,
       COUNT_BIG(CASE WHEN [Facility Type]<>N'RESTAURANT' THEN 1 END) AS non_restaurant_rows,
       COUNT_BIG(CASE WHEN license_unidentified=1 THEN 1 END) AS unidentified_licenses,
       COUNT(DISTINCT CASE WHEN license_unidentified=0 THEN [License #] END) AS distinct_identified_licenses,
       COUNT_BIG(CASE WHEN [Violations] IS NULL THEN 1 END) AS blank_violations,
       MIN([Inspection Date]) AS earliest_date,MAX([Inspection Date]) AS latest_date
FROM dbo.restaurant_inspections_clean;
SELECT COUNT(*) AS target_columns FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.restaurant_inspections_clean');
SELECT COUNT_BIG(*) AS eligible_source_ids_missing_from_target
FROM dbo.food_inspections_clean s WHERE s.[Facility Type]=N'RESTAURANT'
AND NOT EXISTS(SELECT 1 FROM dbo.restaurant_inspections_clean t WHERE t.[Inspection ID]=s.[Inspection ID]);
SELECT COUNT_BIG(*) AS unexpected_target_ids
FROM dbo.restaurant_inspections_clean t WHERE NOT EXISTS(SELECT 1 FROM dbo.food_inspections_clean s WHERE s.[Inspection ID]=t.[Inspection ID] AND s.[Facility Type]=N'RESTAURANT');
-- Compare all copied attributes (both directions); no values should change in Step 05.
SELECT COUNT_BIG(*) AS source_rows_not_matching_target FROM (
 SELECT * FROM dbo.food_inspections_clean WHERE [Facility Type]=N'RESTAURANT'
 EXCEPT SELECT * FROM dbo.restaurant_inspections_clean
) d;
SELECT COUNT_BIG(*) AS target_rows_not_matching_source FROM (
 SELECT * FROM dbo.restaurant_inspections_clean
 EXCEPT SELECT * FROM dbo.food_inspections_clean WHERE [Facility Type]=N'RESTAURANT'
) d;
-- Conclusion: expected 86250 rows/unique IDs, 92 unidentified licenses,
-- 16521 identified licenses, 25629 NULL violations.
GO

-- SECTION 5: Manual examples.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SELECT TOP (10) [Inspection ID],[DBA Name],[Facility Type],[Inspection Date],[Inspection Type],[Results],N'Retained' AS decision
FROM dbo.restaurant_inspections_clean ORDER BY [Inspection ID];
SELECT TOP (10) [Inspection ID],[DBA Name],[Facility Type],[Inspection Date],[Results],N'Excluded: outside scope' AS decision
FROM dbo.food_inspections_clean WHERE [Facility Type]<>N'RESTAURANT' ORDER BY [Inspection ID];
SELECT TOP (10) [Inspection ID],[DBA Name],[Facility Type],[Inspection Date],N'Excluded: missing classification' AS decision
FROM dbo.food_inspections_clean WHERE [Facility Type] IS NULL ORDER BY [Inspection ID];
SELECT TOP (10) [Inspection ID],[DBA Name],[License #],license_unidentified,[Results]
FROM dbo.restaurant_inspections_clean WHERE license_unidentified=1 ORDER BY [Inspection ID];
-- Conclusion: verify examples of inclusion and exclusion; unidentified licenses remain.
-- Step 06 will perform comprehensive validation. No further records removed.
GO


-- Script completion message
PRINT '========================================';
PRINT 'Script execution finished.';
PRINT '========================================';
GO