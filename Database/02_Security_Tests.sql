SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
USE SRMS;
GO
IF OBJECT_ID('tempdb..#R') IS NOT NULL DROP TABLE #R;
CREATE TABLE #R (Ord INT IDENTITY, ID VARCHAR(6), Model VARCHAR(10), TestCase NVARCHAR(200),
                 Expected NVARCHAR(60), Actual NVARCHAR(400), Result CHAR(4));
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
                                                    (N'ali',N'Stud@123'),(N'guest',N'Guest@123')) v(u,p);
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
INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'A1', 'AUTH', N'Valid logins return a session token, role and clearance (5 actors)', N'5 sessions',
       CONCAT(COUNT(*), N' sessions'), CASE WHEN COUNT(*) = 5 THEN 'PASS' ELSE 'FAIL' END FROM #Tok;
GO

INSERT #T (ID, Model, TestCase, Principal, Sql, ExpectErr) VALUES
('A2','AUTH',N'Wrong password is rejected with a generic message','app_gateway',
     N'EXEC api.usp_Login N''ali'', N''wrong''', 50002),
('A3','AUTH',N'Unknown user is rejected with the same generic message','app_gateway',
     N'EXEC api.usp_Login N''nobody'', N''x''', 50002),
('A4','AUTH',N'Forged / random session token is rejected','app_student',
     N'DECLARE @x UNIQUEIDENTIFIER = NEWID(); EXEC api.usp_MyGrades @x', 50001),
('R1','RBAC',N'TA cannot view grades (SQL DENY EXECUTE)','app_ta',
     N'EXEC api.usp_Grades_List @tTA', 229),
('R2','RBAC',N'Student cannot edit grades (SQL DENY EXECUTE)','app_student',
     N'EXEC api.usp_Grade_Save @tStud, 1, 1, 100', 229),
('R3','RBAC',N'Guest cannot view a profile (SQL DENY EXECUTE)','app_guest',
     N'EXEC api.usp_MyProfile_Get @tGuest', 229),
('R4','RBAC',N'Instructor cannot manage users (SQL DENY EXECUTE)','app_instructor',
     N'EXEC api.usp_Admin_ListUsers @tInstr', 229),
('R5','RBAC',N'Student cannot edit own profile (matrix x)','app_student',
     N'EXEC api.usp_MyProfile_Update @tStud, N''x@y.com'', NULL', 229),
('R6','RBAC',N'No role can read base tables directly (even Admin)','app_admin',
     N'SELECT TOP 1 * FROM dbo.Student', 229),
('R7','RBAC',N'Stolen TA token replayed through the Instructor principal is rejected','app_instructor',
     N'EXEC api.usp_Grades_List @tTA', 50011),
('R8','RBAC',N'Instructor cannot grade a course taught by someone else','app_instructor',
     N'EXEC api.usp_Grade_Save @tInstr, 4, 3, 99', 50012),
('R9','RBAC',N'TA cannot record attendance for a course not assigned to them','app_ta',
     N'DECLARE @d DATE = GETDATE(); EXEC api.usp_Attendance_Record @tTA, 1, 2, @d, 1', 50012),
('R10','RBAC',N'Guest can view public course information','app_guest',
     N'EXEC api.usp_Course_List @tGuest', 0),
('R11','RBAC',N'Student can view own attendance','app_student',
     N'EXEC api.usp_Attendance_List @tStud', 0),
('R12','RBAC',N'Admin can list users','app_admin',
     N'EXEC api.usp_Admin_ListUsers @tAdmin', 0),
('R13','RBAC',N'Guest has no dashboard (Guest may only view public course info)','app_guest',
     N'EXEC api.usp_Dashboard @tGuest', 229),
('C1','RBAC',N'Only Admin manages courses (Instructor denied by SQL DENY)','app_instructor',
     N'EXEC api.usp_Admin_Course_Save @tInstr, NULL, N''Cloud Security'', N''d'', N''p''', 229),
