SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
USE SRMS;
GO
IF OBJECT_ID('tempdb..#R') IS NOT NULL DROP TABLE #R;
CREATE TABLE #R (Ord INT IDENTITY, ID VARCHAR(6), Model VARCHAR(10), TestCase NVARCHAR(200),
                 Expected NVARCHAR(80), Actual NVARCHAR(400), Result CHAR(4));
IF OBJECT_ID('tempdb..#T') IS NOT NULL DROP TABLE #T;
CREATE TABLE #T (Ord INT IDENTITY, ID VARCHAR(6), Model VARCHAR(10), TestCase NVARCHAR(200),
                 Principal SYSNAME, Sql NVARCHAR(MAX), ExpectErr INT);
IF OBJECT_ID('tempdb..#Tok') IS NOT NULL DROP TABLE #Tok;
CREATE TABLE #Tok (Username NVARCHAR(50), SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20),
                   ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
GO
DECLARE @u NVARCHAR(50), @p NVARCHAR(50);
DECLARE @l TABLE (SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20), ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
DECLARE lc CURSOR LOCAL FOR SELECT u, p FROM (VALUES (N'admin',N'Admin@123'),(N'ahmed',N'Instr@123'),(N'omar',N'Ta@12345'),
                                                    (N'ali',N'Stud@123'),(N'guest',N'Guest@123'),(N'karim',N'Stud@123')) v(u,p);
OPEN lc; FETCH NEXT FROM lc INTO @u, @p;
WHILE @@FETCH_STATUS = 0
BEGIN
    DELETE @l;
    EXECUTE AS USER = 'app_gateway';
    INSERT @l EXEC api.usp_Login @u, @p;
    REVERT;
    INSERT #Tok SELECT @u, * FROM @l;
    FETCH NEXT FROM lc INTO @u, @p;
END
CLOSE lc; DEALLOCATE lc;
GO

DECLARE @tStud UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali');
DECLARE @tg TABLE (Role NVARCHAR(20), Clearance NVARCHAR(20));
EXECUTE AS USER = 'app_student'; INSERT @tg EXEC api.usp_RoleRequest_Targets @tStud; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B1','PART B',
  N'Request form: a Student can only request the next role up', N'TA',
  ISNULL((SELECT STRING_AGG(Role, N', ') FROM @tg), N'(none)'),
  CASE WHEN (SELECT COUNT(*) FROM @tg) = 1 AND (SELECT Role FROM @tg) = N'TA' THEN 'PASS' ELSE 'FAIL' END);

DECLARE @err INT = 0, @msg NVARCHAR(400) = N'Succeeded';
DECLARE @sub TABLE (RequestID INT, Status NVARCHAR(10));
BEGIN TRY
    EXECUTE AS USER = 'app_student';
    INSERT @sub EXEC api.usp_RoleRequest_Submit @tStud, N'TA', N'I want to help other students in the Database Security labs.', N'Free on Mondays.';
    REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
DECLARE @aliID INT = (SELECT UserID FROM dbo.Users WHERE StudentID = 1);
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B2','PART B',
  N'Student submits Student -> TA with reason + comments; saved with status Pending, timestamp and user ID', N'Pending, user + time stored',
  CASE WHEN @err <> 0 THEN @msg ELSE
       (SELECT CONCAT(Status, N', user #', UserID, N', ', CONVERT(NVARCHAR(19), SubmittedAt, 120))
        FROM dbo.RoleRequest WHERE RequestID = (SELECT RequestID FROM @sub)) END,
  CASE WHEN EXISTS (SELECT 1 FROM dbo.RoleRequest r JOIN @sub s ON s.RequestID = r.RequestID
                    WHERE r.Status = N'Pending' AND r.UserID = @aliID AND r.SubmittedAt IS NOT NULL
                      AND r.Reason LIKE N'I want%' AND r.Comments = N'Free on Mondays.') THEN 'PASS' ELSE 'FAIL' END);
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B3','PART B',
  N'No automatic change: after submitting, Users.Role is still Student', N'Student',
  (SELECT Role FROM dbo.Users WHERE UserID = @aliID),
  CASE WHEN (SELECT Role FROM dbo.Users WHERE UserID = @aliID) = N'Student' THEN 'PASS' ELSE 'FAIL' END);
GO

INSERT #T (ID, Model, TestCase, Principal, Sql, ExpectErr) VALUES
('B4','PART B',N'A second request while one is pending is refused','app_student',
     N'EXEC api.usp_RoleRequest_Submit @tStud, N''TA'', N''Second request with a long reason''', 50050),
