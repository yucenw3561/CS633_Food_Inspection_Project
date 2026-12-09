-- 02_create_staging.sql 
-- Run after 01_profile.ipynb
-- Creates the SQL Server database and staging table to store the original inspection records before preprocessing.
USE [master];
GO
IF DB_ID(N'ChicagoFoodInspections') IS NULL
    EXEC(N'CREATE DATABASE [ChicagoFoodInspections]');
GO
USE [ChicagoFoodInspections];
GO
IF OBJECT_ID(N'dbo.food_inspections_raw', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.food_inspections_raw (
        [Inspection ID]   NVARCHAR(MAX) NULL,
        [DBA Name]        NVARCHAR(MAX) NULL,
        [AKA Name]        NVARCHAR(MAX) NULL,
        [License #]       NVARCHAR(MAX) NULL,
        [Facility Type]   NVARCHAR(MAX) NULL,
        [Risk]            NVARCHAR(MAX) NULL,
        [Address]         NVARCHAR(MAX) NULL,
        [City]            NVARCHAR(MAX) NULL,
        [State]           NVARCHAR(MAX) NULL,
        [Zip]             NVARCHAR(MAX) NULL,
        [Inspection Date] NVARCHAR(MAX) NULL,
        [Inspection Type] NVARCHAR(MAX) NULL,
        [Results]         NVARCHAR(MAX) NULL,
        [Violations]      NVARCHAR(MAX) NULL,
        [Latitude]        NVARCHAR(MAX) NULL,
        [Longitude]       NVARCHAR(MAX) NULL,
        [Location]        NVARCHAR(MAX) NULL
    );
END;
GO
-- Run the following checks again after importing the CSV.
SELECT COUNT_BIG(*) AS raw_rows FROM dbo.food_inspections_raw;
SELECT COUNT(*) AS raw_columns FROM sys.columns
WHERE object_id = OBJECT_ID(N'dbo.food_inspections_raw');

SELECT COUNT_BIG(*) AS restaurant_rows
FROM dbo.food_inspections_raw
WHERE UPPER(LTRIM(RTRIM([Facility Type]))) = N'RESTAURANT';

SELECT MIN(TRY_CONVERT(DATE,[Inspection Date],101)) AS first_date,
       MAX(TRY_CONVERT(DATE,[Inspection Date],101)) AS last_date,
       COUNT_BIG(CASE WHEN TRY_CONVERT(DATE,[Inspection Date],101) IS NULL THEN 1 END) AS unparsed_dates
FROM dbo.food_inspections_raw;

SELECT COUNT_BIG(*) AS blank_inspection_ids
FROM dbo.food_inspections_raw
WHERE [Inspection ID] IS NULL OR LEN(LTRIM(RTRIM([Inspection ID]))) = 0;

SELECT COUNT_BIG(*) AS repeated_inspection_id_groups
FROM (SELECT LTRIM(RTRIM([Inspection ID])) AS inspection_id
      FROM dbo.food_inspections_raw
      GROUP BY LTRIM(RTRIM([Inspection ID])) HAVING COUNT_BIG(*) > 1) AS d;

SELECT TOP (10) [Inspection ID], [DBA Name], [License #], [Facility Type],
       [Inspection Date], [Results],
       LEFT([Violations], 180) AS violation_excerpt
FROM dbo.food_inspections_raw
ORDER BY TRY_CONVERT(BIGINT,[Inspection ID]) DESC;