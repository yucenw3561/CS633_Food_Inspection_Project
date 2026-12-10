/*
06_extract_violations.sql
Run after 05_restaurant_filter.sql. Please wait until the script completes before proceeding.

Extracts individual violation codes, descriptions, and comments from the combined violation text to support violation-level 
analysis.
Source: dbo.restaurant_inspections_clean
Target: dbo.restaurant_violations, one row per recorded violation occurrence.
*/

-- SECTION 0: Validate source (read only).
USE [ChicagoFoodInspections];
GO
SELECT COUNT_BIG(*) AS inspections,
       COUNT(DISTINCT [Inspection ID]) AS unique_ids,
       COUNT_BIG(CASE WHEN [Violations] IS NOT NULL AND TRIM([Violations]) <> N'' THEN 1 END) AS nonblank_violations,
       COUNT_BIG(CASE WHEN [Violations] IS NULL OR TRIM([Violations]) = N'' THEN 1 END) AS blank_violations,
       COUNT_BIG(CASE WHEN [Facility Type] IS NULL OR [Facility Type] <> N'RESTAURANT' THEN 1 END) AS outside_scope
FROM dbo.restaurant_inspections_clean;
-- Expected: 86250 inspections, 60621 nonblank, 25629 blank, 0 outside scope.
-- Conclusion: 0 source rows removed.
GO

-- SECTION 1: Inspect source text and pipe delimiters.
USE [ChicagoFoodInspections];
GO
SELECT COUNT_BIG(*) AS nonblank_inspections,
       COUNT_BIG(CASE WHEN CHARINDEX(N'|',[Violations]) > 0 THEN 1 END) AS containing_pipe
FROM dbo.restaurant_inspections_clean
WHERE [Violations] IS NOT NULL AND TRIM([Violations]) <> N'';
SELECT TOP (5) [Inspection ID], [Violations]
FROM dbo.restaurant_inspections_clean WHERE CHARINDEX(N'|',[Violations]) > 0 ORDER BY [Inspection ID];
SELECT TOP (5) [Inspection ID], [Violations]
FROM dbo.restaurant_inspections_clean WHERE [Violations] IS NOT NULL AND TRIM([Violations]) <> N'' AND CHARINDEX(N'|',[Violations]) = 0 ORDER BY [Inspection ID];
-- Expected 52579 inspections with pipes. A10 detected a prefix in every nonblank row, 0 rows removed.
GO

-- SECTION 2: Split text into ordered segments; retain ALL segments for review.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF (SELECT COUNT_BIG(*) FROM dbo.restaurant_inspections_clean) <> 86250
 OR EXISTS (SELECT 1 FROM dbo.restaurant_inspections_clean WHERE [Facility Type] IS NULL OR [Facility Type] <> N'RESTAURANT')
    THROW 50200, 'Source validation failed. Complete Step 05 first.', 1;
BEGIN TRY
    BEGIN TRANSACTION;
    DROP TABLE IF EXISTS dbo.restaurant_violation_segments;
    SELECT r.[Inspection ID], s.ordinal AS segment_ordinal, s.value AS raw_segment,
           TRIM(NCHAR(9)+NCHAR(10)+NCHAR(13)+N' ' FROM s.value) AS segment_text
    INTO dbo.restaurant_violation_segments
    FROM dbo.restaurant_inspections_clean r
    CROSS APPLY STRING_SPLIT(r.[Violations], N'|', 1) s
    WHERE r.[Violations] IS NOT NULL AND TRIM(r.[Violations]) <> N'';
    ALTER TABLE dbo.restaurant_violation_segments ADD CONSTRAINT PK_restaurant_violation_segments PRIMARY KEY ([Inspection ID], segment_ordinal);
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
SELECT COUNT_BIG(*) AS segments_created, COUNT(DISTINCT [Inspection ID]) AS inspections_represented,
       COUNT_BIG(CASE WHEN segment_text=N'' THEN 1 END) AS empty_segments,
       0 AS source_rows_removed
