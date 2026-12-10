/* 
07_create_star_schema.sql
Run after 06_extract_violations.sql. Please wait until the script completes before proceeding.

Creates and validates a star schema consisting of an inspection fact table and supporting dimension tables to facilitate 
multidimensional analysis and data mining.
   
Create five new tables; reuse restaurant_violations by Inspection ID. Source tables remain unchanged.
Restaurant identity is provisional: one row per valid license, latest inspection supplies descriptive fields. 
Unknown licenses get NULL restaurant keys. 
*/

-- SECTION 0: Source validation.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SELECT COUNT_BIG(*) AS inspections,
 COUNT(DISTINCT [Inspection ID]) AS unique_inspections,
 COUNT_BIG(CASE WHEN license_unidentified=1 THEN 1 END) AS unidentified_licenses,
 COUNT(DISTINCT CASE WHEN license_unidentified=0 THEN [License #] END) AS identified_licenses,
 COUNT_BIG(CASE WHEN [Violations] IS NULL THEN 1 END) AS missing_violation_text
FROM dbo.restaurant_inspections_clean;
SELECT COUNT_BIG(*) AS violation_occurrences,
 COUNT(DISTINCT [Inspection ID]) AS represented_inspections,
 COUNT(DISTINCT violation_code) AS distinct_codes
FROM dbo.restaurant_violations;
-- Expected: 86250 inspections, 92 unidentified, 16521 licenses,
-- 25629 missing texts, 319513 occurrences, 60621 represented.
-- Records removed: 0.
GO

-- SECTION 1: Build dimensions and fact.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF (SELECT COUNT_BIG(*) FROM dbo.restaurant_inspections_clean)<>86250
 OR (SELECT COUNT_BIG(*) FROM dbo.restaurant_violations)<>319513
 THROW 50300, 'Unexpected source counts. Check Steps 05 and 06.', 1;
IF EXISTS (SELECT 1 FROM dbo.restaurant_inspections_clean
 WHERE [Facility Type] IS NULL OR [Facility Type]<>N'RESTAURANT'
 OR [Inspection Date] IS NULL OR [Inspection Date]<'20190101' OR [Inspection Date]>'20251231'
 OR license_unidentified IS NULL
 OR (license_unidentified=0 AND ([License #] IS NULL OR TRIM([License #]) IN (N'',N'0'))))
 THROW 50301, 'Invalid source classification, date or license flag.', 1;
-- Guard against truncation of indexed dimension labels.
IF EXISTS (SELECT 1 FROM dbo.restaurant_inspections_clean
 WHERE DATALENGTH([License #])>100 OR DATALENGTH([Inspection Type])>510 OR DATALENGTH([Results])>510)
 THROW 50302, 'Dimension label exceeds proposed column length.', 1;
BEGIN TRY
 BEGIN TRANSACTION;
 -- Reset derived tables only; drop dependent fact first.
 DROP TABLE IF EXISTS dbo.fact_inspection;
 DROP TABLE IF EXISTS dbo.dim_date;
 DROP TABLE IF EXISTS dbo.dim_restaurant;
 DROP TABLE IF EXISTS dbo.dim_inspection_type;
 DROP TABLE IF EXISTS dbo.dim_result;

 -- 1A. Date dimension: every calendar day, including days without inspections.
 CREATE TABLE dbo.dim_date (date_key date NOT NULL PRIMARY KEY,
   [year] int NOT NULL,[month] int NOT NULL,[quarter] int NOT NULL);
 INSERT dbo.dim_date
 SELECT d.dt,YEAR(d.dt),MONTH(d.dt),DATEPART(quarter,d.dt)
 FROM GENERATE_SERIES(0,DATEDIFF(day,'20190101','20251231'),1) n
 CROSS APPLY (VALUES(DATEADD(day,n.value,CONVERT(date,'20190101')))) d(dt);
 -- Expected 2557 calendar dates. Inspection records removed: 0.

 -- 1B. Restaurant dimension: latest name/address per identified license.
 CREATE TABLE dbo.dim_restaurant (
   restaurant_key int IDENTITY(1,1) NOT NULL PRIMARY KEY,
   license_number nvarchar(50) NOT NULL UNIQUE,
   dba_name nvarchar(max) NULL,aka_name nvarchar(max) NULL,
   [address] nvarchar(max) NULL,city nvarchar(max) NULL,
   [state] nvarchar(max) NULL,zip nvarchar(max) NULL);
 ;WITH ranked AS (
   SELECT *,ROW_NUMBER() OVER (PARTITION BY CONVERT(nvarchar(50),[License #])
     ORDER BY [Inspection Date] DESC,[Inspection ID] DESC) AS rn
   FROM dbo.restaurant_inspections_clean WHERE license_unidentified=0
 )
 INSERT dbo.dim_restaurant (license_number,dba_name,aka_name,[address],city,[state],zip)
 SELECT [License #],[DBA Name],[AKA Name],[Address],[City],[State],[Zip]
 FROM ranked WHERE rn=1;
 -- Expected 16521 identified licenses. Unknown inspections remain in fact.

 -- 1C. Categorical dimensions: preserve existing cleaned labels.
 CREATE TABLE dbo.dim_inspection_type (
   inspection_type_key int IDENTITY(1,1) NOT NULL PRIMARY KEY,
   inspection_type nvarchar(255) NOT NULL UNIQUE);
 INSERT dbo.dim_inspection_type (inspection_type)
 SELECT DISTINCT CONVERT(nvarchar(255),[Inspection Type])
 FROM dbo.restaurant_inspections_clean WHERE [Inspection Type] IS NOT NULL;
 CREATE TABLE dbo.dim_result (
   result_key int IDENTITY(1,1) NOT NULL PRIMARY KEY,
   result_label nvarchar(255) NOT NULL UNIQUE);
 INSERT dbo.dim_result (result_label)
 SELECT DISTINCT CONVERT(nvarchar(255),[Results])
 FROM dbo.restaurant_inspections_clean WHERE [Results] IS NOT NULL;
 -- No new category mapping or inspection exclusions.

 -- 1D. Fact: one row per inspection. Aggregate detail before joining.
 -- Missing violation counts stay NULL, not zero. Failure indicator is
 -- NULL for outcomes other than Fail, Pass, Pass w/ Conditions.
 CREATE TABLE dbo.fact_inspection (
   [Inspection ID] nvarchar(50) NOT NULL PRIMARY KEY,
   date_key date NOT NULL REFERENCES dbo.dim_date(date_key),
   restaurant_key int NULL REFERENCES dbo.dim_restaurant(restaurant_key),
   inspection_type_key int NULL REFERENCES dbo.dim_inspection_type(inspection_type_key),
   result_key int NULL REFERENCES dbo.dim_result(result_key),
   risk_level nvarchar(max) NULL,license_unidentified bit NOT NULL,
   inspection_count int NOT NULL,violation_count int NULL,
   distinct_violation_count int NULL,failure_indicator bit NULL);
 ;WITH vc AS (
   SELECT [Inspection ID],COUNT(*) AS occurrences,COUNT(DISTINCT violation_code) AS distinct_codes
   FROM dbo.restaurant_violations GROUP BY [Inspection ID]
 )
 INSERT dbo.fact_inspection ([Inspection ID],date_key,restaurant_key,inspection_type_key,
   result_key,risk_level,license_unidentified,inspection_count,violation_count,
   distinct_violation_count,failure_indicator)
 SELECT r.[Inspection ID],r.[Inspection Date],dr.restaurant_key,t.inspection_type_key,
   s.result_key,r.[Risk],r.license_unidentified,1,v.occurrences,v.distinct_codes,
   CASE WHEN UPPER(r.[Results])=N'FAIL' THEN 1
        WHEN UPPER(r.[Results]) IN (N'PASS',N'PASS W/ CONDITIONS') THEN 0 END
 FROM dbo.restaurant_inspections_clean r
 LEFT JOIN dbo.dim_restaurant dr ON r.license_unidentified=0
   AND CONVERT(nvarchar(50),r.[License #])=dr.license_number
 LEFT JOIN dbo.dim_inspection_type t ON CONVERT(nvarchar(255),r.[Inspection Type])=t.inspection_type
 LEFT JOIN dbo.dim_result s ON CONVERT(nvarchar(255),r.[Results])=s.result_label
 LEFT JOIN vc v ON r.[Inspection ID]=v.[Inspection ID];

 -- Reconcile before committing; roll back on unexpected counts.
 IF (SELECT COUNT_BIG(*) FROM dbo.fact_inspection)<>86250
 OR (SELECT COUNT_BIG(*) FROM dbo.dim_restaurant)<>16521
 OR (SELECT COUNT_BIG(*) FROM dbo.fact_inspection WHERE restaurant_key IS NULL)<>92
 OR (SELECT COUNT_BIG(*) FROM dbo.fact_inspection WHERE violation_count IS NULL)<>25629
 OR (SELECT SUM(CONVERT(bigint,violation_count)) FROM dbo.fact_inspection)<>319513
 THROW 50303, 'Star schema reconciliation failed.', 1;
 IF EXISTS (SELECT 1 FROM dbo.restaurant_inspections_clean r
 JOIN dbo.fact_inspection f ON f.[Inspection ID]=r.[Inspection ID]
 WHERE (r.[Violations] IS NULL AND f.violation_count IS NOT NULL)
 OR (r.[Violations] IS NOT NULL AND f.violation_count IS NULL)
 OR (r.license_unidentified=0 AND f.restaurant_key IS NULL)
 OR (r.license_unidentified=1 AND f.restaurant_key IS NOT NULL)
 OR (r.[Inspection Type] IS NOT NULL AND f.inspection_type_key IS NULL)
 OR (r.[Results] IS NOT NULL AND f.result_key IS NULL))
 THROW 50304, 'Unexpected missing key or violation coverage.', 1;
 COMMIT TRANSACTION;
 PRINT 'Star schema created. Source records removed: 0.';
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
-- Conclusion: all 86250 inspections retained; source tables unchanged.
GO

-- SECTION 2: Brief validation and sample joins.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SELECT N'dim_date' AS table_name,COUNT_BIG(*) AS row_count FROM dbo.dim_date
UNION ALL SELECT N'dim_restaurant',COUNT_BIG(*) FROM dbo.dim_restaurant
UNION ALL SELECT N'dim_inspection_type',COUNT_BIG(*) FROM dbo.dim_inspection_type
UNION ALL SELECT N'dim_result',COUNT_BIG(*) FROM dbo.dim_result
UNION ALL SELECT N'fact_inspection',COUNT_BIG(*) FROM dbo.fact_inspection
UNION ALL SELECT N'restaurant_violations (existing)',COUNT_BIG(*) FROM dbo.restaurant_violations;
SELECT COUNT_BIG(*) AS fact_rows,COUNT(DISTINCT [Inspection ID]) AS unique_inspections,
 COUNT_BIG(CASE WHEN restaurant_key IS NULL THEN 1 END) AS unidentified_restaurants,
 COUNT_BIG(CASE WHEN violation_count IS NULL THEN 1 END) AS missing_violation_counts,
 SUM(CONVERT(bigint,violation_count)) AS violation_occurrences,
 SUM(CONVERT(bigint,distinct_violation_count)) AS distinct_inspection_code_pairs,
 0 AS source_rows_removed FROM dbo.fact_inspection;

-- Identity audit: review licenses with multiple recorded addresses before clustering. A license may represent a move or ambiguity.
SELECT TOP (20) [License #],COUNT(DISTINCT UPPER([Address])) AS address_variants,
 COUNT(DISTINCT UPPER([DBA Name])) AS name_variants,COUNT_BIG(*) AS inspections
FROM dbo.restaurant_inspections_clean WHERE license_unidentified=0
GROUP BY [License #] HAVING COUNT(DISTINCT UPPER([Address]))>1
ORDER BY address_variants DESC,[License #];

-- Sample star join (one row per inspection).
SELECT TOP (10) f.[Inspection ID],d.date_key,d.[year],r.dba_name,r.license_number,
 t.inspection_type,s.result_label,f.violation_count,f.distinct_violation_count
FROM dbo.fact_inspection f JOIN dbo.dim_date d ON f.date_key=d.date_key
LEFT JOIN dbo.dim_restaurant r ON f.restaurant_key=r.restaurant_key
LEFT JOIN dbo.dim_inspection_type t ON f.inspection_type_key=t.inspection_type_key
LEFT JOIN dbo.dim_result s ON f.result_key=s.result_key ORDER BY f.[Inspection ID];
-- Sample Apriori input: collapse repeated codes only in query output.
SELECT DISTINCT TOP (20) f.[Inspection ID],t.inspection_type,v.violation_code
FROM dbo.fact_inspection f JOIN dbo.restaurant_violations v ON f.[Inspection ID]=v.[Inspection ID]
LEFT JOIN dbo.dim_inspection_type t ON f.inspection_type_key=t.inspection_type_key
ORDER BY f.[Inspection ID],v.violation_code;
-- Conclusion: no source rows removed. Review counts and identity exceptions.
GO

-- Script completion message
PRINT '========================================';
PRINT 'Script execution finished.';
PRINT '========================================';
GO