('B5','RBAC',N'Student cannot request Admin (only the next role up)','app_student',
     N'EXEC api.usp_RoleRequest_Submit @tStud, N''Admin'', N''Please make me an administrator''', 50010),
('B6','RBAC',N'TA cannot request Admin','app_ta',
     N'EXEC api.usp_RoleRequest_Submit @tTA, N''Admin'', N''Please make me an administrator''', 50010),
('B7','RBAC',N'Student cannot approve a request - not even his own (SQL DENY EXECUTE)','app_student',
     N'EXEC api.usp_RoleRequest_Approve @tStud, 1', 229),
('B8','RBAC',N'Student cannot change Users.Role directly (no table access)','app_student',
     N'UPDATE dbo.Users SET Role = N''Admin''', 229),
('B9','RBAC',N'Student cannot see the Admin request list','app_student',
     N'EXEC api.usp_RoleRequest_List @tStud', 229),
('B10','RBAC',N'Guest cannot submit a request','app_guest',
     N'EXEC api.usp_RoleRequest_Submit @tGuest, N''Student'', N''I would like an account''', 229),
('B11','RBAC',N'Instructor cannot submit or decide requests','app_instructor',
     N'EXEC api.usp_RoleRequest_Deny @tInstr, 1', 229),
('B12','PART B',N'Reason shorter than 10 characters is refused','app_student',
     N'EXEC api.usp_RoleRequest_Submit @tKarim, N''TA'', N''short''', 50050),
('B13','AUTH',N'Forged token cannot submit a request','app_student',
     N'DECLARE @x UNIQUEIDENTIFIER = NEWID(); EXEC api.usp_RoleRequest_Submit @x, N''TA'', N''A long enough reason''', 50001);
GO
DECLARE @tAdmin UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'admin'),
        @tInstr UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ahmed'),
        @tTA    UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'omar'),
        @tStud  UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali'),
        @tGuest UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'guest'),
        @tKarim UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'karim');
DECLARE @id VARCHAR(6), @model VARCHAR(10), @case NVARCHAR(200), @who SYSNAME, @sql NVARCHAR(MAX), @exp INT,
        @err INT, @msg NVARCHAR(400), @full NVARCHAR(MAX);
