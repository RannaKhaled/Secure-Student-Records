SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
USE SRMS;
GO
BEGIN TRY
    EXEC sys.sp_set_session_context N'srms_uid', NULL;
    EXEC sys.sp_set_session_context N'srms_level', NULL;
END TRY
BEGIN CATCH
    PRINT N'This script locks its own connection. Open a new query window to run it again.';
    SET NOEXEC ON;
END CATCH
GO
IF OBJECT_ID('tempdb..#R') IS NOT NULL DROP TABLE #R;
CREATE TABLE #R (Ord INT IDENTITY, ID VARCHAR(6), Model VARCHAR(10), TestCase NVARCHAR(200),
                 Expected NVARCHAR(60), Actual NVARCHAR(400), Result CHAR(4));
IF OBJECT_ID('tempdb..#Tok') IS NOT NULL DROP TABLE #Tok;
CREATE TABLE #Tok (Username NVARCHAR(50), SessionToken UNIQUEIDENTIFIER);
GO
DECLARE @l TABLE (SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20), ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
EXECUTE AS USER = 'app_gateway'; INSERT @l EXEC api.usp_Login N'ali', N'Stud@123'; REVERT;
INSERT #Tok SELECT N'ali', SessionToken FROM @l; DELETE @l;
EXECUTE AS USER = 'app_gateway'; INSERT @l EXEC api.usp_Login N'ahmed', N'Instr@123'; REVERT;
INSERT #Tok SELECT N'ahmed', SessionToken FROM @l; DELETE @l;
EXECUTE AS USER = 'app_gateway'; INSERT @l EXEC api.usp_Login N'omar', N'Ta@12345'; REVERT;
INSERT #Tok SELECT N'omar', SessionToken FROM @l;
GO

DECLARE @tTA UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'omar');
DECLARE @ds TABLE (Department NVARCHAR(50), Students NVARCHAR(10), AttendanceRatePct DECIMAL(5,1), InferenceControl NVARCHAR(30));
EXEC sys.sp_set_session_context N'srms_level', NULL;
BEGIN TRANSACTION;
INSERT dbo.Student (StudentNoEnc, StudentNoHash, FullName, Email, DOB, Department) VALUES
 (0x01, 0x01, N'Test Student One',   N'test.one@students.srms.edu',   '2003-01-01', N'Cyber Security'),
 (0x02, 0x02, N'Test Student Two',   N'test.two@students.srms.edu',   '2003-01-01', N'Cyber Security'),
 (0x03, 0x03, N'Test Student Three', N'test.three@students.srms.edu', '2003-01-01', N'Cyber Security');
DECLARE @sid INT = (SELECT StudentID FROM dbo.Student WHERE StudentNoHash = 0x01);
INSERT dbo.Enrollment (StudentID, CourseID) VALUES (@sid, 2);
INSERT dbo.Attendance (StudentID, CourseID, SessionDate, Status) VALUES
 (@sid, 2, DATEADD(DAY, -2, GETDATE()), 1), (@sid, 2, DATEADD(DAY, -1, GETDATE()), 0);
EXECUTE AS USER = 'app_ta'; INSERT @ds EXEC api.usp_Stats_Department @tTA; REVERT;
ROLLBACK TRANSACTION;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'I8', 'INFER', N'Department of 3 students where only 1 has attendance: the rate is suppressed', N'3 students, no rate',
       CONCAT(Students, N' students, ', ISNULL(AttendanceRatePct + N'%', N'no rate')),
       CASE WHEN Students = N'3' AND AttendanceRatePct IS NULL AND InferenceControl LIKE N'Suppressed%' THEN 'PASS' ELSE 'FAIL' END
FROM (SELECT Department, Students, CONVERT(NVARCHAR(10), AttendanceRatePct) AS AttendanceRatePct, InferenceControl FROM @ds) d
WHERE Department = N'Cyber Security';
GO

DECLARE @tStud UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali'),
        @tInstr UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ahmed');
DECLARE @cs TABLE (CourseName NVARCHAR(100), Students INT, AverageGrade DECIMAL(6,2));
DECLARE @before INT, @err INT = 0, @again INT = 0;
BEGIN TRANSACTION;
EXECUTE AS USER = 'app_student'; INSERT @cs EXEC api.usp_Stats_CourseGrades @tStud, 1; REVERT;
SET @before = (SELECT Students FROM @cs); DELETE @cs;
EXECUTE AS USER = 'app_instructor'; EXEC api.usp_Grade_Save @tInstr, 5, 1, 75; REVERT;
BEGIN TRY
    EXECUTE AS USER = 'app_student'; INSERT @cs EXEC api.usp_Stats_CourseGrades @tStud, 1; REVERT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('I9', 'INFER',
  N'Difference attack: the student average is hidden while one grade of the course is back in draft', N'5 students, then Error 50030',
  CONCAT(@before, N' students, then ', CASE WHEN @err = 0 THEN N'a new average' ELSE CONCAT(N'Error ', @err) END),
  CASE WHEN @before = 5 AND @err = 50030 THEN 'PASS' ELSE 'FAIL' END);
GO

DECLARE @tStud UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali');
DECLARE @victim INT = (SELECT UserID FROM dbo.Users WHERE StudentID = 5);
DECLARE @mg TABLE (CourseID INT, CourseName NVARCHAR(100), Grade DECIMAL(5,2));
DECLARE @err INT = 0;
BEGIN TRY
    EXECUTE AS USER = 'app_student';
    EXEC sys.sp_set_session_context N'srms_uid', @victim, 1;
    INSERT @mg EXEC api.usp_MyGrades @tStud;
    REVERT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('A10', 'AUTH',
  N'Session locked to another student''s user ID before the call: refused, no grades returned', N'Error 50001, 0 rows',
  CONCAT(N'Error ', @err, N', ', (SELECT COUNT(*) FROM @mg), N' rows'),
  CASE WHEN @err = 50001 AND NOT EXISTS (SELECT 1 FROM @mg) THEN 'PASS' ELSE 'FAIL' END);
UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE EndedAt IS NULL;
GO
SELECT ID, Model, Result, TestCase, Expected, Actual FROM #R ORDER BY Ord;
SELECT COUNT(*) AS Tests, SUM(CASE WHEN Result = 'PASS' THEN 1 ELSE 0 END) AS Passed,
       SUM(CASE WHEN Result = 'FAIL' THEN 1 ELSE 0 END) AS Failed FROM #R;
GO
SET NOEXEC OFF;
GO