('C2','MLS',N'No Write Down: Admin in a Top Secret session cannot create an Unclassified course','app_admin',
     N'EXEC api.usp_Admin_Course_Save @tAdmin, NULL, N''Cloud Security'', N''d'', N''p''', 50021),
('C3','MLS',N'No Write Down: Admin in a Top Secret session cannot change Confidential enrollments','app_admin',
     N'EXEC api.usp_Admin_Course_SetEnrollment @tAdmin, 4, 1, 1', 50021),
('F6','MLS',N'GUI No Write Down: export of a Confidential screen from a Secret session is logged as MLS','app_instructor',
     N'EXEC api.usp_Flow_LogClientEvent @tInstr, N''EXPORT'', N''Students'', 2, ''MLS''', 0),
('A7','AUTH',N'Idle lock screen rejects a wrong password','app_student',
     N'EXEC api.usp_Session_Unlock @tStud, N''wrong''', 50002),
('A8','AUTH',N'Idle lock screen unlocks with the right password','app_student',
     N'EXEC api.usp_Session_Unlock @tStud, N''Stud@123''', 0),
('E1','ENC',N'Even Admin''s principal cannot open the AES key outside signed procedures (even knowing the password)','app_admin',
     N'OPEN SYMMETRIC KEY SRMS_DataKey DECRYPTION BY CERTIFICATE SRMS_EncCert WITH PASSWORD = N''$(EncPassword)''', 15151),
('M1','MLS',N'No Read Up: Instructor (Secret) cannot read Top Secret disciplinary records','app_instructor',
     N'EXEC api.usp_Disciplinary_List @tInstr', 50020),
('M2','MLS',N'Admin (Top Secret) can read disciplinary records','app_admin',
     N'EXEC api.usp_Disciplinary_List @tAdmin', 0),
('M3','MLS',N'No Write Down: Instructor in a Secret session cannot write Unclassified course info','app_instructor',
     N'EXEC api.usp_Course_UpdateInfo @tInstr, 1, N''desc'', N''public''', 50021),
('M4','MLS',N'No Write Down: Admin in a Top Secret session cannot write Secret grades','app_admin',
     N'EXEC api.usp_Grade_Save @tAdmin, 1, 1, 90', 50021),
('M5','MLS',N'Instructor in a Secret session can save a (Secret) grade','app_instructor',
     N'EXEC api.usp_Grade_Save @tInstr, 6, 2, 66', 0),
('M6','MLS',N'Session level cannot be raised above the clearance','app_ta',
     N'EXEC api.usp_SetSessionLevel @tTA, 4', 50022),
('M7','MLS',N'No Write Down: Instructor at Secret cannot write Confidential attendance','app_instructor',
     N'DECLARE @d DATE = GETDATE(); EXEC api.usp_Attendance_Record @tInstr, 1, 1, @d, 1', 50021),
('M8','MLS',N'Instructor lowers session to Confidential ...','app_instructor',
     N'EXEC api.usp_SetSessionLevel @tInstr, 2', 0),
('M9','MLS',N'... and can now record attendance (Confidential)','app_instructor',
     N'DECLARE @d DATE = GETDATE(); EXEC api.usp_Attendance_Record @tInstr, 1, 1, @d, 1', 0),
('M10','MLS',N'... but can no longer read Top Secret/Secret-only objects (publishing needs Secret)','app_instructor',
     N'EXEC api.usp_Grade_Publish @tInstr, 2', 50020),
('M11','MLS',N'Instructor returns to Secret','app_instructor',
     N'EXEC api.usp_SetSessionLevel @tInstr, 3', 0),
('I1','INFER',N'Student gets the average of a course with 5 published grades','app_student',
     N'EXEC api.usp_Stats_CourseGrades @tStud, 1', 0),
('I2','INFER',N'Query-set-size control: course with only 2 students is suppressed (even for Admin)','app_admin',
     N'EXEC api.usp_Stats_CourseGrades @tAdmin, 4', 50030),