DECLARE tc CURSOR LOCAL FOR SELECT ID, Model, TestCase, Principal, Sql, ExpectErr FROM #T ORDER BY Ord;
OPEN tc; FETCH NEXT FROM tc INTO @id, @model, @case, @who, @sql, @exp;
WHILE @@FETCH_STATUS = 0
BEGIN
    SELECT @err = 0, @msg = N'Succeeded';
    SET @full = N'EXECUTE AS USER = ''' + @who + N'''; ' + @sql + N'; REVERT;';
    BEGIN TRY
        EXEC sp_executesql @full,
             N'@tAdmin UNIQUEIDENTIFIER, @tInstr UNIQUEIDENTIFIER, @tTA UNIQUEIDENTIFIER, @tStud UNIQUEIDENTIFIER, @tGuest UNIQUEIDENTIFIER, @tKarim UNIQUEIDENTIFIER',
             @tAdmin, @tInstr, @tTA, @tStud, @tGuest, @tKarim;
    END TRY
    BEGIN CATCH
        SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
    END CATCH
    WHILE USER_NAME() <> N'dbo' REVERT;
    INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
    VALUES (@id, @model, @case, CASE WHEN @exp = 0 THEN N'Success' ELSE CONCAT(N'Error ', @exp) END, @msg,
            CASE WHEN @err = @exp THEN 'PASS' ELSE 'FAIL' END);
    FETCH NEXT FROM tc INTO @id, @model, @case, @who, @sql, @exp;
END
CLOSE tc; DEALLOCATE tc;
GO

DECLARE @tAdmin UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'admin'),
        @tStud  UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali');
DECLARE @err INT, @msg NVARCHAR(400), @n INT;
DECLARE @aliID   INT = (SELECT UserID FROM dbo.Users WHERE StudentID = 1),
        @karimID INT = (SELECT UserID FROM dbo.Users WHERE StudentID = 3),
        @monaID  INT = (SELECT UserID FROM dbo.Users WHERE StaffID = 3);
DECLARE @aliReq   INT = (SELECT RequestID FROM dbo.RoleRequest WHERE UserID = @aliID   AND Status = N'Pending'),
        @karimReq INT = (SELECT RequestID FROM dbo.RoleRequest WHERE UserID = @karimID AND Status = N'Pending'),
        @monaReq  INT = (SELECT RequestID FROM dbo.RoleRequest WHERE UserID = @monaID  AND Status = N'Pending');
DECLARE @list TABLE (RequestID INT, UserID INT, Username NVARCHAR(50), FullName NVARCHAR(100), CurrentRole NVARCHAR(20),
                     RequestedRole NVARCHAR(20), Reason NVARCHAR(500), Comments NVARCHAR(500), SubmittedAt DATETIME,
                     Status NVARCHAR(10), DecidedAt DATETIME, DecisionNote NVARCHAR(300));

EXECUTE AS USER = 'app_admin'; INSERT @list EXEC api.usp_RoleRequest_List @tAdmin, N'Pending'; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B14','PART B',
  N'Admin sees all pending requests with username, current role, requested role, reason, date and status', N'3 pending: ali, karim, mona',
  CONCAT((SELECT COUNT(*) FROM @list), N' pending: ', (SELECT STRING_AGG(Username, N', ') WITHIN GROUP (ORDER BY Username) FROM @list)),
  CASE WHEN (SELECT COUNT(*) FROM @list WHERE Status = N'Pending' AND Reason IS NOT NULL AND SubmittedAt IS NOT NULL
                                          AND CurrentRole IS NOT NULL AND RequestedRole IS NOT NULL) = 3
        AND (SELECT STRING_AGG(Username, N', ') WITHIN GROUP (ORDER BY Username) FROM @list) = N'ali, karim, mona'
       THEN 'PASS' ELSE 'FAIL' END);

SELECT @err = 0, @msg = N'Succeeded';
BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    EXEC api.usp_SetSessionLevel @tAdmin, 3;
    EXEC api.usp_RoleRequest_Approve @tAdmin, @aliReq;
    REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
EXECUTE AS USER = 'app_admin'; EXEC api.usp_SetSessionLevel @tAdmin, 4; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B15','MLS',
  N'Approving needs a Top Secret session (No Read Up on the Users table); nothing changes', N'Error 50020, still Pending',
  CONCAT(@msg, N' | status: ', (SELECT Status FROM dbo.RoleRequest WHERE RequestID = @aliReq)),
  CASE WHEN @err = 50020 AND (SELECT Status FROM dbo.RoleRequest WHERE RequestID = @aliReq) = N'Pending' THEN 'PASS' ELSE 'FAIL' END);

DECLARE @ap TABLE (RequestID INT, Status NVARCHAR(10), NewRole NVARCHAR(20));
SELECT @err = 0, @msg = N'Succeeded';
BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    INSERT @ap EXEC api.usp_RoleRequest_Approve @tAdmin, @aliReq, N'Welcome to the team.';
    REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'B16','PART B',
  N'Approve: Users.Role = TA (Confidential), linked to a TA profile, request marked Approved', N'TA / Confidential / TA profile / Approved',
  CASE WHEN @err <> 0 THEN @msg ELSE CONCAT(u.Role, N' / ', sec.fn_LevelName(u.ClearanceLevel), N' / ',
       CASE WHEN st.StaffType = N'TA' AND u.StudentID IS NULL THEN N'TA profile' ELSE N'wrong profile' END, N' / ', r.Status) END,
  CASE WHEN @err = 0 AND u.Role = N'TA' AND u.ClearanceLevel = 2 AND st.StaffType = N'TA' AND u.StudentID IS NULL
        AND st.FullName = N'Ali Mahmoud' AND r.Status = N'Approved' AND r.DecidedBy IS NOT NULL AND r.DecidedAt IS NOT NULL
       THEN 'PASS' ELSE 'FAIL' END
FROM dbo.Users u LEFT JOIN dbo.Staff st ON st.StaffID = u.StaffID
CROSS JOIN dbo.RoleRequest r
WHERE u.UserID = @aliID AND r.RequestID = @aliReq;

SELECT @err = 0, @msg = N'Succeeded';
BEGIN TRY
    EXECUTE AS USER = 'app_student'; EXEC api.usp_MyGrades @tStud; REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B17','AUTH',
  N'After approval the user''s open session is ended (old Student token rejected)', N'Error 50001', @msg,
  CASE WHEN @err = 50001 THEN 'PASS' ELSE 'FAIL' END);

SELECT @err = 0, @msg = N'Succeeded';
BEGIN TRY
    EXECUTE AS USER = 'app_admin'; EXEC api.usp_RoleRequest_Deny @tAdmin, @aliReq; REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B18','PART B',
  N'An approved request cannot be denied / decided again', N'Error 50050', @msg,
  CASE WHEN @err = 50050 AND (SELECT Status FROM dbo.RoleRequest WHERE RequestID = @aliReq) = N'Approved' THEN 'PASS' ELSE 'FAIL' END);

DECLARE @dn TABLE (RequestID INT, Status NVARCHAR(10));
SELECT @err = 0, @msg = N'Succeeded';
BEGIN TRY
    EXECUTE AS USER = 'app_admin'; INSERT @dn EXEC api.usp_RoleRequest_Deny @tAdmin, @karimReq, N'No TA positions this term.'; REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B19','PART B',
  N'Deny: request marked Denied, Users.Role unchanged (Student), profile unchanged', N'Denied / Student',
  CASE WHEN @err <> 0 THEN @msg ELSE CONCAT((SELECT Status FROM dbo.RoleRequest WHERE RequestID = @karimReq), N' / ',
                                            (SELECT Role FROM dbo.Users WHERE UserID = @karimID)) END,
  CASE WHEN @err = 0 AND (SELECT Status FROM dbo.RoleRequest WHERE RequestID = @karimReq) = N'Denied'
        AND (SELECT Role FROM dbo.Users WHERE UserID = @karimID) = N'Student'
        AND (SELECT StudentID FROM dbo.Users WHERE UserID = @karimID) = 3 THEN 'PASS' ELSE 'FAIL' END);

DELETE @ap;
SELECT @err = 0, @msg = N'Succeeded';
BEGIN TRY
    EXECUTE AS USER = 'app_admin'; INSERT @ap EXEC api.usp_RoleRequest_Approve @tAdmin, @monaReq; REVERT;
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'B20','PART B',
  N'Approve TA -> Instructor: role Instructor, clearance Secret, Instructor profile, no TA assignments left', N'Instructor / Secret / Mona Farouk / 0',
  CASE WHEN @err <> 0 THEN @msg ELSE CONCAT(u.Role, N' / ', sec.fn_LevelName(u.ClearanceLevel), N' / ', i.FullName, N' / ',
       (SELECT COUNT(*) FROM dbo.TA_Assignment WHERE StaffID = 3)) END,
  CASE WHEN @err = 0 AND u.Role = N'Instructor' AND u.ClearanceLevel = 3 AND i.FullName = N'Mona Farouk' AND u.StaffID IS NULL
        AND NOT EXISTS (SELECT 1 FROM dbo.TA_Assignment WHERE StaffID = 3) THEN 'PASS' ELSE 'FAIL' END
FROM dbo.Users u LEFT JOIN dbo.Instructor i ON i.InstructorID = u.InstructorID
WHERE u.UserID = @monaID;

INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B21','FLOW',
  N'The Admin decision''s trusted-subject flag is cleared afterwards', N'0',
  ISNULL(CONVERT(NVARCHAR(10), SESSION_CONTEXT(N'srms_trusted')), N'NULL'),
  CASE WHEN ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_trusted')), 0) = 0 THEN 'PASS' ELSE 'FAIL' END);
GO

DECLARE @l TABLE (SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20), ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
DECLARE @err INT = 0, @msg NVARCHAR(400) = N'';
BEGIN TRY
    EXECUTE AS USER = 'app_gateway';
    INSERT @l EXEC api.usp_Login N'ali', N'Stud@123';
    INSERT @l EXEC api.usp_Login N'mona', N'Ta@12345';
    REVERT;
    SET @msg = (SELECT STRING_AGG(CONCAT(DisplayName, N' = ', Role), N', ') WITHIN GROUP (ORDER BY DisplayName) FROM @l);
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B22','AUTH',
  N'Approved users sign in again with the new role (same username and password)', N'Ali Mahmoud = TA, Mona Farouk = Instructor',
  @msg, CASE WHEN @msg = N'Ali Mahmoud = TA, Mona Farouk = Instructor' THEN 'PASS' ELSE 'FAIL' END);

DECLARE @tAli UNIQUEIDENTIFIER = (SELECT SessionToken FROM @l WHERE DisplayName = N'Ali Mahmoud');
DECLARE @mine TABLE (RequestID INT, CurrentRole NVARCHAR(20), RequestedRole NVARCHAR(20), Reason NVARCHAR(500), Comments NVARCHAR(500),
                     Status NVARCHAR(10), SubmittedAt DATETIME, DecidedAt DATETIME, DecisionNote NVARCHAR(300));
EXECUTE AS USER = 'app_ta'; INSERT @mine EXEC api.usp_RoleRequest_Mine @tAli; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B23','PART B',
  N'The requester sees his own requests and their status', N'1 request: Student -> TA Approved',
  CONCAT((SELECT COUNT(*) FROM @mine), N' request: ', (SELECT TOP (1) CONCAT(CurrentRole, N' -> ', RequestedRole, N' ', Status) FROM @mine)),
  CASE WHEN (SELECT COUNT(*) FROM @mine) = 1 AND (SELECT Status FROM @mine) = N'Approved' THEN 'PASS' ELSE 'FAIL' END);

DECLARE @tg TABLE (Role NVARCHAR(20), Clearance NVARCHAR(20));
EXECUTE AS USER = 'app_ta'; INSERT @tg EXEC api.usp_RoleRequest_Targets @tAli; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B24','PART B',
  N'After becoming TA the only requestable role is Instructor', N'Instructor',
  ISNULL((SELECT STRING_AGG(Role, N', ') FROM @tg), N'(none)'),
  CASE WHEN (SELECT COUNT(*) FROM @tg) = 1 AND (SELECT Role FROM @tg) = N'Instructor' THEN 'PASS' ELSE 'FAIL' END);

INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'B25','AUDIT', N'Submit / approve / deny and refused attempts are recorded in sec.AuditLog', N'all four present',
  CONCAT(N'submit=', SUM(CASE WHEN Action = N'REQUEST_ROLE_UPGRADE' AND Outcome = 'ALLOWED' THEN 1 ELSE 0 END),
         N', approve=', SUM(CASE WHEN Action = N'APPROVE_ROLE_REQUEST' AND Outcome = 'ALLOWED' THEN 1 ELSE 0 END),
         N', deny=', SUM(CASE WHEN Action = N'DENY_ROLE_REQUEST' AND Outcome = 'ALLOWED' THEN 1 ELSE 0 END),
         N', refused=', SUM(CASE WHEN Action = N'REQUEST_ROLE_UPGRADE' AND Outcome = 'DENIED' THEN 1 ELSE 0 END)),
  CASE WHEN SUM(CASE WHEN Action = N'REQUEST_ROLE_UPGRADE' AND Outcome = 'ALLOWED' THEN 1 ELSE 0 END) >= 1
        AND SUM(CASE WHEN Action = N'APPROVE_ROLE_REQUEST' AND Outcome = 'ALLOWED' THEN 1 ELSE 0 END) = 2
        AND SUM(CASE WHEN Action = N'DENY_ROLE_REQUEST'    AND Outcome = 'ALLOWED' THEN 1 ELSE 0 END) = 1
        AND SUM(CASE WHEN Action = N'REQUEST_ROLE_UPGRADE' AND Outcome = 'DENIED'  THEN 1 ELSE 0 END) >= 2
       THEN 'PASS' ELSE 'FAIL' END
FROM sec.AuditLog;
GO

EXEC sys.sp_set_session_context N'srms_level', NULL;
EXEC sys.sp_set_session_context N'srms_uid', NULL;
DECLARE @err INT, @msg NVARCHAR(400);

EXEC sys.sp_set_session_context N'srms_level', 3;
BEGIN TRY
    UPDATE dbo.RoleRequest SET Comments = N'leaked: grade 91' WHERE Status = N'Denied';
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); END CATCH
EXEC sys.sp_set_session_context N'srms_level', NULL;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B26','FLOW',
  N'Trigger: a Secret session writing the Confidential RoleRequest table is rolled back', N'Error 50040', @msg,
  CASE WHEN @err = 50040 THEN 'PASS' ELSE 'FAIL' END);

BEGIN TRY
    INSERT dbo.RoleRequest (UserID, CurrentRole, RequestedRole, Reason)
    SELECT UserID, N'Student', N'Admin', N'constraint test only' FROM dbo.Users WHERE StudentID = 2;
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', LEFT(ERROR_MESSAGE(), 120)); END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('B27','PART B',
  N'Constraint: a Student -> Admin request cannot be stored at all (FK to the upgrade paths)', N'Error 547', @msg,
  CASE WHEN @err = 547 THEN 'PASS' ELSE 'FAIL' END);

UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE EndedAt IS NULL;
GO
SELECT ID, Model, Result, TestCase, Expected, Actual FROM #R ORDER BY Ord;
SELECT COUNT(*) AS Tests, SUM(CASE WHEN Result = 'PASS' THEN 1 ELSE 0 END) AS Passed,
       SUM(CASE WHEN Result = 'FAIL' THEN 1 ELSE 0 END) AS Failed FROM #R;
GO