FROM dbo.restaurant_violation_segments;
SELECT TOP (15) * FROM dbo.restaurant_violation_segments ORDER BY [Inspection ID], segment_ordinal;
-- Conclusion: split 60,621 nonblank inspection records into 319,513 individual violation text segments.
-- Empty segments: 0. Source records removed: 0.
-- All original inspection records remain unchanged.
GO

-- SECTION 3: Extract numeric code, heading and optional inspector comments.
-- Only a 1-3 digit ASCII prefix followed by a period is accepted. Preserve raw text.
USE [ChicagoFoodInspections];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DROP TABLE IF EXISTS dbo.restaurant_violation_parsed;
    SELECT s.[Inspection ID], s.segment_ordinal, s.raw_segment,
           v.violation_code,
           CASE WHEN v.violation_code IS NOT NULL THEN
                TRIM(CASE WHEN m.marker_pos>0 THEN LEFT(b.body_text,m.marker_pos-1) ELSE b.body_text END) END AS violation_description,
           CASE WHEN v.violation_code IS NOT NULL AND m.marker_pos>0 THEN
                NULLIF(TRIM(SUBSTRING(b.body_text,m.marker_pos+LEN(N'- Comments:'),2147483647)),N'') END AS violation_comments,
           CASE WHEN s.segment_text=N'' THEN N'EMPTY_SEGMENT'
                WHEN v.violation_code IS NULL THEN N'INVALID_PREFIX'
                WHEN TRIM(CASE WHEN m.marker_pos>0 THEN LEFT(b.body_text,m.marker_pos-1) ELSE b.body_text END)=N'' THEN N'EMPTY_DESCRIPTION'
                ELSE N'PARSED' END AS parse_status,
           CONVERT(bit,CASE WHEN m.marker_pos>0 THEN 1 ELSE 0 END) AS comments_marker_found
    INTO dbo.restaurant_violation_parsed
    FROM dbo.restaurant_violation_segments s
    CROSS APPLY (VALUES(CHARINDEX(N'.',s.segment_text))) p(dot_pos)
    CROSS APPLY (VALUES(TRIM(LEFT(s.segment_text,CASE WHEN p.dot_pos>0 THEN p.dot_pos-1 ELSE 0 END)))) a(prefix_text)
    CROSS APPLY (VALUES(CASE WHEN LEN(a.prefix_text) BETWEEN 1 AND 3
                         AND a.prefix_text COLLATE Latin1_General_100_BIN2 NOT LIKE N'%[^0-9]%'
                         THEN TRY_CONVERT(int,CONVERT(nvarchar(3),a.prefix_text)) END)) v(violation_code)
    CROSS APPLY (VALUES(CASE WHEN p.dot_pos>0 THEN TRIM(SUBSTRING(s.segment_text,p.dot_pos+1,2147483647)) END)) b(body_text)
    CROSS APPLY (VALUES(CHARINDEX(N'- Comments:', b.body_text COLLATE Latin1_General_100_CI_AS))) m(marker_pos);
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
SELECT parse_status, COUNT_BIG(*) AS segment_count, COUNT(DISTINCT [Inspection ID]) AS inspections
FROM dbo.restaurant_violation_parsed GROUP BY parse_status;
SELECT TOP (15) [Inspection ID], segment_ordinal, violation_code, violation_description, violation_comments
FROM dbo.restaurant_violation_parsed ORDER BY [Inspection ID],segment_ordinal;
-- Conclusion: parsed all 319513 violation segments across 60621 inspection records.
-- Violation codes, descriptions and optional inspector comments were extracted into separate attributes.
-- NULL comments are acceptable and do not invalidate the corresponding violation records.
-- Parsing success rate: 100%; Segments removed: 0
GO