('I3','INFER',N'Student cannot get statistics of an unpublished course (0 visible grades)','app_student',
     N'EXEC api.usp_Stats_CourseGrades @tStud, 2', 50030),
('I4','INFER',N'Student cannot query statistics of a course they are not enrolled in','app_student',
     N'EXEC api.usp_Stats_CourseGrades @tStud, 3', 50012),
('I5','INFER',N'TA cannot obtain grade statistics at all','app_ta',
     N'EXEC api.usp_Stats_CourseGrades @tTA, 1', 229),
('F1','FLOW',N'GUI copy/export attempts on classified panels are logged','app_ta',
     N'EXEC api.usp_Flow_LogClientEvent @tTA, N''COPY'', N''Attendance'', 3', 0);
GO
DECLARE @tAdmin UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'admin'),
        @tInstr UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ahmed'),
        @tTA    UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'omar'),
        @tStud  UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali'),
        @tGuest UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'guest');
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
             N'@tAdmin UNIQUEIDENTIFIER, @tInstr UNIQUEIDENTIFIER, @tTA UNIQUEIDENTIFIER, @tStud UNIQUEIDENTIFIER, @tGuest UNIQUEIDENTIFIER, @t UNIQUEIDENTIFIER',
             @tAdmin, @tInstr, @tTA, @tStud, @tGuest, NULL;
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
        @tInstr UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ahmed'),
        @tTA    UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'omar'),
        @tStud  UNIQUEIDENTIFIER = (SELECT SessionToken FROM #Tok WHERE Username = N'ali');
DECLARE @n INT, @err INT, @msg NVARCHAR(400);

DECLARE @mg TABLE (CourseID INT, CourseName NVARCHAR(100), Grade DECIMAL(5,2));
EXECUTE AS USER = 'app_student'; INSERT @mg EXEC api.usp_MyGrades @tStud; REVERT;
SELECT @n = COUNT(*) FROM @mg;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('M12','MLS',
  N'Ali (Confidential) sees 1 published grade; his Secret draft in Data Analysis Algorithms is hidden', N'1 row',
  CONCAT(@n, N' row(s)'), CASE WHEN @n = 1 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @gl TABLE (GradeID INT, CourseID INT, CourseName NVARCHAR(100), StudentID INT, StudentName NVARCHAR(100),
                   Grade DECIMAL(5,2), Status NVARCHAR(20), DateEntered DATETIME, Classification NVARCHAR(20));
EXECUTE AS USER = 'app_instructor';
EXEC api.usp_SetSessionLevel @tInstr, 2;
INSERT @gl EXEC api.usp_Grades_List @tInstr, 2;
SELECT @n = COUNT(*) FROM @gl;
DELETE @gl;
EXEC api.usp_SetSessionLevel @tInstr, 3;
INSERT @gl EXEC api.usp_Grades_List @tInstr, 2;
REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('M13','MLS',
  N'Same Instructor sees 0 draft grades at Confidential and 4 at Secret (row-level NRU)', N'0 then 4',
  CONCAT(@n, N' then ', (SELECT COUNT(*) FROM @gl)), CASE WHEN @n = 0 AND (SELECT COUNT(*) FROM @gl) = 4 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @al TABLE (AttendanceID INT, CourseID INT, CourseName NVARCHAR(100), StudentID INT, StudentName NVARCHAR(100),
                   SessionDate DATE, Status NVARCHAR(10), DateRecorded DATETIME);
EXECUTE AS USER = 'app_instructor'; INSERT @al EXEC api.usp_Attendance_List @tInstr, 1; REVERT;
DECLARE @secretVisible INT = (SELECT COUNT(*) FROM @al WHERE DateRecorded IS NOT NULL);
DELETE @al;
EXECUTE AS USER = 'app_admin';
EXEC api.usp_SetSessionLevel @tAdmin, 2;
INSERT @al EXEC api.usp_Attendance_List @tAdmin, 1;
EXEC api.usp_SetSessionLevel @tAdmin, 4;
REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('M14','MLS',
  N'Column label: DateRecorded (Secret) shown to a Secret session, NULL for a Confidential session', N'>0 then 0',
  CONCAT(@secretVisible, N' then ', (SELECT COUNT(*) FROM @al WHERE DateRecorded IS NOT NULL)),
  CASE WHEN @secretVisible > 0 AND (SELECT COUNT(*) FROM @al WHERE DateRecorded IS NOT NULL) = 0 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @ts TABLE (StudentID INT, FullName NVARCHAR(100), Email NVARCHAR(100), Department NVARCHAR(50), CourseID INT, CourseName NVARCHAR(100));
EXECUTE AS USER = 'app_ta'; INSERT @ts EXEC api.usp_Students_List @tTA; REVERT;
SET @n = (SELECT COUNT(*) FROM @ts WHERE CourseID NOT IN (1, 3));
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('I6','INFER',
  N'TA restricted view: no DOB/phone/ID columns and only students of assigned courses (1, 3)',
  N'6 columns, 0 foreign rows', CONCAT(N'6 columns, ', @n, N' foreign rows, ', (SELECT COUNT(*) FROM @ts), N' rows total'),
  CASE WHEN @n = 0 AND (SELECT COUNT(*) FROM @ts) > 0 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @ds TABLE (Department NVARCHAR(50), Students NVARCHAR(10), AttendanceRatePct DECIMAL(5,1), InferenceControl NVARCHAR(30));
EXECUTE AS USER = 'app_ta'; INSERT @ds EXEC api.usp_Stats_Department @tTA; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'I7','INFER', N'Department stats: AI department (2 students) is suppressed, others released',
  N'AI suppressed', CONCAT(Department, N': ', InferenceControl),
  CASE WHEN InferenceControl LIKE N'Suppressed%' AND AttendanceRatePct IS NULL THEN 'PASS' ELSE 'FAIL' END
FROM @ds WHERE Department = N'Artificial Intelligence';

DECLARE @db TABLE (Title NVARCHAR(60), Value NVARCHAR(40), Note NVARCHAR(150), Level INT, LevelName NVARCHAR(20));
EXECUTE AS USER = 'app_admin';
EXEC api.usp_SetSessionLevel @tAdmin, 3;
INSERT @db EXEC api.usp_Dashboard @tAdmin;
EXEC api.usp_SetSessionLevel @tAdmin, 4;
REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('M15','MLS',
  N'Dashboard: Top Secret figures are withheld from a Secret session, lower ones are shown', N'3 withheld, 4 shown',
  CONCAT((SELECT COUNT(*) FROM @db WHERE Level = 4 AND Value IS NULL), N' withheld, ', (SELECT COUNT(*) FROM @db WHERE Level <= 3 AND Value IS NOT NULL), N' shown'),
  CASE WHEN (SELECT COUNT(*) FROM @db WHERE Level = 4 AND Value IS NULL) = 3
        AND (SELECT COUNT(*) FROM @db WHERE Level <= 3 AND Value IS NOT NULL) = 4 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @ga TABLE (GradeID INT, CourseID INT, CourseName NVARCHAR(100), StudentID INT, StudentName NVARCHAR(100),
                   Grade DECIMAL(5,2), Status NVARCHAR(20), DateEntered DATETIME, Classification NVARCHAR(20));
EXECUTE AS USER = 'app_admin';
EXEC api.usp_SetSessionLevel @tAdmin, 3;
INSERT @ga EXEC api.usp_Grades_List @tAdmin, 1;
EXEC api.usp_SetSessionLevel @tAdmin, 4;
REVERT;
DELETE @gl;
EXECUTE AS USER = 'app_instructor'; INSERT @gl EXEC api.usp_Grades_List @tInstr, 1; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('R14','RBAC',
  N'Grades "Date Entered" is returned to the Instructor only (NULL for Admin)', N'Admin 0, Instructor 5',
  CONCAT(N'Admin ', (SELECT COUNT(DateEntered) FROM @ga), N', Instructor ', (SELECT COUNT(DateEntered) FROM @gl)),
  CASE WHEN (SELECT COUNT(DateEntered) FROM @ga) = 0 AND (SELECT COUNT(DateEntered) FROM @gl) = 5 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @state INT = NULL;
BEGIN TRY
    EXECUTE AS USER = 'app_instructor';
    EXEC api.usp_Course_UpdateInfo @tInstr, 1, N'd', N'p';
    REVERT;
END TRY
BEGIN CATCH SET @state = ERROR_STATE(); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('M16','MLS',
  N'No Write Down error carries the level the write needs (Course = Unclassified = 1)', N'state 1',
  CONCAT(N'state ', @state), CASE WHEN @state = 1 THEN 'PASS' ELSE 'FAIL' END);

EXECUTE AS USER = 'app_instructor'; EXEC api.usp_Logout @tTA; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('R15','RBAC',
  N'Logout verifies the role: a TA token sent through another role does not end the session', N'session still active',
  CASE WHEN EXISTS (SELECT 1 FROM sec.UserSession WHERE SessionToken = @tTA AND EndedAt IS NULL) THEN N'session still active' ELSE N'session ended' END,
  CASE WHEN EXISTS (SELECT 1 FROM sec.UserSession WHERE SessionToken = @tTA AND EndedAt IS NULL) THEN 'PASS' ELSE 'FAIL' END);

DECLARE @newUser TABLE (UserID INT);
DECLARE @tl TABLE (SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20), ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
SELECT @err = 0, @msg = N'';
BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    INSERT @newUser EXEC api.usp_Admin_CreateUser @tAdmin, N'tarek', N'Tarek@2026', N'Student', 2, N'Student', 8;
    REVERT;
    EXECUTE AS USER = 'app_gateway';
    INSERT @tl EXEC api.usp_Login N'tarek', N'Tarek@2026';
    REVERT;
    SET @msg = (SELECT CONCAT(DisplayName, N' / ', Role) FROM @tl);
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('A9','ADMIN',
  N'Admin creates a login account for Tarek and he can sign in with it', N'Tarek Adel / Student', ISNULL(@msg, N'(nothing)'),
  CASE WHEN @msg = N'Tarek Adel / Student' THEN 'PASS' ELSE 'FAIL' END);

DECLARE @newCourse TABLE (CourseID INT);
DECLARE @ov TABLE (CourseID INT, CourseName NVARCHAR(100), Instructor NVARCHAR(100), TAs NVARCHAR(400), Students INT,
                   Description NVARCHAR(MAX), PublicInfo NVARCHAR(MAX));
DECLARE @cid INT;
BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    EXEC api.usp_SetSessionLevel @tAdmin, 1;
    INSERT @newCourse EXEC api.usp_Admin_Course_Save @tAdmin, NULL, N'Cloud Security', N'IaaS/PaaS security', N'2 credit hours';
    SET @cid = (SELECT CourseID FROM @newCourse);
    EXEC api.usp_SetSessionLevel @tAdmin, 2;
    EXEC api.usp_Admin_Course_SetInstructor @tAdmin, @cid, 2;
    EXEC api.usp_Admin_Course_SetTA @tAdmin, @cid, 3, 1;
    EXEC api.usp_Admin_Course_SetEnrollment @tAdmin, @cid, 1, 1;
    EXEC api.usp_Admin_Course_SetEnrollment @tAdmin, @cid, 2, 1;
    EXEC api.usp_Admin_Course_SetEnrollment @tAdmin, @cid, 3, 1;
    INSERT @ov EXEC api.usp_Admin_Course_Overview @tAdmin;
    EXEC api.usp_SetSessionLevel @tAdmin, 4;
    REVERT;
    SELECT @err = 0, @msg = (SELECT CONCAT(Instructor, N' / ', TAs, N' / ', Students, N' students') FROM @ov WHERE CourseID = @cid);
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('C4','ADMIN',
  N'Admin creates a course at Unclassified, then staffs it and enrolls 3 students at Confidential', N'Dr. Laila Mostafa / Mona Farouk / 3',
  @msg, CASE WHEN @msg = N'Dr. Laila Mostafa / Mona Farouk / 3 students' THEN 'PASS' ELSE 'FAIL' END);

BEGIN TRY
    EXECUTE AS USER = 'app_admin';
    EXEC api.usp_SetSessionLevel @tAdmin, 2;
    EXEC api.usp_Admin_Course_SetEnrollment @tAdmin, 1, 1, 0;
    REVERT;
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
EXECUTE AS USER = 'app_admin'; EXEC api.usp_SetSessionLevel @tAdmin, 4; REVERT;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('C5','ADMIN',
  N'Unenrolling a student who has grades / attendance is refused (records never orphaned)', N'Error 50050', @msg,
  CASE WHEN @err = 50050 THEN 'PASS' ELSE 'FAIL' END);

EXEC sys.sp_set_session_context N'srms_level', NULL;
EXEC sys.sp_set_session_context N'srms_uid', NULL;
OPEN SYMMETRIC KEY SRMS_DataKey DECRYPTION BY CERTIFICATE SRMS_EncCert WITH PASSWORD = N'$(EncPassword)'; CLOSE SYMMETRIC KEY SRMS_DataKey;
SET @n = (SELECT COUNT(*) FROM dbo.Grades WHERE DecryptByKey(GradeEnc, 1, sec.fn_GradeAuth(StudentID, CourseID)) IS NOT NULL);
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('E2','ENC',
  N'Grades are unreadable without the key (DecryptByKey with key closed returns NULL)', N'0 readable',
  CONCAT(@n, N' readable of ', (SELECT COUNT(*) FROM dbo.Grades)), CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END);

BEGIN TRAN;
UPDATE dbo.Grades SET GradeEnc = (SELECT GradeEnc FROM dbo.Grades WHERE StudentID = 1 AND CourseID = 1)
WHERE StudentID = 5 AND CourseID = 1;
OPEN SYMMETRIC KEY SRMS_DataKey DECRYPTION BY CERTIFICATE SRMS_EncCert WITH PASSWORD = N'$(EncPassword)';
DECLARE @swapped NVARCHAR(10) = (SELECT CONVERT(NVARCHAR(10), DecryptByKey(GradeEnc, 1, sec.fn_GradeAuth(StudentID, CourseID)))
                                 FROM dbo.Grades WHERE StudentID = 5 AND CourseID = 1);
CLOSE SYMMETRIC KEY SRMS_DataKey;
ROLLBACK;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('E3','ENC',
  N'Ciphertext swap attack: a grade copied to another row does not decrypt (authenticator)', N'NULL',
  ISNULL(@swapped, N'NULL'), CASE WHEN @swapped IS NULL THEN 'PASS' ELSE 'FAIL' END);

SET @n = (SELECT COUNT(*) FROM dbo.Users WHERE CAST(PasswordEnc AS VARBINARY(MAX)) = CAST(N'Admin@123' AS VARBINARY(MAX))
                                          OR CAST(UsernameEnc AS VARBINARY(MAX)) = CAST(N'admin' AS VARBINARY(MAX)));
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('E4','ENC',
  N'No plaintext username/password stored; columns are VARBINARY ciphertext', N'0 plaintext',
  CONCAT(@n, N' plaintext'), CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END);

EXEC sys.sp_set_session_context N'srms_level', 3;
BEGIN TRY
    UPDATE dbo.Course SET PublicInfo = N'leaked grade: 91' WHERE CourseID = 1;
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('F2','FLOW',
  N'Trigger: a Secret session writing Unclassified Course data is rolled back', N'Error 50040', @msg,
  CASE WHEN @err = 50040 THEN 'PASS' ELSE 'FAIL' END);

BEGIN TRY
    UPDATE dbo.Grades SET Published = 1, ClearanceLevel = 2 WHERE CourseID = 2;
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); END CATCH
EXEC sys.sp_set_session_context N'srms_level', NULL;
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('F3','FLOW',
  N'Trigger: Secret grades cannot be relabelled Confidential outside the publish procedure', N'Error 50040', @msg,
  CASE WHEN @err = 50040 THEN 'PASS' ELSE 'FAIL' END);

DELETE @mg;
EXECUTE AS USER = 'app_instructor'; EXEC api.usp_Grade_Publish @tInstr, 2; REVERT;
EXECUTE AS USER = 'app_student'; INSERT @mg EXEC api.usp_MyGrades @tStud; REVERT;
SET @n = (SELECT COUNT(*) FROM @mg);
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('F4','FLOW',
  N'Audited publish (trusted declassification S -> C) makes the grade visible to the student', N'2 rows',
  CONCAT(@n, N' row(s)'), CASE WHEN @n = 2 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @i INT = 0;
WHILE @i < 5
BEGIN
    BEGIN TRY EXECUTE AS USER = 'app_gateway'; EXEC api.usp_Login N'ziad', N'bad-pass'; REVERT; END TRY
    BEGIN CATCH WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
    SET @i += 1;
END
DECLARE @l TABLE (SessionToken UNIQUEIDENTIFIER, Role NVARCHAR(20), ClearanceLevel INT, ClearanceName NVARCHAR(20), DisplayName NVARCHAR(100));
BEGIN TRY
    EXECUTE AS USER = 'app_gateway'; INSERT @l EXEC api.usp_Login N'ziad', N'Stud@123'; REVERT;
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('A5','AUTH',
  N'Account is locked for 5 minutes after 5 failed logins', N'Error 50002', @msg, CASE WHEN @err = 50002 THEN 'PASS' ELSE 'FAIL' END);

DECLARE @zid INT = (SELECT UserID FROM dbo.Users WHERE StudentID = 6);
EXECUTE AS USER = 'app_admin'; EXEC api.usp_Admin_UpdateUser @tAdmin, @zid, N'Student', 2, 1, 1; REVERT;
DELETE @l;
BEGIN TRY
    EXECUTE AS USER = 'app_gateway'; INSERT @l EXEC api.usp_Login N'ziad', N'Stud@123'; REVERT;
    SELECT @err = 0, @msg = N'Succeeded';
END TRY
BEGIN CATCH SELECT @err = ERROR_NUMBER(), @msg = CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()); WHILE USER_NAME() <> N'dbo' REVERT; END CATCH
INSERT #R (ID, Model, TestCase, Expected, Actual, Result) VALUES ('A6','AUTH',
  N'After an Admin unlock the user can log in again', N'Success', @msg, CASE WHEN @err = 0 THEN 'PASS' ELSE 'FAIL' END);

INSERT #R (ID, Model, TestCase, Expected, Actual, Result)
SELECT 'F5','AUDIT', N'Denied operations are recorded in sec.AuditLog per security model', N'> 0 per model',
       STRING_AGG(CONCAT(Model, N'=', n), N', '), CASE WHEN COUNT(*) >= 5 THEN 'PASS' ELSE 'FAIL' END
FROM (SELECT Model, COUNT(*) AS n FROM sec.AuditLog WHERE Outcome = 'DENIED' GROUP BY Model) x;

UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE EndedAt IS NULL;
GO
SELECT ID, Model, Result, TestCase, Expected, Actual FROM #R ORDER BY Ord;
SELECT COUNT(*) AS Tests, SUM(CASE WHEN Result = 'PASS' THEN 1 ELSE 0 END) AS Passed,
       SUM(CASE WHEN Result = 'FAIL' THEN 1 ELSE 0 END) AS Failed FROM #R;
GO
