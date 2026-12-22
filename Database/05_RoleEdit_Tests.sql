SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
USE SRMS;
GO
IF OBJECT_ID('tempdb..#R') IS NOT NULL DROP TABLE #R;
CREATE TABLE #R (Ord INT IDENTITY, ID VARCHAR(6), Model VARCHAR(10), TestCase NVARCHAR(200),
                 Expected NVARCHAR(100), Actual NVARCHAR(400), Result CHAR(4));
DECLARE @l TABLE (SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20), ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
DECLARE @tok UNIQUEIDENTIFIER, @nour UNIQUEIDENTIFIER, @uid INT, @err INT, @msg NVARCHAR(400), @a NVARCHAR(400);
DECLARE @hash VARBINARY(32) = sec.fn_HashUsername(N'nour');
SET @uid = (SELECT UserID FROM dbo.Users WHERE UsernameHash = @hash);

EXECUTE AS USER = 'app_gateway';
INSERT @l EXEC api.usp_Login N'nour', N'Stud@123';
REVERT;
SET @nour = (SELECT SessionToken FROM @l);
DELETE @l;
EXECUTE AS USER = 'app_gateway';
INSERT @l EXEC api.usp_Login N'admin', N'Admin@123';
REVERT;
SET @tok = (SELECT SessionToken FROM @l);

EXECUTE AS USER = 'app_admin';
EXEC api.usp_Admin_UpdateUser @tok, @uid, N'TA', 2, 1, 0;
REVERT;
SET @a = (SELECT CONCAT(u.Role, N' / ', s.StaffType, N' profile / ', s.FullName) FROM dbo.Users u JOIN dbo.Staff s ON s.StaffID = u.StaffID WHERE u.UserID = @uid);
INSERT #R VALUES ('U1','RBAC',N'Admin changes a Student account to TA', N'TA / TA profile / Nour Samir', @a, CASE WHEN @a = N'TA / TA profile / Nour Samir' THEN 'PASS' ELSE 'FAIL' END);

SET @err = 0;
BEGIN TRY
    EXECUTE AS USER = 'app_student';
    EXEC api.usp_MyGrades @nour;
    REVERT;
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER();
    IF USER_NAME() = 'app_student' REVERT;
END CATCH
INSERT #R VALUES ('U2','AUTH',N'The old Student session ends when the role changes', N'Error 50001', CONCAT(N'Error ', @err), CASE WHEN @err = 50001 THEN 'PASS' ELSE 'FAIL' END);

DELETE @l;
EXECUTE AS USER = 'app_gateway';
INSERT @l EXEC api.usp_Login N'nour', N'Stud@123';
REVERT;
SET @a = (SELECT CONCAT(Role, N' / ', ClearanceName) FROM @l);
INSERT #R VALUES ('U3','AUTH',N'The same username and password now open a TA session', N'TA / Confidential', @a, CASE WHEN @a = N'TA / Confidential' THEN 'PASS' ELSE 'FAIL' END);

EXECUTE AS USER = 'app_admin';
EXEC api.usp_Admin_UpdateUser @tok, @uid, N'Instructor', 3, 1, 0;
REVERT;
SET @a = (SELECT CONCAT(u.Role, N' / ', i.FullName) FROM dbo.Users u JOIN dbo.Instructor i ON i.InstructorID = u.InstructorID WHERE u.UserID = @uid);
INSERT #R VALUES ('U4','RBAC',N'Admin changes a TA account to Instructor', N'Instructor / Nour Samir', @a, CASE WHEN @a = N'Instructor / Nour Samir' THEN 'PASS' ELSE 'FAIL' END);

EXECUTE AS USER = 'app_admin';
EXEC api.usp_Admin_UpdateUser @tok, @uid, N'Student', 2, 1, 0;
REVERT;
SET @a = (SELECT CONCAT(u.Role, N' / ', (SELECT COUNT(*) FROM dbo.Grades g WHERE g.StudentID = u.StudentID), N' grades') FROM dbo.Users u WHERE u.UserID = @uid AND u.StudentID = 2);
INSERT #R VALUES ('U5','RBAC',N'Changing back to Student restores the original profile with its grades', N'Student / 3 grades', @a, CASE WHEN @a = N'Student / 3 grades' THEN 'PASS' ELSE 'FAIL' END);

SET @err = 0;
BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    EXEC api.usp_Admin_UpdateUser @tok, @uid, N'Student', 4, 1, 0;
    REVERT;
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER();
    IF USER_NAME() = 'app_admin' REVERT;
END CATCH
INSERT #R VALUES ('U6','MLS',N'A clearance the role may not hold is refused (Student with Top Secret)', N'Error 50050', CONCAT(N'Error ', @err), CASE WHEN @err = 50050 THEN 'PASS' ELSE 'FAIL' END);

EXECUTE AS USER = 'app_admin';
EXEC api.usp_SetSessionLevel @tok, 3;
REVERT;
SET @err = 0;
BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    EXEC api.usp_Admin_UpdateUser @tok, @uid, N'TA', 2, 1, 0;
    REVERT;
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER();
    IF USER_NAME() = 'app_admin' REVERT;
END CATCH
SET @a = CONCAT(N'Error ', @err, N', ', (SELECT Role FROM dbo.Users WHERE UserID = @uid));
INSERT #R VALUES ('U7','MLS',N'Changing a role from a Secret session is refused and nothing changes', N'Error 50020, Student', @a, CASE WHEN @a = N'Error 50020, Student' THEN 'PASS' ELSE 'FAIL' END);

SET @a = ISNULL(CAST(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_trusted')) AS NVARCHAR(10)), N'0');
INSERT #R VALUES ('U8','FLOW',N'The trusted-subject flag is cleared after the role changes', N'0', @a, CASE WHEN @a = N'0' THEN 'PASS' ELSE 'FAIL' END);

SELECT ID, Model, Result, TestCase, Expected, Actual FROM #R ORDER BY Ord;
SELECT COUNT(*) AS Tests, SUM(CASE WHEN Result = 'PASS' THEN 1 ELSE 0 END) AS Passed, SUM(CASE WHEN Result = 'FAIL' THEN 1 ELSE 0 END) AS Failed FROM #R;
GO