-- SECTION 4: Investigate failed extraction and unusual comment formats (read only).
USE [ChicagoFoodInspections];
GO
SELECT parse_status, COUNT_BIG(*) AS segments FROM dbo.restaurant_violation_parsed
WHERE parse_status<>N'PARSED' GROUP BY parse_status;
SELECT TOP (100) p.[Inspection ID], p.segment_ordinal, p.parse_status,p.raw_segment,r.[Violations] AS full_source_text
FROM dbo.restaurant_violation_parsed p JOIN dbo.restaurant_inspections_clean r ON r.[Inspection ID]=p.[Inspection ID]
WHERE p.parse_status<>N'PARSED' ORDER BY p.[Inspection ID],p.segment_ordinal;
SELECT COUNT_BIG(*) AS parsed_without_comment_marker FROM dbo.restaurant_violation_parsed WHERE parse_status=N'PARSED' AND comments_marker_found=0;
SELECT TOP (10) [Inspection ID],segment_ordinal,raw_segment FROM dbo.restaurant_violation_parsed WHERE parse_status=N'PARSED' AND comments_marker_found=0 ORDER BY [Inspection ID],segment_ordinal;
-- Conclusion: No failed extractions were identified.
-- 690 segments have no comments marker. No additional splitting or correction is required.
GO

-- SECTION 5: Repeated codes within an inspection.
USE [ChicagoFoodInspections];
GO
SELECT COUNT_BIG(*) AS repeated_code_groups, COALESCE(SUM(occurrences-1),0) AS occurrences_beyond_first
FROM (SELECT [Inspection ID],violation_code,COUNT_BIG(*) AS occurrences FROM dbo.restaurant_violation_parsed WHERE parse_status=N'PARSED' GROUP BY [Inspection ID],violation_code HAVING COUNT_BIG(*)>1) d;
SELECT TOP (20) [Inspection ID],violation_code,COUNT_BIG(*) AS occurrences
FROM dbo.restaurant_violation_parsed WHERE parse_status=N'PARSED' GROUP BY [Inspection ID],violation_code HAVING COUNT_BIG(*)>1 ORDER BY occurrences DESC,[Inspection ID],violation_code;
-- Conclusion: Identified 27992 repeated inspection/code groups and 35513 occurrences beyond the first occurrence.
-- Will use distinct inspection/code pairs for Apriori. No records removed.
GO

-- SECTION 6: Review code/description consistency.
USE [ChicagoFoodInspections];
GO
SELECT violation_code, COUNT_BIG(*) AS occurrences,COUNT(DISTINCT [Inspection ID]) AS inspections,
       COUNT(DISTINCT violation_description COLLATE Latin1_General_100_BIN2) AS description_variants
FROM dbo.restaurant_violation_parsed WHERE parse_status=N'PARSED' GROUP BY violation_code ORDER BY violation_code;
SELECT violation_code,violation_description COLLATE Latin1_General_100_BIN2 AS description,COUNT_BIG(*) AS occurrences
FROM dbo.restaurant_violation_parsed WHERE parse_status=N'PARSED' GROUP BY violation_code,violation_description COLLATE Latin1_General_100_BIN2 ORDER BY violation_code,occurrences DESC;
-- Conclusion: Violation codes and descriptions appear consistent.
-- Existing violation codes will be used as the classification system for subsequent analysis.
GO

-- SECTION 7: Publish final occurrence table
USE [ChicagoFoodInspections];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- 7.1 Create index to improve validation performance
IF NOT EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID(
        'dbo.restaurant_violation_parsed'
    )
    AND name = 'IX_parsed_inspection_id'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_parsed_inspection_id
    ON dbo.restaurant_violation_parsed ([Inspection ID]);
END;

-- 7.2 Check for unresolved parsing errors
IF EXISTS (
    SELECT 1
    FROM dbo.restaurant_violation_parsed
    WHERE parse_status <> N'PARSED'
)
    THROW 50201, 'Unresolved segments exist. Review Section 4.', 1;

-- 7.3 Check that no segments were lost during parsing
IF (SELECT COUNT_BIG(*) FROM dbo.restaurant_violation_parsed)
    <> (SELECT COUNT_BIG(*) FROM dbo.restaurant_violation_segments)
    THROW 50202, 'Segment count mismatch. Rerun Sections 2 and 3.', 1;

-- 7.4 Verify all inspections with nonblank violations are represented in the parsed table.
IF EXISTS (
    SELECT 1
    FROM dbo.restaurant_inspections_clean r
    WHERE r.[Violations] IS NOT NULL
      AND TRIM(r.[Violations]) <> N''
      AND NOT EXISTS (
          SELECT 1
          FROM dbo.restaurant_violation_parsed p
          WHERE p.[Inspection ID] = r.[Inspection ID]
      )
)
    THROW 50203, 'Nonblank inspection missing parsed segments.', 1;

PRINT 'All prerequisite validation checks passed.';

-- 7.5 Create final violation table
BEGIN TRY
    BEGIN TRANSACTION;

    DROP TABLE IF EXISTS dbo.restaurant_violations;

    SELECT
        [Inspection ID],
        segment_ordinal,
        violation_code,
        violation_description,
        violation_comments,
        raw_segment
    INTO dbo.restaurant_violations
    FROM dbo.restaurant_violation_parsed
    WHERE parse_status = N'PARSED';

    -- Set appropriate data type for violation code
    ALTER TABLE dbo.restaurant_violations
    ALTER COLUMN violation_code INT NOT NULL;

    -- Create composite primary key
    ALTER TABLE dbo.restaurant_violations
    ADD CONSTRAINT PK_restaurant_violations
        PRIMARY KEY ([Inspection ID], segment_ordinal);

    -- Create foreign key to the restaurant inspection table
    ALTER TABLE dbo.restaurant_violations
    ADD CONSTRAINT FK_restaurant_violations_inspection
        FOREIGN KEY ([Inspection ID])
        REFERENCES dbo.restaurant_inspections_clean ([Inspection ID]);

    COMMIT TRANSACTION;

    PRINT 'Final violation table created successfully.';

END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;

-- 7.6 Validate final violation table
SELECT
    COUNT_BIG(*) AS violation_occurrences,
    COUNT(DISTINCT [Inspection ID]) AS represented_inspections,
    COUNT(DISTINCT violation_code) AS distinct_codes,
    0 AS source_rows_removed
FROM dbo.restaurant_violations;

-- Conclusion:
-- Expected violation occurrences: 319513
-- Expected represented inspections: 60621
-- Preserve all repeated violation code occurrences.
GO

-- SECTION 8: Final reconciliation and examples.
USE [ChicagoFoodInspections];
GO
SELECT (SELECT COUNT_BIG(*) FROM dbo.restaurant_inspections_clean) AS source_inspections,
       (SELECT COUNT_BIG(*) FROM dbo.restaurant_violation_segments) AS split_segments,
       (SELECT COUNT_BIG(*) FROM dbo.restaurant_violations) AS published_occurrences,
       (SELECT COUNT_BIG(*) FROM dbo.restaurant_violation_parsed WHERE parse_status<>N'PARSED') AS unresolved_segments,
       (SELECT COUNT_BIG(*) FROM dbo.restaurant_inspections_clean r WHERE r.[Violations] IS NOT NULL AND TRIM(r.[Violations])<>N'' AND NOT EXISTS (SELECT 1 FROM dbo.restaurant_violations v WHERE v.[Inspection ID]=r.[Inspection ID])) AS missing_nonblank_inspections,
       (SELECT COUNT_BIG(*) FROM dbo.restaurant_violations v JOIN dbo.restaurant_inspections_clean r ON r.[Inspection ID]=v.[Inspection ID] WHERE r.[Violations] IS NULL OR TRIM(r.[Violations])=N'') AS unexpected_blank_occurrences;
WITH sample AS (SELECT TOP (3) [Inspection ID] FROM dbo.restaurant_inspections_clean WHERE CHARINDEX(N'|',[Violations])>0 ORDER BY [Inspection ID])
SELECT r.[Inspection ID],r.[Violations] AS original_clean_text,v.segment_ordinal,v.violation_code,v.violation_description,v.violation_comments,v.raw_segment
FROM sample s JOIN dbo.restaurant_inspections_clean r ON r.[Inspection ID]=s.[Inspection ID]
JOIN dbo.restaurant_violations v ON v.[Inspection ID]=s.[Inspection ID] ORDER BY r.[Inspection ID],v.segment_ordinal;
-- Expected: split and published counts are the same; unresolved/missing/unexpected counts = 0.
GO

-- Script completion message
PRINT '========================================';
PRINT 'Script execution finished.';
PRINT '========================================';
GO