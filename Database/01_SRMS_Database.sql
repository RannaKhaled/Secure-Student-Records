SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO
USE master;
GO
IF DB_ID(N'SRMS') IS NOT NULL
BEGIN
    ALTER DATABASE SRMS SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE SRMS;
END
GO
CREATE DATABASE SRMS;
GO
ALTER DATABASE SRMS SET AUTO_CLOSE OFF;
GO
USE SRMS;
GO
CREATE SCHEMA sec AUTHORIZATION dbo;
GO
CREATE SCHEMA api AUTHORIZATION dbo;
GO

CREATE CERTIFICATE SRMS_EncCert
    ENCRYPTION BY PASSWORD = N'$(EncPassword)'
    WITH SUBJECT = N'SRMS data-encryption certificate', EXPIRY_DATE = '2035-12-31';
CREATE SYMMETRIC KEY SRMS_DataKey
    WITH ALGORITHM = AES_256
    ENCRYPTION BY CERTIFICATE SRMS_EncCert;
GO

CREATE TABLE sec.SecurityLevel (
    Level INT          NOT NULL CONSTRAINT PK_SecurityLevel PRIMARY KEY CHECK (Level BETWEEN 1 AND 4),
    Name  NVARCHAR(20) NOT NULL CONSTRAINT UQ_SecurityLevel_Name UNIQUE
);
INSERT sec.SecurityLevel VALUES (1,N'Unclassified'),(2,N'Confidential'),(3,N'Secret'),(4,N'Top Secret');

CREATE TABLE sec.RoleClearance (
    Role             NVARCHAR(20) NOT NULL CONSTRAINT PK_RoleClearance PRIMARY KEY,
    SqlRole          SYSNAME      NOT NULL UNIQUE,
    ProxyUser        SYSNAME      NOT NULL UNIQUE,
    MinClearance     INT          NOT NULL REFERENCES sec.SecurityLevel(Level),
    MaxClearance     INT          NOT NULL REFERENCES sec.SecurityLevel(Level),
    DefaultClearance INT          NOT NULL REFERENCES sec.SecurityLevel(Level)
);
INSERT sec.RoleClearance VALUES
 (N'Admin',      N'Admin',      N'app_admin',      4,4,4),
 (N'Instructor', N'Instructor', N'app_instructor', 3,3,3),
 (N'TA',         N'TA',         N'app_ta',         2,3,2),
 (N'Student',    N'Student',    N'app_student',    2,2,2),
 (N'Guest',      N'GuestRole',      N'app_guest',      1,1,1);

CREATE TABLE sec.RoleUpgradePath (
    FromRole NVARCHAR(20) NOT NULL CONSTRAINT FK_UpgradePath_From REFERENCES sec.RoleClearance(Role),
    ToRole   NVARCHAR(20) NOT NULL CONSTRAINT FK_UpgradePath_To   REFERENCES sec.RoleClearance(Role),
    CONSTRAINT PK_RoleUpgradePath PRIMARY KEY (FromRole, ToRole),
    CONSTRAINT CK_RoleUpgradePath CHECK (FromRole <> ToRole AND ToRole <> N'Admin')
);
INSERT sec.RoleUpgradePath (FromRole, ToRole) VALUES (N'Student', N'TA'), (N'TA', N'Instructor');

CREATE TABLE sec.DataLabel (
    ObjectName SYSNAME       NOT NULL,
    ColumnName SYSNAME       NOT NULL CONSTRAINT DF_DataLabel_Col DEFAULT N'*',
    Level      INT           NOT NULL REFERENCES sec.SecurityLevel(Level),
    Note       NVARCHAR(200) NULL,
    CONSTRAINT PK_DataLabel PRIMARY KEY (ObjectName, ColumnName)
);
INSERT sec.DataLabel (ObjectName, ColumnName, Level, Note) VALUES
 (N'Course',             N'*',            1, N'Public course catalogue'),
 (N'Student',            N'*',            2, N'Student profiles'),
 (N'Student',            N'StudentNoEnc', 2, N'AES-256 encrypted'),
 (N'Student',            N'PhoneEnc',     2, N'AES-256 encrypted'),
 (N'Instructor',         N'*',            2, N'Instructor profiles'),
 (N'Staff',              N'*',            2, N'TA / Admin profiles'),
 (N'Enrollment',         N'*',            2, N'Who studies what'),
 (N'TA_Assignment',      N'*',            2, N'Which TA assists which course'),
 (N'Teaching',           N'*',            2, N'Which instructor teaches which course'),
 (N'Attendance',         N'*',            2, N'Attendance rows'),
 (N'Attendance',         N'DateRecorded', 3, N'Column-level label: audit timestamp is Secret'),
 (N'Grades',             N'*',            3, N'Unpublished grades are Secret; publishing declassifies the row to Confidential'),
 (N'Grades',             N'GradeEnc',     3, N'AES-256 encrypted, bound to (student,course) authenticator'),
 (N'DisciplinaryRecord', N'*',            4, N'Top Secret, AES-256 encrypted'),
 (N'Users',              N'*',            4, N'Credentials; username & password encrypted'),
 (N'RoleRequest',        N'*',            2, N'Part B: role upgrade requests (the requester''s own data)'),
 (N'AuditLog',           N'*',            4, N'Security audit trail');
GO

CREATE TABLE dbo.Student (
    StudentID      INT IDENTITY(1,1) CONSTRAINT PK_Student PRIMARY KEY,
    StudentNoEnc   VARBINARY(256) NOT NULL,
    StudentNoHash  VARBINARY(32)  NOT NULL CONSTRAINT UQ_Student_No UNIQUE,
    FullName       NVARCHAR(100)  NOT NULL,
    Email          NVARCHAR(100)  NOT NULL CONSTRAINT UQ_Student_Email UNIQUE
                   CONSTRAINT CK_Student_Email CHECK (Email LIKE N'%_@_%._%'),
    PhoneEnc       VARBINARY(256) NULL,
    DOB            DATE           NOT NULL,
    Department     NVARCHAR(50)   NOT NULL,
    ClearanceLevel INT            NOT NULL CONSTRAINT DF_Student_Lvl DEFAULT 2
                   CONSTRAINT FK_Student_Lvl REFERENCES sec.SecurityLevel(Level)
);

CREATE TABLE dbo.Instructor (
    InstructorID   INT IDENTITY(1,1) CONSTRAINT PK_Instructor PRIMARY KEY,
    FullName       NVARCHAR(100)  NOT NULL,
    Email          NVARCHAR(100)  NOT NULL CONSTRAINT UQ_Instructor_Email UNIQUE
                   CONSTRAINT CK_Instructor_Email CHECK (Email LIKE N'%_@_%._%'),
    PhoneEnc       VARBINARY(256) NULL,
    ClearanceLevel INT            NOT NULL CONSTRAINT DF_Instructor_Lvl DEFAULT 2
                   CONSTRAINT FK_Instructor_Lvl REFERENCES sec.SecurityLevel(Level)
);

CREATE TABLE dbo.Staff (
    StaffID        INT IDENTITY(1,1) CONSTRAINT PK_Staff PRIMARY KEY,
    StaffType      NVARCHAR(10)   NOT NULL CONSTRAINT CK_Staff_Type CHECK (StaffType IN (N'TA', N'Admin')),
    FullName       NVARCHAR(100)  NOT NULL,
    Email          NVARCHAR(100)  NOT NULL CONSTRAINT UQ_Staff_Email UNIQUE
                   CONSTRAINT CK_Staff_Email CHECK (Email LIKE N'%_@_%._%'),
    PhoneEnc       VARBINARY(256) NULL,
    ClearanceLevel INT            NOT NULL CONSTRAINT DF_Staff_Lvl DEFAULT 2
                   CONSTRAINT FK_Staff_Lvl REFERENCES sec.SecurityLevel(Level)
);

CREATE TABLE dbo.Course (
    CourseID       INT IDENTITY(1,1) CONSTRAINT PK_Course PRIMARY KEY,
    CourseName     NVARCHAR(100) NOT NULL CONSTRAINT UQ_Course_Name UNIQUE,
    Description    NVARCHAR(MAX) NULL,
    PublicInfo     NVARCHAR(MAX) NULL,
    ClearanceLevel INT NOT NULL CONSTRAINT DF_Course_Lvl DEFAULT 1
                   CONSTRAINT FK_Course_Lvl REFERENCES sec.SecurityLevel(Level)
);

CREATE TABLE dbo.Teaching (
    CourseID       INT NOT NULL CONSTRAINT PK_Teaching PRIMARY KEY
                   CONSTRAINT FK_Teach_Course REFERENCES dbo.Course(CourseID),
    InstructorID   INT NOT NULL CONSTRAINT FK_Teach_Instructor REFERENCES dbo.Instructor(InstructorID),
    ClearanceLevel INT NOT NULL CONSTRAINT DF_Teach_Lvl DEFAULT 2
                   CONSTRAINT FK_Teach_Lvl REFERENCES sec.SecurityLevel(Level)
);

CREATE TABLE dbo.Enrollment (
    StudentID      INT  NOT NULL CONSTRAINT FK_Enr_Student REFERENCES dbo.Student(StudentID),
    CourseID       INT  NOT NULL CONSTRAINT FK_Enr_Course  REFERENCES dbo.Course(CourseID),
    EnrolledOn     DATE NOT NULL CONSTRAINT DF_Enr_On DEFAULT CAST(GETDATE() AS DATE),
    ClearanceLevel INT  NOT NULL CONSTRAINT DF_Enr_Lvl DEFAULT 2
                   CONSTRAINT FK_Enr_Lvl REFERENCES sec.SecurityLevel(Level),
    CONSTRAINT PK_Enrollment PRIMARY KEY (StudentID, CourseID)
);

CREATE TABLE dbo.TA_Assignment (
    StaffID        INT NOT NULL CONSTRAINT FK_TAA_Staff  REFERENCES dbo.Staff(StaffID),
    CourseID       INT NOT NULL CONSTRAINT FK_TAA_Course REFERENCES dbo.Course(CourseID),
    ClearanceLevel INT NOT NULL CONSTRAINT DF_TAA_Lvl DEFAULT 2
                   CONSTRAINT FK_TAA_Lvl REFERENCES sec.SecurityLevel(Level),
    CONSTRAINT PK_TA_Assignment PRIMARY KEY (StaffID, CourseID)
);

CREATE TABLE dbo.Grades (
    GradeID        INT IDENTITY(1,1) CONSTRAINT PK_Grades PRIMARY KEY,
    StudentID      INT            NOT NULL,
    CourseID       INT            NOT NULL,
    GradeEnc       VARBINARY(256) NOT NULL,
    DateEntered    DATETIME       NOT NULL CONSTRAINT DF_Grades_Date DEFAULT GETDATE(),
    EnteredBy      INT            NULL,
    Published      BIT            NOT NULL CONSTRAINT DF_Grades_Pub DEFAULT 0,
    ClearanceLevel INT            NOT NULL CONSTRAINT DF_Grades_Lvl DEFAULT 3
                   CONSTRAINT FK_Grades_Lvl REFERENCES sec.SecurityLevel(Level),
    CONSTRAINT UQ_Grades UNIQUE (StudentID, CourseID),
    CONSTRAINT FK_Grades_Enrollment FOREIGN KEY (StudentID, CourseID) REFERENCES dbo.Enrollment(StudentID, CourseID),
    CONSTRAINT CK_Grades_Label CHECK ((Published = 0 AND ClearanceLevel = 3) OR (Published = 1 AND ClearanceLevel = 2))
);

CREATE TABLE dbo.Attendance (
    AttendanceID   INT IDENTITY(1,1) CONSTRAINT PK_Attendance PRIMARY KEY,
    StudentID      INT      NOT NULL,
    CourseID       INT      NOT NULL,
    SessionDate    DATE     NOT NULL,
    Status         BIT      NOT NULL,
    DateRecorded   DATETIME NOT NULL CONSTRAINT DF_Att_Date DEFAULT GETDATE(),
    RecordedBy     INT      NULL,
    ClearanceLevel INT      NOT NULL CONSTRAINT DF_Att_Lvl DEFAULT 2
                   CONSTRAINT FK_Att_Lvl REFERENCES sec.SecurityLevel(Level),
    CONSTRAINT UQ_Attendance UNIQUE (StudentID, CourseID, SessionDate),
    CONSTRAINT FK_Att_Enrollment FOREIGN KEY (StudentID, CourseID) REFERENCES dbo.Enrollment(StudentID, CourseID)
);

CREATE TABLE dbo.DisciplinaryRecord (
    RecordID       INT IDENTITY(1,1) CONSTRAINT PK_Disciplinary PRIMARY KEY,
    StudentID      INT            NOT NULL CONSTRAINT FK_Disc_Student REFERENCES dbo.Student(StudentID),
    IncidentDate   DATE           NOT NULL,
    DescriptionEnc VARBINARY(MAX) NOT NULL,
    RecordedBy     INT            NULL,
    ClearanceLevel INT            NOT NULL CONSTRAINT DF_Disc_Lvl DEFAULT 4
                   CONSTRAINT FK_Disc_Lvl REFERENCES sec.SecurityLevel(Level)
);

CREATE TABLE dbo.Users (
    UserID         INT IDENTITY(1,1) CONSTRAINT PK_Users PRIMARY KEY,
    UsernameHash   VARBINARY(32)  NOT NULL CONSTRAINT UQ_Users_Username UNIQUE,
    UsernameEnc    VARBINARY(256) NOT NULL,
    PasswordSalt   VARBINARY(16)  NOT NULL,
    PasswordEnc    VARBINARY(256) NOT NULL,
    Role           NVARCHAR(20)   NOT NULL CONSTRAINT FK_Users_Role REFERENCES sec.RoleClearance(Role),
    ClearanceLevel INT            NOT NULL CONSTRAINT FK_Users_Lvl REFERENCES sec.SecurityLevel(Level),
    StudentID      INT NULL CONSTRAINT FK_Users_Student    REFERENCES dbo.Student(StudentID),
    InstructorID   INT NULL CONSTRAINT FK_Users_Instructor REFERENCES dbo.Instructor(InstructorID),
    StaffID        INT NULL CONSTRAINT FK_Users_Staff      REFERENCES dbo.Staff(StaffID),
    IsActive       BIT      NOT NULL CONSTRAINT DF_Users_Active DEFAULT 1,
    FailedAttempts INT      NOT NULL CONSTRAINT DF_Users_Failed DEFAULT 0,
    LockedUntil    DATETIME NULL,
    CreatedAt      DATETIME NOT NULL CONSTRAINT DF_Users_Created DEFAULT GETDATE(),
    CONSTRAINT CK_Users_OneProfile CHECK (
        (CASE WHEN StudentID    IS NULL THEN 0 ELSE 1 END) +
        (CASE WHEN InstructorID IS NULL THEN 0 ELSE 1 END) +
        (CASE WHEN StaffID      IS NULL THEN 0 ELSE 1 END) <= 1)
);
CREATE UNIQUE INDEX UX_Users_Student    ON dbo.Users(StudentID)    WHERE StudentID    IS NOT NULL;
CREATE UNIQUE INDEX UX_Users_Instructor ON dbo.Users(InstructorID) WHERE InstructorID IS NOT NULL;
CREATE UNIQUE INDEX UX_Users_Staff      ON dbo.Users(StaffID)      WHERE StaffID      IS NOT NULL;

CREATE TABLE dbo.RoleRequest (
    RequestID      INT IDENTITY(1,1) CONSTRAINT PK_RoleRequest PRIMARY KEY,
    UserID         INT            NOT NULL CONSTRAINT FK_RoleReq_User REFERENCES dbo.Users(UserID),
    CurrentRole    NVARCHAR(20)   NOT NULL,
    RequestedRole  NVARCHAR(20)   NOT NULL,
    Reason         NVARCHAR(500)  NOT NULL CONSTRAINT CK_RoleReq_Reason CHECK (LEN(Reason) >= 10),
    Comments       NVARCHAR(500)  NULL,
    Status         NVARCHAR(10)   NOT NULL CONSTRAINT DF_RoleReq_Status DEFAULT N'Pending'
                   CONSTRAINT CK_RoleReq_Status CHECK (Status IN (N'Pending', N'Approved', N'Denied')),
    SubmittedAt    DATETIME       NOT NULL CONSTRAINT DF_RoleReq_Submitted DEFAULT GETDATE(),
    DecidedBy      INT            NULL CONSTRAINT FK_RoleReq_DecidedBy REFERENCES dbo.Users(UserID),
    DecidedAt      DATETIME       NULL,
    DecisionNote   NVARCHAR(300)  NULL,
    ClearanceLevel INT            NOT NULL CONSTRAINT DF_RoleReq_Lvl DEFAULT 2
                   CONSTRAINT FK_RoleReq_Lvl REFERENCES sec.SecurityLevel(Level),
    CONSTRAINT FK_RoleReq_Path FOREIGN KEY (CurrentRole, RequestedRole) REFERENCES sec.RoleUpgradePath(FromRole, ToRole),
    CONSTRAINT CK_RoleReq_Decision CHECK ((Status = N'Pending' AND DecidedBy IS NULL AND DecidedAt IS NULL)
                                       OR (Status <> N'Pending' AND DecidedBy IS NOT NULL AND DecidedAt IS NOT NULL)),
    CONSTRAINT CK_RoleReq_NotSelf CHECK (DecidedBy IS NULL OR DecidedBy <> UserID)
);
CREATE UNIQUE INDEX UX_RoleRequest_OnePending ON dbo.RoleRequest(UserID) WHERE Status = N'Pending';

CREATE TABLE sec.UserSession (
    SessionToken UNIQUEIDENTIFIER NOT NULL CONSTRAINT PK_UserSession PRIMARY KEY,
    UserID       INT          NOT NULL REFERENCES dbo.Users(UserID),
    Role         NVARCHAR(20) NOT NULL,
    Clearance    INT          NOT NULL,
    SessionLevel INT          NOT NULL,
    CreatedAt    DATETIME     NOT NULL DEFAULT GETDATE(),
    LastSeen     DATETIME     NOT NULL DEFAULT GETDATE(),
    ExpiresAt    DATETIME     NOT NULL,
    EndedAt      DATETIME     NULL,
    CONSTRAINT CK_Session_Level CHECK (SessionLevel BETWEEN 1 AND Clearance)
);

CREATE TABLE sec.AuditLog (
    AuditID    BIGINT IDENTITY(1,1) CONSTRAINT PK_AuditLog PRIMARY KEY,
    EventTime  DATETIME      NOT NULL CONSTRAINT DF_Audit_Time DEFAULT GETDATE(),
    UserID     INT           NULL,
    Role       NVARCHAR(20)  NULL,
    DbUser     SYSNAME       NOT NULL CONSTRAINT DF_Audit_DbUser DEFAULT USER_NAME(),
    Model      VARCHAR(12)   NOT NULL,
    Action     NVARCHAR(60)  NOT NULL,
    ObjectName NVARCHAR(60)  NULL,
    Outcome    VARCHAR(10)   NOT NULL,
    Detail     NVARCHAR(400) NULL
);
GO

CREATE FUNCTION sec.fn_LevelName (@Level INT) RETURNS NVARCHAR(20)
AS BEGIN RETURN (SELECT Name FROM sec.SecurityLevel WHERE Level = @Level); END
GO
CREATE FUNCTION sec.fn_HashUsername (@Username NVARCHAR(50)) RETURNS VARBINARY(32)
AS BEGIN RETURN HASHBYTES('SHA2_256', LOWER(LTRIM(RTRIM(@Username)))); END
GO
CREATE FUNCTION sec.fn_HashPassword (@Password NVARCHAR(128), @Salt VARBINARY(16)) RETURNS VARBINARY(64)
AS
BEGIN
    DECLARE @h VARBINARY(64) = HASHBYTES('SHA2_512', @Salt + CAST(@Password AS VARBINARY(256)));
    DECLARE @i INT = 1;
    WHILE @i < 10000 BEGIN SET @h = HASHBYTES('SHA2_512', @h + @Salt); SET @i += 1; END
    RETURN @h;
END
GO
CREATE FUNCTION sec.fn_GradeAuth (@StudentID INT, @CourseID INT) RETURNS SYSNAME
AS BEGIN RETURN CONCAT(N'grade:', @StudentID, N':', @CourseID); END
GO
CREATE FUNCTION sec.fn_UserAuth (@UsernameHash VARBINARY(32)) RETURNS SYSNAME
AS BEGIN RETURN CONVERT(NVARCHAR(64), @UsernameHash, 2); END
GO
CREATE FUNCTION sec.fn_PasswordPolicyError (@Password NVARCHAR(128)) RETURNS NVARCHAR(200)
AS
BEGIN
    IF @Password IS NULL OR LEN(@Password) < 8 RETURN N'Password must be at least 8 characters.';
    IF @Password COLLATE Latin1_General_BIN NOT LIKE N'%[A-Z]%'      RETURN N'Password needs an upper-case letter.';
    IF @Password COLLATE Latin1_General_BIN NOT LIKE N'%[a-z]%'      RETURN N'Password needs a lower-case letter.';
    IF @Password COLLATE Latin1_General_BIN NOT LIKE N'%[0-9]%'      RETURN N'Password needs a digit.';
    IF @Password COLLATE Latin1_General_BIN NOT LIKE N'%[^A-Za-z0-9]%' RETURN N'Password needs a symbol.';
    RETURN NULL;
END
GO
CREATE FUNCTION sec.fn_CanAccessCourse (@UserID INT, @Role NVARCHAR(20), @CourseID INT) RETURNS BIT
AS
BEGIN
    IF @Role = N'Admin' AND EXISTS (SELECT 1 FROM dbo.Course WHERE CourseID = @CourseID) RETURN 1;
    IF @Role = N'Instructor' AND EXISTS (SELECT 1 FROM dbo.Teaching t JOIN dbo.Users u ON u.InstructorID = t.InstructorID
                                         WHERE u.UserID = @UserID AND t.CourseID = @CourseID) RETURN 1;
    IF @Role = N'TA' AND EXISTS (SELECT 1 FROM dbo.TA_Assignment t JOIN dbo.Users u ON u.StaffID = t.StaffID
                                 WHERE u.UserID = @UserID AND t.CourseID = @CourseID) RETURN 1;
    IF @Role = N'Student' AND EXISTS (SELECT 1 FROM dbo.Enrollment e JOIN dbo.Users u ON u.StudentID = e.StudentID
                                      WHERE u.UserID = @UserID AND e.CourseID = @CourseID) RETURN 1;
    RETURN 0;
END
GO
CREATE FUNCTION sec.fn_FlowCheck (@Object SYSNAME, @MinNewLevel INT, @Downgrade BIT) RETURNS NVARCHAR(400)
AS
BEGIN
    DECLARE @lvl INT = TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level'));
    DECLARE @declassify INT = ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_declassify')), 0);
    DECLARE @trusted INT = ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_trusted')), 0);

    IF @lvl IS NULL
        RETURN CASE WHEN IS_MEMBER(N'db_owner') = 1 THEN NULL
                    ELSE CONCAT(N'Flow control: write to ', @Object, N' without an authorised security session is blocked.') END;
    IF @declassify = 1 RETURN NULL;
    IF @trusted = 1 AND @lvl = 4 AND @Object IN (N'RoleRequest', N'Staff', N'Instructor') RETURN NULL;
    IF @MinNewLevel < @lvl
        RETURN CONCAT(N'Flow control: downward flow blocked - a ', sec.fn_LevelName(@lvl),
                      N' session cannot write ', sec.fn_LevelName(@MinNewLevel), N' data in ', @Object, N'.');
    IF @Downgrade = 1
        RETURN CONCAT(N'Flow control: lowering the classification of existing ', @Object, N' records is blocked.');
    RETURN NULL;
END
GO

CREATE VIEW dbo.vw_MLS_Course AS
SELECT CourseID, CourseName, Description, PublicInfo, ClearanceLevel
FROM dbo.Course
WHERE ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_MLS_Student AS
SELECT StudentID,
       CONVERT(NVARCHAR(20), DecryptByKey(StudentNoEnc)) AS StudentNo,
       FullName, Email,
       CONVERT(NVARCHAR(20), DecryptByKey(PhoneEnc))     AS Phone,
       DOB, Department, ClearanceLevel
FROM dbo.Student
WHERE ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_MLS_Grades AS
SELECT GradeID, StudentID, CourseID,
       TRY_CONVERT(DECIMAL(5,2), CONVERT(NVARCHAR(10),
           DecryptByKey(GradeEnc, 1, sec.fn_GradeAuth(StudentID, CourseID)))) AS Grade,
       DateEntered, EnteredBy, Published, ClearanceLevel
FROM dbo.Grades
WHERE ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_MLS_Attendance AS
SELECT AttendanceID, StudentID, CourseID, SessionDate, Status,
       CASE WHEN ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0) >= 3 THEN DateRecorded END AS DateRecorded,
       ClearanceLevel
FROM dbo.Attendance
WHERE ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_MLS_Disciplinary AS
SELECT RecordID, StudentID, IncidentDate,
       CONVERT(NVARCHAR(500), DecryptByKey(DescriptionEnc)) AS Description,
       RecordedBy, ClearanceLevel
FROM dbo.DisciplinaryRecord
WHERE ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_MLS_RoleRequest AS
SELECT RequestID, UserID, CurrentRole, RequestedRole, Reason, Comments, Status,
       SubmittedAt, DecidedBy, DecidedAt, DecisionNote, ClearanceLevel
FROM dbo.RoleRequest
WHERE ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_Public_Course AS
SELECT CourseID, CourseName, PublicInfo FROM dbo.Course WHERE ClearanceLevel = 1;
GO
CREATE VIEW dbo.vw_TA_Students AS
SELECT s.StudentID, s.FullName, s.Email, s.Department, c.CourseID, c.CourseName
FROM dbo.Student s
JOIN dbo.Enrollment    e ON e.StudentID = s.StudentID
JOIN dbo.TA_Assignment t ON t.CourseID  = e.CourseID
JOIN dbo.Users         u ON u.StaffID   = t.StaffID
JOIN dbo.Course        c ON c.CourseID  = e.CourseID
WHERE u.UserID = TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_uid'))
  AND s.ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0)
  AND e.ClearanceLevel <= ISNULL(TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_level')), 0);
GO
CREATE VIEW dbo.vw_TA_Attendance AS
SELECT a.AttendanceID, a.CourseID, c.CourseName, a.StudentID, s.FullName AS StudentName, a.SessionDate,
       CASE a.Status WHEN 1 THEN N'Present' ELSE N'Absent' END AS Status
FROM dbo.vw_MLS_Attendance a
JOIN dbo.TA_Assignment t ON t.CourseID  = a.CourseID
JOIN dbo.Users         u ON u.StaffID   = t.StaffID
JOIN dbo.Course        c ON c.CourseID  = a.CourseID
JOIN dbo.Student       s ON s.StudentID = a.StudentID
WHERE u.UserID = TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_uid'));
GO
CREATE VIEW dbo.vw_Student_MyProfile AS
SELECT s.StudentID, s.StudentNo, s.FullName, s.Email, s.Phone, s.DOB, s.Department
FROM dbo.vw_MLS_Student s
JOIN dbo.Users u ON u.StudentID = s.StudentID
WHERE u.UserID = TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_uid'));
GO
CREATE VIEW dbo.vw_Student_MyAttendance AS
SELECT a.CourseID, c.CourseName, a.SessionDate,
       CASE a.Status WHEN 1 THEN N'Present' ELSE N'Absent' END AS Status
FROM dbo.vw_MLS_Attendance a
JOIN dbo.Users  u ON u.StudentID = a.StudentID
JOIN dbo.Course c ON c.CourseID  = a.CourseID
WHERE u.UserID = TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_uid'));
GO
CREATE VIEW dbo.vw_Student_MyGrades AS
SELECT g.CourseID, c.CourseName, g.Grade
FROM dbo.vw_MLS_Grades g
JOIN dbo.Users  u ON u.StudentID = g.StudentID
JOIN dbo.Course c ON c.CourseID  = g.CourseID
WHERE u.UserID = TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_uid')) AND g.Published = 1;
GO

DECLARE @t TABLE (Tbl SYSNAME, JoinCond NVARCHAR(200));
INSERT @t VALUES
 (N'Student',            N'i.StudentID = d.StudentID'),
 (N'Instructor',         N'i.InstructorID = d.InstructorID'),
 (N'Staff',              N'i.StaffID = d.StaffID'),
 (N'Course',             N'i.CourseID = d.CourseID'),
 (N'Enrollment',         N'i.StudentID = d.StudentID AND i.CourseID = d.CourseID'),
 (N'TA_Assignment',      N'i.StaffID = d.StaffID AND i.CourseID = d.CourseID'),
 (N'Teaching',           N'i.CourseID = d.CourseID'),
 (N'Grades',             N'i.GradeID = d.GradeID'),
 (N'Attendance',         N'i.AttendanceID = d.AttendanceID'),
 (N'DisciplinaryRecord', N'i.RecordID = d.RecordID'),
 (N'RoleRequest',        N'i.RequestID = d.RequestID');
DECLARE @tbl SYSNAME, @join NVARCHAR(200), @sql NVARCHAR(MAX);
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT Tbl, JoinCond FROM @t;
OPEN c; FETCH NEXT FROM c INTO @tbl, @join;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = N'
CREATE TRIGGER dbo.trg_Flow_' + @tbl + N' ON dbo.' + QUOTENAME(@tbl) + N' AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    DECLARE @minNew INT = (SELECT MIN(ClearanceLevel) FROM inserted);
    DECLARE @down BIT = CASE WHEN EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON ' + @join + N'
                                          WHERE i.ClearanceLevel < d.ClearanceLevel) THEN 1 ELSE 0 END;
    DECLARE @err NVARCHAR(400) = sec.fn_FlowCheck(N''' + @tbl + N''', @minNew, @down);
    IF @err IS NOT NULL
    BEGIN
        ROLLBACK TRANSACTION;
        INSERT sec.AuditLog (UserID, Model, Action, ObjectName, Outcome, Detail)
        VALUES (TRY_CONVERT(INT, SESSION_CONTEXT(N''srms_uid'')), ''FLOW'', N''WRITE'', N''' + @tbl + N''', ''DENIED'', @err);
        THROW 50040, @err, 1;
    END
END';
    EXEC (@sql);
    FETCH NEXT FROM c INTO @tbl, @join;
END
CLOSE c; DEALLOCATE c;
GO
CREATE TRIGGER dbo.trg_Flow_Users ON dbo.Users AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @err NVARCHAR(400) = sec.fn_FlowCheck(N'Users', 4, 0);
    IF @err IS NOT NULL
    BEGIN
        ROLLBACK TRANSACTION;
        INSERT sec.AuditLog (UserID, Model, Action, ObjectName, Outcome, Detail)
        VALUES (TRY_CONVERT(INT, SESSION_CONTEXT(N'srms_uid')), 'FLOW', N'WRITE', N'Users', 'DENIED', @err);
        THROW 50040, @err, 1;
    END
END
GO

CREATE PROCEDURE sec.usp_OpenDataKey
AS
    OPEN SYMMETRIC KEY SRMS_DataKey DECRYPTION BY CERTIFICATE SRMS_EncCert WITH PASSWORD = N'$(EncPassword)';
GO
CREATE PROCEDURE sec.usp_Audit
    @UserID INT, @Role NVARCHAR(20), @Model VARCHAR(12), @Action NVARCHAR(60),
    @ObjectName NVARCHAR(60), @Outcome VARCHAR(10), @Detail NVARCHAR(400) = NULL
AS
    INSERT sec.AuditLog (UserID, Role, Model, Action, ObjectName, Outcome, Detail)
    VALUES (@UserID, @Role, @Model, @Action, @ObjectName, @Outcome, @Detail);
GO
CREATE PROCEDURE sec.usp_Authorize
    @Token UNIQUEIDENTIFIER, @AllowedRoles NVARCHAR(100), @Action NVARCHAR(60), @ObjectName NVARCHAR(60),
    @UserID INT OUTPUT, @Role NVARCHAR(20) OUTPUT, @Level INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @UserID = NULL, @Role = NULL, @Level = NULL;

    SELECT @UserID = s.UserID, @Role = s.Role, @Level = s.SessionLevel
    FROM sec.UserSession s
    JOIN dbo.Users u ON u.UserID = s.UserID
    WHERE s.SessionToken = @Token AND s.EndedAt IS NULL AND s.ExpiresAt > GETDATE() AND u.IsActive = 1;

    IF @UserID IS NULL
    BEGIN
        EXEC sec.usp_Audit NULL, NULL, 'AUTH', @Action, @ObjectName, 'DENIED', N'Invalid or expired session token';
        THROW 50001, N'Your session is invalid or has expired. Please log in again.', 1;
    END

    DECLARE @sqlRole SYSNAME = (SELECT SqlRole FROM sec.RoleClearance WHERE Role = @Role);
    IF ISNULL(IS_MEMBER(@sqlRole), 0) <> 1
    BEGIN
        DECLARE @d1 NVARCHAR(400) = CONCAT(N'Session role ', @Role, N' used from database principal ', USER_NAME(), N' (not a member of ', @sqlRole, N')');
        EXEC sec.usp_Audit @UserID, @Role, 'RBAC', @Action, @ObjectName, 'DENIED', @d1;
        THROW 50011, N'Access denied (RBAC): the session role does not match the SQL role of this connection.', 1;
    END

    IF NOT EXISTS (SELECT 1 FROM STRING_SPLIT(@AllowedRoles, N',') WHERE LTRIM(RTRIM(value)) = @Role)
    BEGIN
        DECLARE @d2 NVARCHAR(400) = CONCAT(N'Role ', @Role, N' is not permitted to ', @Action);
        EXEC sec.usp_Audit @UserID, @Role, 'RBAC', @Action, @ObjectName, 'DENIED', @d2;
        DECLARE @m2 NVARCHAR(400) = CONCAT(N'Access denied (RBAC): role ', @Role, N' is not permitted to ', @Action, N'.');
        THROW 50010, @m2, 1;
    END

    UPDATE sec.UserSession SET LastSeen = GETDATE(), ExpiresAt = DATEADD(MINUTE, 30, GETDATE())
    WHERE SessionToken = @Token;

    BEGIN TRY
        EXEC sys.sp_set_session_context N'srms_uid',        @UserID;
        EXEC sys.sp_set_session_context N'srms_level',      @Level;
        EXEC sys.sp_set_session_context N'srms_declassify', 0;
        EXEC sys.sp_set_session_context N'srms_trusted',    0;
    END TRY
    BEGIN CATCH
        EXEC sec.usp_Audit @UserID, @Role, 'AUTH', @Action, @ObjectName, 'DENIED', N'Session context was locked by the caller';
        THROW 50001, N'Your session is invalid or has expired. Please log in again.', 1;
    END CATCH
END
GO
CREATE PROCEDURE sec.usp_CheckMLS
    @UserID INT, @Role NVARCHAR(20), @Level INT, @Mode CHAR(1), @ObjectLevel INT,
    @Action NVARCHAR(60), @ObjectName NVARCHAR(60)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @msg NVARCHAR(400);
    IF @Mode = 'R' AND @ObjectLevel > @Level
    BEGIN
        SET @msg = CONCAT(N'MLS - No Read Up: your session level (', sec.fn_LevelName(@Level),
                          N') is below the classification of ', @ObjectName, N' (', sec.fn_LevelName(@ObjectLevel), N').');
        EXEC sec.usp_Audit @UserID, @Role, 'MLS', @Action, @ObjectName, 'DENIED', @msg;
        THROW 50020, @msg, 1;
    END
    IF @Mode = 'W' AND @ObjectLevel < @Level
    BEGIN
        SET @msg = CONCAT(N'MLS - No Write Down: a ', sec.fn_LevelName(@Level), N' session cannot write to ',
                          @ObjectName, N' (', sec.fn_LevelName(@ObjectLevel), N'). Lower your session level to ',
                          sec.fn_LevelName(@ObjectLevel), N' to perform this write.');
        EXEC sec.usp_Audit @UserID, @Role, 'MLS', @Action, @ObjectName, 'DENIED', @msg;
        DECLARE @needed TINYINT = @ObjectLevel;
        THROW 50021, @msg, @needed;
    END
END
GO
CREATE PROCEDURE sec.usp_CreateUserCore
    @Username NVARCHAR(50), @Password NVARCHAR(128), @Role NVARCHAR(20), @Clearance INT,
    @StudentID INT = NULL, @InstructorID INT = NULL, @StaffID INT = NULL, @NewUserID INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uh VARBINARY(32) = sec.fn_HashUsername(@Username);
    DECLARE @salt VARBINARY(16) = CRYPT_GEN_RANDOM(16);
    INSERT dbo.Users (UsernameHash, UsernameEnc, PasswordSalt, PasswordEnc, Role, ClearanceLevel, StudentID, InstructorID, StaffID)
    VALUES (@uh,
            EncryptByKey(Key_GUID(N'SRMS_DataKey'), LOWER(LTRIM(RTRIM(@Username)))),
            @salt,
            EncryptByKey(Key_GUID(N'SRMS_DataKey'), sec.fn_HashPassword(@Password, @salt), 1, sec.fn_UserAuth(@uh)),
            @Role, @Clearance, @StudentID, @InstructorID, @StaffID);
    SET @NewUserID = SCOPE_IDENTITY();
END
GO

CREATE PROCEDURE sec.usp_ChangeRole @UserID INT, @NewRole NVARCHAR(20), @Clearance INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sid INT, @iid INT, @stid INT, @name NVARCHAR(100), @email NVARCHAR(100), @phone VARBINARY(256),
            @newSid INT, @newIid INT, @newStid INT;
    SELECT @sid = u.StudentID, @iid = u.InstructorID, @stid = u.StaffID,
           @name  = COALESCE(s.FullName, i.FullName, st.FullName),
           @email = COALESCE(s.Email, i.Email, st.Email),
           @phone = COALESCE(s.PhoneEnc, i.PhoneEnc, st.PhoneEnc)
    FROM dbo.Users u
    LEFT JOIN dbo.Student    s  ON s.StudentID    = u.StudentID
    LEFT JOIN dbo.Instructor i  ON i.InstructorID = u.InstructorID
    LEFT JOIN dbo.Staff      st ON st.StaffID     = u.StaffID
    WHERE u.UserID = @UserID;

    IF @email IS NULL AND @NewRole <> N'Guest'
        THROW 50050, N'This account has no personal profile. Create a new account for the person instead.', 1;

    EXEC sys.sp_set_session_context N'srms_trusted', 1;

    IF @NewRole = N'Student'
    BEGIN
        SET @newSid = (SELECT s.StudentID FROM dbo.Student s
                       WHERE s.Email = @email AND NOT EXISTS (SELECT 1 FROM dbo.Users x WHERE x.StudentID = s.StudentID AND x.UserID <> @UserID));
        IF @newSid IS NULL
            THROW 50050, N'This person has no free student profile. Create a Student profile with the same e-mail first.', 1;
    END
    ELSE IF @NewRole = N'Instructor'
    BEGIN
        SET @newIid = (SELECT i.InstructorID FROM dbo.Instructor i
                       WHERE i.Email = @email AND NOT EXISTS (SELECT 1 FROM dbo.Users x WHERE x.InstructorID = i.InstructorID AND x.UserID <> @UserID));
        IF @newIid IS NULL AND EXISTS (SELECT 1 FROM dbo.Instructor WHERE Email = @email)
            THROW 50050, N'An instructor profile with this e-mail already belongs to another account.', 1;
        IF @newIid IS NULL
        BEGIN
            INSERT dbo.Instructor (FullName, Email, PhoneEnc) VALUES (@name, @email, @phone);
            SET @newIid = SCOPE_IDENTITY();
        END
    END
    ELSE IF @NewRole IN (N'TA', N'Admin')
    BEGIN
        SET @newStid = (SELECT st.StaffID FROM dbo.Staff st
                        WHERE st.Email = @email AND NOT EXISTS (SELECT 1 FROM dbo.Users x WHERE x.StaffID = st.StaffID AND x.UserID <> @UserID));
        IF @newStid IS NULL AND EXISTS (SELECT 1 FROM dbo.Staff WHERE Email = @email)
            THROW 50050, N'A staff profile with this e-mail already belongs to another account.', 1;
        IF @newStid IS NULL
        BEGIN
            INSERT dbo.Staff (StaffType, FullName, Email, PhoneEnc) VALUES (@NewRole, @name, @email, @phone);
            SET @newStid = SCOPE_IDENTITY();
        END
        ELSE
            UPDATE dbo.Staff SET StaffType = @NewRole WHERE StaffID = @newStid AND StaffType <> @NewRole;
    END

    IF @NewRole <> N'TA'         DELETE dbo.TA_Assignment WHERE StaffID = @stid;
    IF @NewRole <> N'Instructor' DELETE dbo.Teaching WHERE InstructorID = @iid;

    UPDATE dbo.Users
    SET Role = @NewRole, ClearanceLevel = @Clearance, StudentID = @newSid, InstructorID = @newIid, StaffID = @newStid
    WHERE UserID = @UserID;

    EXEC sys.sp_set_session_context N'srms_trusted', 0;
END
GO

CREATE PROCEDURE api.usp_Login @Username NVARCHAR(50), @Password NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    EXEC sys.sp_set_session_context N'srms_level', 1;
    DECLARE @uh VARBINARY(32) = sec.fn_HashUsername(@Username);
    DECLARE @uid INT, @salt VARBINARY(16), @enc VARBINARY(256), @role NVARCHAR(20), @clr INT,
            @active BIT, @locked DATETIME, @stored VARBINARY(64), @ok BIT = 0;

    SELECT @uid = UserID, @salt = PasswordSalt, @enc = PasswordEnc, @role = Role,
           @clr = ClearanceLevel, @active = IsActive, @locked = LockedUntil
    FROM dbo.Users WHERE UsernameHash = @uh;

    IF @uid IS NOT NULL AND @active = 1 AND (@locked IS NULL OR @locked < GETDATE())
    BEGIN
        EXEC sec.usp_OpenDataKey;
        SET @stored = CONVERT(VARBINARY(64), DecryptByKey(@enc, 1, sec.fn_UserAuth(@uh)));
        CLOSE SYMMETRIC KEY SRMS_DataKey;
        IF @stored IS NOT NULL AND @stored = sec.fn_HashPassword(@Password, @salt) SET @ok = 1;
    END
    ELSE
        SET @stored = sec.fn_HashPassword(@Password, 0x00);

    IF @ok = 0
    BEGIN
        IF @uid IS NOT NULL
            UPDATE dbo.Users
            SET FailedAttempts = CASE WHEN FailedAttempts + 1 >= 5 THEN 0 ELSE FailedAttempts + 1 END,
                LockedUntil    = CASE WHEN FailedAttempts + 1 >= 5 THEN DATEADD(MINUTE, 5, GETDATE()) ELSE LockedUntil END
            WHERE UserID = @uid;
        DECLARE @d NVARCHAR(400) = CONCAT(N'Failed login for ', LEFT(@Username, 50));
        EXEC sec.usp_Audit @uid, NULL, 'AUTH', N'LOGIN', N'Users', 'DENIED', @d;
        THROW 50002, N'Invalid username or password (or the account is locked / disabled).', 1;
    END

    UPDATE dbo.Users SET FailedAttempts = 0, LockedUntil = NULL WHERE UserID = @uid;

    DECLARE @token UNIQUEIDENTIFIER = CAST(CRYPT_GEN_RANDOM(16) AS UNIQUEIDENTIFIER);
    INSERT sec.UserSession (SessionToken, UserID, Role, Clearance, SessionLevel, ExpiresAt)
    VALUES (@token, @uid, @role, @clr, @clr, DATEADD(MINUTE, 30, GETDATE()));
    EXEC sec.usp_Audit @uid, @role, 'AUTH', N'LOGIN', N'Users', 'ALLOWED', NULL;

    SELECT @token AS SessionToken, @role AS Role, @clr AS ClearanceLevel,
           sec.fn_LevelName(@clr) AS ClearanceName,
           COALESCE(s.FullName, i.FullName, st.FullName, N'Guest') AS DisplayName
    FROM dbo.Users u
    LEFT JOIN dbo.Student    s  ON s.StudentID    = u.StudentID
    LEFT JOIN dbo.Instructor i  ON i.InstructorID = u.InstructorID
    LEFT JOIN dbo.Staff      st ON st.StaffID     = u.StaffID
    WHERE u.UserID = @uid;
END
GO
CREATE PROCEDURE api.usp_Logout @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20);
    UPDATE s SET EndedAt = GETDATE(), @uid = s.UserID, @role = s.Role
    FROM sec.UserSession s JOIN sec.RoleClearance r ON r.Role = s.Role
    WHERE s.SessionToken = @Token AND s.EndedAt IS NULL AND IS_MEMBER(r.SqlRole) = 1;
    IF @uid IS NOT NULL
        EXEC sec.usp_Audit @uid, @role, 'AUTH', N'LOGOUT', N'Session', 'ALLOWED', NULL;
END
GO
CREATE PROCEDURE api.usp_SetSessionLevel @Token UNIQUEIDENTIFIER, @Level INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student,Guest', N'SET_SESSION_LEVEL', N'Session', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    DECLARE @clr INT = (SELECT Clearance FROM sec.UserSession WHERE SessionToken = @Token);
    IF @Level IS NULL OR @Level < 1 OR @Level > @clr
    BEGIN
        DECLARE @m NVARCHAR(300) = CONCAT(N'MLS: session level must be between Unclassified and your clearance (', sec.fn_LevelName(@clr), N').');
        EXEC sec.usp_Audit @uid, @role, 'MLS', N'SET_SESSION_LEVEL', N'Session', 'DENIED', @m;
        THROW 50022, @m, 1;
    END
    UPDATE sec.UserSession SET SessionLevel = @Level WHERE SessionToken = @Token;
    DECLARE @d NVARCHAR(200) = CONCAT(sec.fn_LevelName(@lvl), N' -> ', sec.fn_LevelName(@Level));
    EXEC sec.usp_Audit @uid, @role, 'MLS', N'SET_SESSION_LEVEL', N'Session', 'ALLOWED', @d;
    SELECT @Level AS SessionLevel, sec.fn_LevelName(@Level) AS SessionLevelName;
END
GO

CREATE PROCEDURE api.usp_MyProfile_Get @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student', N'VIEW_OWN_PROFILE', N'Profile', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_OWN_PROFILE', N'Profile';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        IF @role = N'Student'
            SELECT N'Student' AS ProfileType, StudentNo, FullName, Email, Phone, DOB, Department
            FROM dbo.vw_Student_MyProfile;
        ELSE IF @role = N'Instructor'
            SELECT N'Instructor' AS ProfileType, i.FullName, i.Email,
                   CONVERT(NVARCHAR(20), DecryptByKey(i.PhoneEnc)) AS Phone
            FROM dbo.Instructor i JOIN dbo.Users u ON u.InstructorID = i.InstructorID WHERE u.UserID = @uid;
        ELSE
            SELECT s.StaffType AS ProfileType, s.FullName, s.Email,
                   CONVERT(NVARCHAR(20), DecryptByKey(s.PhoneEnc)) AS Phone
            FROM dbo.Staff s JOIN dbo.Users u ON u.StaffID = s.StaffID WHERE u.UserID = @uid;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO
CREATE PROCEDURE api.usp_MyProfile_Update @Token UNIQUEIDENTIFIER, @Email NVARCHAR(100), @Phone NVARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA', N'EDIT_OWN_PROFILE', N'Profile', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF @Email IS NULL OR @Email NOT LIKE N'%_@_%._%' THROW 50050, N'Please enter a valid e-mail address.', 1;
    IF @Phone IS NOT NULL AND @Phone LIKE N'%[^0-9+ -]%' THROW 50050, N'Phone may contain digits, spaces, + and - only.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'EDIT_OWN_PROFILE', N'Profile';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        IF @role = N'Instructor'
            UPDATE i SET Email = @Email, PhoneEnc = EncryptByKey(Key_GUID(N'SRMS_DataKey'), @Phone)
            FROM dbo.Instructor i JOIN dbo.Users u ON u.InstructorID = i.InstructorID WHERE u.UserID = @uid;
        ELSE
            UPDATE s SET Email = @Email, PhoneEnc = EncryptByKey(Key_GUID(N'SRMS_DataKey'), @Phone)
            FROM dbo.Staff s JOIN dbo.Users u ON u.StaffID = s.StaffID WHERE u.UserID = @uid;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    EXEC sec.usp_Audit @uid, @role, 'DATA', N'EDIT_OWN_PROFILE', N'Profile', 'ALLOWED', NULL;
END
GO
CREATE PROCEDURE api.usp_ChangeMyPassword @Token UNIQUEIDENTIFIER, @OldPassword NVARCHAR(128), @NewPassword NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student', N'CHANGE_PASSWORD', N'Users', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    DECLARE @err NVARCHAR(200) = sec.fn_PasswordPolicyError(@NewPassword);
    IF @err IS NOT NULL THROW 50050, @err, 1;
    DECLARE @uh VARBINARY(32), @salt VARBINARY(16), @enc VARBINARY(256), @stored VARBINARY(64);
    SELECT @uh = UsernameHash, @salt = PasswordSalt, @enc = PasswordEnc FROM dbo.Users WHERE UserID = @uid;
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SET @stored = CONVERT(VARBINARY(64), DecryptByKey(@enc, 1, sec.fn_UserAuth(@uh)));
        IF @stored IS NULL OR @stored <> sec.fn_HashPassword(@OldPassword, @salt)
        BEGIN
            CLOSE SYMMETRIC KEY SRMS_DataKey;
            EXEC sec.usp_Audit @uid, @role, 'AUTH', N'CHANGE_PASSWORD', N'Users', 'DENIED', N'Wrong current password';
            THROW 50050, N'The current password is incorrect.', 1;
        END
        SET @salt = CRYPT_GEN_RANDOM(16);
        UPDATE dbo.Users
        SET PasswordSalt = @salt,
            PasswordEnc  = EncryptByKey(Key_GUID(N'SRMS_DataKey'), sec.fn_HashPassword(@NewPassword, @salt), 1, sec.fn_UserAuth(@uh))
        WHERE UserID = @uid;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    EXEC sec.usp_Audit @uid, @role, 'AUTH', N'CHANGE_PASSWORD', N'Users', 'ALLOWED', NULL;
END
GO

CREATE PROCEDURE api.usp_Course_List @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student,Guest', N'VIEW_PUBLIC_COURSES', N'Course', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF @role = N'Guest'
        SELECT CourseID, CourseName, PublicInfo FROM dbo.vw_Public_Course ORDER BY CourseName;
    ELSE
        SELECT c.CourseID, c.CourseName, c.Description, c.PublicInfo,
               CASE WHEN @lvl >= 2 THEN i.FullName END AS Instructor
        FROM dbo.vw_MLS_Course c
        LEFT JOIN dbo.Teaching   t ON t.CourseID = c.CourseID
        LEFT JOIN dbo.Instructor i ON i.InstructorID = t.InstructorID
        ORDER BY c.CourseName;
END
GO
CREATE PROCEDURE api.usp_Course_Mine @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student', N'VIEW_MY_COURSES', N'Course', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF @role <> N'Admin'
        EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_MY_COURSES', N'Course assignments';
    SELECT c.CourseID, c.CourseName
    FROM dbo.Course c
    WHERE sec.fn_CanAccessCourse(@uid, @role, c.CourseID) = 1
    ORDER BY c.CourseName;
END
GO
CREATE PROCEDURE api.usp_Course_UpdateInfo
    @Token UNIQUEIDENTIFIER, @CourseID INT, @Description NVARCHAR(MAX), @PublicInfo NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor', N'EDIT_COURSE_INFO', N'Course', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF sec.fn_CanAccessCourse(@uid, @role, @CourseID) = 0
    BEGIN
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'EDIT_COURSE_INFO', N'Course', 'DENIED', N'Not the instructor of this course';
        THROW 50012, N'Access denied (RBAC): you can only edit courses you teach.', 1;
    END
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 1, N'EDIT_COURSE_INFO', N'Course';
    UPDATE dbo.Course SET Description = @Description, PublicInfo = @PublicInfo WHERE CourseID = @CourseID;
    EXEC sec.usp_Audit @uid, @role, 'DATA', N'EDIT_COURSE_INFO', N'Course', 'ALLOWED', NULL;
END
GO

CREATE PROCEDURE api.usp_Students_List @Token UNIQUEIDENTIFIER, @CourseID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA', N'VIEW_STUDENTS', N'Student', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_STUDENTS', N'Student';

    IF @role = N'TA'
    BEGIN
        SELECT StudentID, FullName, Email, Department, CourseID, CourseName
        FROM dbo.vw_TA_Students
        WHERE @CourseID IS NULL OR CourseID = @CourseID
        ORDER BY CourseName, FullName;
        RETURN;
    END

    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT s.StudentID, s.StudentNo, s.FullName, s.Email, s.Phone,
               CASE WHEN @role = N'Admin' THEN s.DOB END AS DOB,
               s.Department
        FROM dbo.vw_MLS_Student s
        WHERE (@role = N'Admin' AND @CourseID IS NULL)
           OR EXISTS (SELECT 1 FROM dbo.Enrollment e
                      WHERE e.StudentID = s.StudentID
                        AND (@CourseID IS NULL OR e.CourseID = @CourseID)
                        AND sec.fn_CanAccessCourse(@uid, @role, e.CourseID) = 1)
        ORDER BY s.FullName;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO

CREATE PROCEDURE api.usp_Grades_List @Token UNIQUEIDENTIFIER, @CourseID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor', N'VIEW_GRADES', N'Grades', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_GRADES', N'Grades';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT g.GradeID, g.CourseID, c.CourseName, g.StudentID, s.FullName AS StudentName, g.Grade,
               CASE g.Published WHEN 1 THEN N'Published' ELSE N'Draft' END AS Status,
               CASE WHEN @role = N'Instructor' THEN g.DateEntered END AS DateEntered,
               sec.fn_LevelName(g.ClearanceLevel) AS Classification
        FROM dbo.vw_MLS_Grades g
        JOIN dbo.Course  c ON c.CourseID  = g.CourseID
        JOIN dbo.Student s ON s.StudentID = g.StudentID
        WHERE (@CourseID IS NULL OR g.CourseID = @CourseID)
          AND sec.fn_CanAccessCourse(@uid, @role, g.CourseID) = 1
        ORDER BY c.CourseName, s.FullName;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO
CREATE PROCEDURE api.usp_Grade_Save @Token UNIQUEIDENTIFIER, @StudentID INT, @CourseID INT, @Grade DECIMAL(5,2)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor', N'EDIT_GRADES', N'Grades', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF @Grade IS NULL OR @Grade < 0 OR @Grade > 100 THROW 50050, N'Grade must be between 0 and 100.', 1;
    IF sec.fn_CanAccessCourse(@uid, @role, @CourseID) = 0
    BEGIN
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'EDIT_GRADES', N'Grades', 'DENIED', N'Not the instructor of this course';
        THROW 50012, N'Access denied (RBAC): you can only grade courses you teach.', 1;
    END
    IF NOT EXISTS (SELECT 1 FROM dbo.Enrollment WHERE StudentID = @StudentID AND CourseID = @CourseID)
        THROW 50050, N'This student is not enrolled in the selected course.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 3, N'EDIT_GRADES', N'Grades';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        DECLARE @enc VARBINARY(256) = EncryptByKey(Key_GUID(N'SRMS_DataKey'), CONVERT(NVARCHAR(10), @Grade), 1,
                                                   sec.fn_GradeAuth(@StudentID, @CourseID));
        IF EXISTS (SELECT 1 FROM dbo.Grades WHERE StudentID = @StudentID AND CourseID = @CourseID)
            UPDATE dbo.Grades
            SET GradeEnc = @enc, DateEntered = GETDATE(), EnteredBy = @uid, Published = 0, ClearanceLevel = 3
            WHERE StudentID = @StudentID AND CourseID = @CourseID;
        ELSE
            INSERT dbo.Grades (StudentID, CourseID, GradeEnc, EnteredBy, Published, ClearanceLevel)
            VALUES (@StudentID, @CourseID, @enc, @uid, 0, 3);
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    DECLARE @d NVARCHAR(200) = CONCAT(N'Student ', @StudentID, N', course ', @CourseID);
    EXEC sec.usp_Audit @uid, @role, 'DATA', N'EDIT_GRADES', N'Grades', 'ALLOWED', @d;
END
GO
CREATE PROCEDURE api.usp_Grade_Publish @Token UNIQUEIDENTIFIER, @CourseID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor', N'PUBLISH_GRADES', N'Grades', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF sec.fn_CanAccessCourse(@uid, @role, @CourseID) = 0
    BEGIN
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'PUBLISH_GRADES', N'Grades', 'DENIED', N'Not the instructor of this course';
        THROW 50012, N'Access denied (RBAC): you can only publish grades of courses you teach.', 1;
    END
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 3, N'PUBLISH_GRADES', N'Grades';
    DECLARE @n INT;
    EXEC sys.sp_set_session_context N'srms_declassify', 1;
    UPDATE dbo.Grades SET Published = 1, ClearanceLevel = 2 WHERE CourseID = @CourseID AND Published = 0;
    SET @n = @@ROWCOUNT;
    EXEC sys.sp_set_session_context N'srms_declassify', 0;
    DECLARE @d NVARCHAR(200) = CONCAT(@n, N' grade(s) of course ', @CourseID, N' declassified Secret -> Confidential');
    EXEC sec.usp_Audit @uid, @role, 'FLOW', N'DECLASSIFY', N'Grades', 'ALLOWED', @d;
    SELECT @n AS PublishedCount;
END
GO
CREATE PROCEDURE api.usp_MyGrades @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Student', N'VIEW_OWN_GRADES', N'Grades', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_OWN_GRADES', N'Grades';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT CourseID, CourseName, Grade FROM dbo.vw_Student_MyGrades ORDER BY CourseName;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO

CREATE PROCEDURE api.usp_Attendance_List @Token UNIQUEIDENTIFIER, @CourseID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student', N'VIEW_ATTENDANCE', N'Attendance', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_ATTENDANCE', N'Attendance';

    IF @role = N'Student'
        SELECT CourseName, SessionDate, Status FROM dbo.vw_Student_MyAttendance
        WHERE @CourseID IS NULL OR CourseID = @CourseID
        ORDER BY CourseName, SessionDate;
    ELSE IF @role = N'TA'
        SELECT AttendanceID, CourseID, CourseName, StudentID, StudentName, SessionDate, Status
        FROM dbo.vw_TA_Attendance
        WHERE @CourseID IS NULL OR CourseID = @CourseID
        ORDER BY CourseName, SessionDate, StudentName;
    ELSE
        SELECT a.AttendanceID, a.CourseID, c.CourseName, a.StudentID, s.FullName AS StudentName, a.SessionDate,
               CASE a.Status WHEN 1 THEN N'Present' ELSE N'Absent' END AS Status,
               a.DateRecorded
        FROM dbo.vw_MLS_Attendance a
        JOIN dbo.Course  c ON c.CourseID  = a.CourseID
        JOIN dbo.Student s ON s.StudentID = a.StudentID
        WHERE (@CourseID IS NULL OR a.CourseID = @CourseID)
          AND sec.fn_CanAccessCourse(@uid, @role, a.CourseID) = 1
        ORDER BY c.CourseName, a.SessionDate, s.FullName;
END
GO
CREATE PROCEDURE api.usp_Attendance_Record
    @Token UNIQUEIDENTIFIER, @StudentID INT, @CourseID INT, @SessionDate DATE, @Present BIT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA', N'EDIT_ATTENDANCE', N'Attendance', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF sec.fn_CanAccessCourse(@uid, @role, @CourseID) = 0
    BEGIN
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'EDIT_ATTENDANCE', N'Attendance', 'DENIED', N'Course not in user scope';
        THROW 50012, N'Access denied (RBAC): you can only record attendance for your own courses.', 1;
    END
    IF NOT EXISTS (SELECT 1 FROM dbo.Enrollment WHERE StudentID = @StudentID AND CourseID = @CourseID)
        THROW 50050, N'This student is not enrolled in the selected course.', 1;
    IF @SessionDate IS NULL OR @SessionDate > CAST(GETDATE() AS DATE)
        THROW 50050, N'Session date cannot be in the future.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'EDIT_ATTENDANCE', N'Attendance';
    IF EXISTS (SELECT 1 FROM dbo.Attendance WHERE StudentID = @StudentID AND CourseID = @CourseID AND SessionDate = @SessionDate)
        UPDATE dbo.Attendance SET Status = @Present, DateRecorded = GETDATE(), RecordedBy = @uid
        WHERE StudentID = @StudentID AND CourseID = @CourseID AND SessionDate = @SessionDate;
    ELSE
        INSERT dbo.Attendance (StudentID, CourseID, SessionDate, Status, RecordedBy)
        VALUES (@StudentID, @CourseID, @SessionDate, @Present, @uid);
    DECLARE @d NVARCHAR(200) = CONCAT(N'Student ', @StudentID, N', course ', @CourseID, N', ', @SessionDate);
    EXEC sec.usp_Audit @uid, @role, 'DATA', N'EDIT_ATTENDANCE', N'Attendance', 'ALLOWED', @d;
END
GO

CREATE PROCEDURE api.usp_Stats_CourseGrades @Token UNIQUEIDENTIFIER, @CourseID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,Student', N'GRADE_STATISTICS', N'Grades', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF sec.fn_CanAccessCourse(@uid, @role, @CourseID) = 0
    BEGIN
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'GRADE_STATISTICS', N'Grades', 'DENIED', N'Course not in user scope';
        THROW 50012, N'Access denied (RBAC): this course is not in your scope.', 1;
    END
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'GRADE_STATISTICS', N'Grades';
    DECLARE @n INT, @avg DECIMAL(6,2), @min DECIMAL(5,2), @max DECIMAL(5,2);
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT @n = COUNT(*), @avg = AVG(Grade), @min = MIN(Grade), @max = MAX(Grade)
        FROM dbo.vw_MLS_Grades
        WHERE CourseID = @CourseID AND (@role <> N'Student' OR Published = 1);
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH

    IF @n < 3
    BEGIN
        DECLARE @m NVARCHAR(300) = CONCAT(N'Inference control: the query set has ', @n,
                N' student(s); results for groups smaller than 3 are suppressed because they could reveal an individual''s grade.');
        EXEC sec.usp_Audit @uid, @role, 'INFERENCE', N'GRADE_STATISTICS', N'Grades', 'DENIED', @m;
        THROW 50030, @m, 1;
    END
    IF @role = N'Student' AND EXISTS (
        SELECT 1 FROM dbo.Enrollment e
        WHERE e.CourseID = @CourseID
          AND NOT EXISTS (SELECT 1 FROM dbo.Grades g
                          WHERE g.StudentID = e.StudentID AND g.CourseID = e.CourseID AND g.Published = 1))
    BEGIN
        DECLARE @p NVARCHAR(300) = N'Inference control: the course average is shown only after the grades of all its students are published.';
        EXEC sec.usp_Audit @uid, @role, 'INFERENCE', N'GRADE_STATISTICS', N'Grades', 'DENIED', @p;
        THROW 50030, @p, 1;
    END
    IF @role = N'Student'
        SELECT c.CourseName, @n AS Students, ROUND(@avg, 1) AS AverageGrade
        FROM dbo.Course c WHERE c.CourseID = @CourseID;
    ELSE
        SELECT c.CourseName, @n AS Students, ROUND(@avg, 1) AS AverageGrade, @min AS Lowest, @max AS Highest
        FROM dbo.Course c WHERE c.CourseID = @CourseID;
END
GO
CREATE PROCEDURE api.usp_Stats_Attendance @Token UNIQUEIDENTIFIER, @CourseID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA', N'ATTENDANCE_STATISTICS', N'Attendance', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF sec.fn_CanAccessCourse(@uid, @role, @CourseID) = 0
    BEGIN
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'ATTENDANCE_STATISTICS', N'Attendance', 'DENIED', N'Course not in user scope';
        THROW 50012, N'Access denied (RBAC): this course is not in your scope.', 1;
    END
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'ATTENDANCE_STATISTICS', N'Attendance';
    DECLARE @n INT, @sessions INT, @rate DECIMAL(5,1);
    SELECT @n = COUNT(DISTINCT StudentID), @sessions = COUNT(DISTINCT SessionDate),
           @rate = CAST(100.0 * SUM(CAST(Status AS INT)) / NULLIF(COUNT(*), 0) AS DECIMAL(5,1))
    FROM dbo.vw_MLS_Attendance WHERE CourseID = @CourseID;
    IF @n < 3
    BEGIN
        DECLARE @m NVARCHAR(300) = CONCAT(N'Inference control: attendance statistics cover only ', @n,
                                          N' student(s); groups smaller than 3 are suppressed.');
        EXEC sec.usp_Audit @uid, @role, 'INFERENCE', N'ATTENDANCE_STATISTICS', N'Attendance', 'DENIED', @m;
        THROW 50030, @m, 1;
    END
    SELECT c.CourseName, @n AS Students, @sessions AS Sessions, @rate AS AttendanceRatePct
    FROM dbo.Course c WHERE c.CourseID = @CourseID;
END
GO
CREATE PROCEDURE api.usp_Stats_Department @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA', N'DEPARTMENT_STATISTICS', N'Student', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'DEPARTMENT_STATISTICS', N'Student';
    ;WITH d AS (
        SELECT s.Department, COUNT(DISTINCT s.StudentID) AS n, COUNT(DISTINCT a.StudentID) AS m,
               CAST(100.0 * SUM(CAST(a.Status AS INT)) / NULLIF(COUNT(a.AttendanceID), 0) AS DECIMAL(5,1)) AS rate
        FROM dbo.Student s
        LEFT JOIN dbo.vw_MLS_Attendance a ON a.StudentID = s.StudentID
        WHERE s.ClearanceLevel <= @lvl
        GROUP BY s.Department)
    SELECT Department,
           CASE WHEN n >= 3 THEN CAST(n AS NVARCHAR(10)) ELSE N'< 3' END            AS Students,
           CASE WHEN n >= 3 AND m >= 3 THEN rate END                              AS AttendanceRatePct,
           CASE WHEN n >= 3 AND m >= 3 THEN N'Released' ELSE N'Suppressed (n < 3)' END AS InferenceControl
    FROM d ORDER BY Department;
    IF EXISTS (SELECT 1 FROM dbo.Student WHERE ClearanceLevel <= @lvl GROUP BY Department HAVING COUNT(*) < 3)
        EXEC sec.usp_Audit @uid, @role, 'INFERENCE', N'DEPARTMENT_STATISTICS', N'Student', 'DENIED', N'Small department cells suppressed';
END
GO

CREATE PROCEDURE api.usp_Disciplinary_List @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor', N'VIEW_DISCIPLINARY', N'DisciplinaryRecord', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'VIEW_DISCIPLINARY', N'DisciplinaryRecord';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT d.RecordID, d.StudentID, s.FullName AS StudentName, d.IncidentDate, d.Description
        FROM dbo.vw_MLS_Disciplinary d JOIN dbo.Student s ON s.StudentID = d.StudentID
        ORDER BY d.IncidentDate DESC;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO
CREATE PROCEDURE api.usp_Disciplinary_Add @Token UNIQUEIDENTIFIER, @StudentID INT, @IncidentDate DATE, @Description NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'ADD_DISCIPLINARY', N'DisciplinaryRecord', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM dbo.Student WHERE StudentID = @StudentID) THROW 50050, N'Unknown student.', 1;
    IF LEN(ISNULL(@Description, N'')) < 5 THROW 50050, N'Please describe the incident.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 4, N'ADD_DISCIPLINARY', N'DisciplinaryRecord';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        INSERT dbo.DisciplinaryRecord (StudentID, IncidentDate, DescriptionEnc, RecordedBy)
        VALUES (@StudentID, @IncidentDate, EncryptByKey(Key_GUID(N'SRMS_DataKey'), @Description), @uid);
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    EXEC sec.usp_Audit @uid, @role, 'DATA', N'ADD_DISCIPLINARY', N'DisciplinaryRecord', 'ALLOWED', NULL;
END
GO

CREATE PROCEDURE api.usp_Admin_ListUsers @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_USERS', N'Users', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'MANAGE_USERS', N'Users';
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT u.UserID, CONVERT(NVARCHAR(50), DecryptByKey(u.UsernameEnc)) AS Username, u.Role,
               u.ClearanceLevel, sec.fn_LevelName(u.ClearanceLevel) AS Clearance,
               CASE WHEN u.StudentID IS NOT NULL THEN N'Student' WHEN u.InstructorID IS NOT NULL THEN N'Instructor'
                    WHEN u.StaffID IS NOT NULL THEN st.StaffType ELSE N'-' END AS ProfileType,
               COALESCE(s.FullName, i.FullName, st.FullName) AS FullName,
               u.IsActive, CASE WHEN u.LockedUntil > GETDATE() THEN 1 ELSE 0 END AS IsLocked,
               u.FailedAttempts, u.CreatedAt
        FROM dbo.Users u
        LEFT JOIN dbo.Student    s  ON s.StudentID    = u.StudentID
        LEFT JOIN dbo.Instructor i  ON i.InstructorID = u.InstructorID
        LEFT JOIN dbo.Staff      st ON st.StaffID     = u.StaffID
        ORDER BY u.Role, Username;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO
CREATE PROCEDURE api.usp_Admin_UnlinkedProfiles @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_USERS', N'Users', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'MANAGE_USERS', N'Profiles';
    SELECT N'Student' AS ProfileType, StudentID AS ProfileID, FullName, CONCAT(N'Student - ', FullName) AS Display
    FROM dbo.Student WHERE StudentID NOT IN (SELECT StudentID FROM dbo.Users WHERE StudentID IS NOT NULL)
    UNION ALL
    SELECT N'Instructor', InstructorID, FullName, CONCAT(N'Instructor - ', FullName)
    FROM dbo.Instructor WHERE InstructorID NOT IN (SELECT InstructorID FROM dbo.Users WHERE InstructorID IS NOT NULL)
    UNION ALL
    SELECT StaffType, StaffID, FullName, CONCAT(StaffType, N' - ', FullName)
    FROM dbo.Staff WHERE StaffID NOT IN (SELECT StaffID FROM dbo.Users WHERE StaffID IS NOT NULL)
    ORDER BY ProfileType, FullName;
END
GO
CREATE PROCEDURE api.usp_Admin_CreateProfile
    @Token UNIQUEIDENTIFIER, @ProfileType NVARCHAR(10), @FullName NVARCHAR(100), @Email NVARCHAR(100),
    @Phone NVARCHAR(20) = NULL, @DOB DATE = NULL, @Department NVARCHAR(50) = NULL, @StudentNo NVARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_USERS', N'Profiles', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF @ProfileType NOT IN (N'Student', N'Instructor', N'TA', N'Admin') THROW 50050, N'Unknown profile type.', 1;
    IF LEN(ISNULL(@FullName, N'')) < 3 THROW 50050, N'Full name is required.', 1;
    IF @Email IS NULL OR @Email NOT LIKE N'%_@_%._%' THROW 50050, N'Please enter a valid e-mail address.', 1;
    IF @Phone IS NOT NULL AND @Phone LIKE N'%[^0-9+ -]%' THROW 50050, N'Phone may contain digits, spaces, + and - only.', 1;
    IF @ProfileType = N'Student' AND (@DOB IS NULL OR LEN(ISNULL(@Department, N'')) = 0 OR LEN(ISNULL(@StudentNo, N'')) = 0)
        THROW 50050, N'Students need a student number, date of birth and department.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'CREATE_PROFILE', N'Profiles';
    DECLARE @id INT;
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        IF @ProfileType = N'Student'
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Student WHERE StudentNoHash = HASHBYTES('SHA2_256', @StudentNo))
                THROW 50050, N'A student with this student number already exists.', 1;
            INSERT dbo.Student (StudentNoEnc, StudentNoHash, FullName, Email, PhoneEnc, DOB, Department)
            VALUES (EncryptByKey(Key_GUID(N'SRMS_DataKey'), @StudentNo), HASHBYTES('SHA2_256', @StudentNo),
                    @FullName, @Email, EncryptByKey(Key_GUID(N'SRMS_DataKey'), @Phone), @DOB, @Department);
        END
        ELSE IF @ProfileType = N'Instructor'
            INSERT dbo.Instructor (FullName, Email, PhoneEnc)
            VALUES (@FullName, @Email, EncryptByKey(Key_GUID(N'SRMS_DataKey'), @Phone));
        ELSE
            INSERT dbo.Staff (StaffType, FullName, Email, PhoneEnc)
            VALUES (@ProfileType, @FullName, @Email, EncryptByKey(Key_GUID(N'SRMS_DataKey'), @Phone));
        SET @id = SCOPE_IDENTITY();
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    DECLARE @d NVARCHAR(200) = CONCAT(@ProfileType, N' profile #', @id, N' ', @FullName);
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'CREATE_PROFILE', N'Profiles', 'ALLOWED', @d;
    SELECT @id AS ProfileID;
END
GO
CREATE PROCEDURE api.usp_Admin_CreateUser
    @Token UNIQUEIDENTIFIER, @Username NVARCHAR(50), @Password NVARCHAR(128), @Role NVARCHAR(20),
    @Clearance INT, @ProfileType NVARCHAR(10) = NULL, @ProfileID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @me NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_USERS', N'Users', @uid OUTPUT, @me OUTPUT, @lvl OUTPUT;

    IF @Username IS NULL OR LEN(@Username) < 3 OR @Username COLLATE Latin1_General_BIN LIKE N'%[^A-Za-z0-9._-]%'
        THROW 50050, N'Username: 3-50 characters, letters, digits, dot, dash or underscore.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Users WHERE UsernameHash = sec.fn_HashUsername(@Username))
        THROW 50050, N'This username is already taken.', 1;
    DECLARE @err NVARCHAR(200) = sec.fn_PasswordPolicyError(@Password);
    IF @err IS NOT NULL THROW 50050, @err, 1;
    IF NOT EXISTS (SELECT 1 FROM sec.RoleClearance WHERE Role = @Role AND @Clearance BETWEEN MinClearance AND MaxClearance)
        THROW 50050, N'This clearance level is not allowed for the selected role (Admin=TS, Instructor=S, TA=C/S, Student=C, Guest=U).', 1;

    DECLARE @sid INT, @iid INT, @stid INT;
    IF @Role = N'Guest'
    BEGIN
        IF @ProfileID IS NOT NULL THROW 50050, N'Guest accounts have no profile.', 1;
    END
    ELSE IF @Role = N'Student' AND @ProfileType = N'Student' AND EXISTS (SELECT 1 FROM dbo.Student WHERE StudentID = @ProfileID)
        SET @sid = @ProfileID;
    ELSE IF @Role = N'Instructor' AND @ProfileType = N'Instructor' AND EXISTS (SELECT 1 FROM dbo.Instructor WHERE InstructorID = @ProfileID)
        SET @iid = @ProfileID;
    ELSE IF @Role IN (N'TA', N'Admin') AND @ProfileType = @Role AND EXISTS (SELECT 1 FROM dbo.Staff WHERE StaffID = @ProfileID AND StaffType = @Role)
        SET @stid = @ProfileID;
    ELSE
        THROW 50050, N'Select a profile whose type matches the role.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Users WHERE StudentID = @sid OR InstructorID = @iid OR StaffID = @stid)
        THROW 50050, N'This profile already has a login account.', 1;

    DECLARE @new INT;
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        EXEC sec.usp_CreateUserCore @Username, @Password, @Role, @Clearance, @sid, @iid, @stid, @new OUTPUT;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    DECLARE @d NVARCHAR(200) = CONCAT(N'User #', @new, N' role ', @Role, N' clearance ', sec.fn_LevelName(@Clearance));
    EXEC sec.usp_Audit @uid, @me, 'ADMIN', N'CREATE_USER', N'Users', 'ALLOWED', @d;
    SELECT @new AS UserID;
END
GO
CREATE PROCEDURE api.usp_Admin_UpdateUser
    @Token UNIQUEIDENTIFIER, @UserID INT, @Role NVARCHAR(20), @Clearance INT, @IsActive BIT, @Unlock BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @uid INT, @me NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_USERS', N'Users', @uid OUTPUT, @me OUTPUT, @lvl OUTPUT;
    IF @UserID = @uid THROW 50050, N'You cannot change your own role, clearance or status.', 1;
    DECLARE @oldRole NVARCHAR(20), @oldClr INT;
    SELECT @oldRole = Role, @oldClr = ClearanceLevel FROM dbo.Users WHERE UserID = @UserID;
    IF @oldRole IS NULL THROW 50050, N'Unknown user.', 1;
    IF NOT EXISTS (SELECT 1 FROM sec.RoleClearance WHERE Role = @Role AND @Clearance BETWEEN MinClearance AND MaxClearance)
        THROW 50050, N'This clearance level is not allowed for the selected role (Admin=TS, Instructor=S, TA=C/S, Student=C, Guest=U).', 1;
    IF @Role <> @oldRole
        EXEC sec.usp_CheckMLS @uid, @me, @lvl, 'R', 4, N'CHANGE_ROLE', N'Users';

    BEGIN TRY
        BEGIN TRANSACTION;
        IF @Role <> @oldRole
            EXEC sec.usp_ChangeRole @UserID, @Role, @Clearance;
        UPDATE dbo.Users
        SET ClearanceLevel = @Clearance, IsActive = @IsActive,
            FailedAttempts = CASE WHEN @Unlock = 1 THEN 0 ELSE FailedAttempts END,
            LockedUntil    = CASE WHEN @Unlock = 1 THEN NULL ELSE LockedUntil END
        WHERE UserID = @UserID;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC sys.sp_set_session_context N'srms_trusted', 0;
        THROW;
    END CATCH
    IF @Role <> @oldRole OR @Clearance <> @oldClr OR @IsActive = 0
        UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE UserID = @UserID AND EndedAt IS NULL;
    DECLARE @d NVARCHAR(300) = CONCAT(N'User #', @UserID, N': ', @oldRole, N'/', sec.fn_LevelName(@oldClr), N' -> ',
                                      @Role, N'/', sec.fn_LevelName(@Clearance), N', active=', @IsActive);
    EXEC sec.usp_Audit @uid, @me, 'ADMIN', N'UPDATE_USER', N'Users', 'ALLOWED', @d;
END
GO
CREATE PROCEDURE api.usp_Admin_ResetPassword @Token UNIQUEIDENTIFIER, @UserID INT, @NewPassword NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_USERS', N'Users', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    DECLARE @err NVARCHAR(200) = sec.fn_PasswordPolicyError(@NewPassword);
    IF @err IS NOT NULL THROW 50050, @err, 1;
    DECLARE @uh VARBINARY(32) = (SELECT UsernameHash FROM dbo.Users WHERE UserID = @UserID);
    IF @uh IS NULL THROW 50050, N'Unknown user.', 1;
    DECLARE @salt VARBINARY(16) = CRYPT_GEN_RANDOM(16);
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        UPDATE dbo.Users
        SET PasswordSalt = @salt,
            PasswordEnc  = EncryptByKey(Key_GUID(N'SRMS_DataKey'), sec.fn_HashPassword(@NewPassword, @salt), 1, sec.fn_UserAuth(@uh)),
            FailedAttempts = 0, LockedUntil = NULL
        WHERE UserID = @UserID;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
    UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE UserID = @UserID AND EndedAt IS NULL;
    DECLARE @d NVARCHAR(200) = CONCAT(N'Password reset for user #', @UserID);
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'RESET_PASSWORD', N'Users', 'ALLOWED', @d;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_Overview @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'Course', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    SELECT c.CourseID, c.CourseName,
           CASE WHEN @lvl >= 2 THEN i.FullName END AS Instructor,
           CASE WHEN @lvl >= 2 THEN (SELECT STRING_AGG(s.FullName, N', ') FROM dbo.TA_Assignment a
                                     JOIN dbo.Staff s ON s.StaffID = a.StaffID WHERE a.CourseID = c.CourseID) END AS TAs,
           CASE WHEN @lvl >= 2 THEN (SELECT COUNT(*) FROM dbo.Enrollment e WHERE e.CourseID = c.CourseID) END AS Students,
           c.Description, c.PublicInfo
    FROM dbo.vw_MLS_Course c
    LEFT JOIN dbo.Teaching   t ON t.CourseID = c.CourseID
    LEFT JOIN dbo.Instructor i ON i.InstructorID = t.InstructorID
    ORDER BY c.CourseName;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_Save
    @Token UNIQUEIDENTIFIER, @CourseID INT = NULL, @CourseName NVARCHAR(100), @Description NVARCHAR(MAX), @PublicInfo NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'Course', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    SET @CourseName = LTRIM(RTRIM(@CourseName));
    IF LEN(ISNULL(@CourseName, N'')) < 3 THROW 50050, N'Course name must have at least 3 characters.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Course WHERE CourseName = @CourseName AND (@CourseID IS NULL OR CourseID <> @CourseID))
        THROW 50050, N'A course with this name already exists.', 1;
    IF @CourseID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Course WHERE CourseID = @CourseID)
        THROW 50050, N'Unknown course.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 1, N'SAVE_COURSE', N'Course';
    IF @CourseID IS NULL
    BEGIN
        INSERT dbo.Course (CourseName, Description, PublicInfo) VALUES (@CourseName, @Description, @PublicInfo);
        SET @CourseID = SCOPE_IDENTITY();
    END
    ELSE
        UPDATE dbo.Course SET CourseName = @CourseName, Description = @Description, PublicInfo = @PublicInfo WHERE CourseID = @CourseID;
    DECLARE @d NVARCHAR(200) = CONCAT(N'Course #', @CourseID, N' ', @CourseName);
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'SAVE_COURSE', N'Course', 'ALLOWED', @d;
    SELECT @CourseID AS CourseID;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_Staffing @Token UNIQUEIDENTIFIER, @CourseID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'Teaching', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_STAFFING', N'Teaching';
    SELECT N'Instructor' AS Kind, i.InstructorID AS PersonID, i.FullName,
           CAST(CASE WHEN t.CourseID IS NULL THEN 0 ELSE 1 END AS BIT) AS Assigned
    FROM dbo.Instructor i LEFT JOIN dbo.Teaching t ON t.InstructorID = i.InstructorID AND t.CourseID = @CourseID
    UNION ALL
    SELECT N'TA', s.StaffID, s.FullName, CAST(CASE WHEN a.CourseID IS NULL THEN 0 ELSE 1 END AS BIT)
    FROM dbo.Staff s LEFT JOIN dbo.TA_Assignment a ON a.StaffID = s.StaffID AND a.CourseID = @CourseID
    WHERE s.StaffType = N'TA'
    ORDER BY Kind, FullName;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_SetInstructor @Token UNIQUEIDENTIFIER, @CourseID INT, @InstructorID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'Teaching', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM dbo.Course WHERE CourseID = @CourseID) THROW 50050, N'Unknown course.', 1;
    IF @InstructorID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Instructor WHERE InstructorID = @InstructorID)
        THROW 50050, N'Unknown instructor.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'ASSIGN_INSTRUCTOR', N'Teaching';
    IF @InstructorID IS NULL
        DELETE dbo.Teaching WHERE CourseID = @CourseID;
    ELSE IF EXISTS (SELECT 1 FROM dbo.Teaching WHERE CourseID = @CourseID)
        UPDATE dbo.Teaching SET InstructorID = @InstructorID WHERE CourseID = @CourseID;
    ELSE
        INSERT dbo.Teaching (CourseID, InstructorID) VALUES (@CourseID, @InstructorID);
    DECLARE @d NVARCHAR(200) = CONCAT(N'Course #', @CourseID, N' instructor -> ', ISNULL(CAST(@InstructorID AS NVARCHAR(10)), N'none'));
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'ASSIGN_INSTRUCTOR', N'Teaching', 'ALLOWED', @d;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_SetTA @Token UNIQUEIDENTIFIER, @CourseID INT, @StaffID INT, @Assigned BIT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'TA_Assignment', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM dbo.Course WHERE CourseID = @CourseID) THROW 50050, N'Unknown course.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Staff WHERE StaffID = @StaffID AND StaffType = N'TA') THROW 50050, N'Unknown TA.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'ASSIGN_TA', N'TA_Assignment';
    IF @Assigned = 1 AND NOT EXISTS (SELECT 1 FROM dbo.TA_Assignment WHERE StaffID = @StaffID AND CourseID = @CourseID)
        INSERT dbo.TA_Assignment (StaffID, CourseID) VALUES (@StaffID, @CourseID);
    IF @Assigned = 0
        DELETE dbo.TA_Assignment WHERE StaffID = @StaffID AND CourseID = @CourseID;
    DECLARE @d NVARCHAR(200) = CONCAT(N'TA #', @StaffID, CASE WHEN @Assigned = 1 THEN N' assigned to' ELSE N' removed from' END, N' course #', @CourseID);
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'ASSIGN_TA', N'TA_Assignment', 'ALLOWED', @d;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_Roster @Token UNIQUEIDENTIFIER, @CourseID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'Enrollment', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_ROSTER', N'Enrollment';
    SELECT s.StudentID, s.FullName, s.Department,
           CAST(CASE WHEN e.StudentID IS NULL THEN 0 ELSE 1 END AS BIT) AS Enrolled
    FROM dbo.Student s
    LEFT JOIN dbo.Enrollment e ON e.StudentID = s.StudentID AND e.CourseID = @CourseID
    WHERE s.ClearanceLevel <= @lvl
    ORDER BY s.FullName;
END
GO
CREATE PROCEDURE api.usp_Admin_Course_SetEnrollment @Token UNIQUEIDENTIFIER, @CourseID INT, @StudentID INT, @Enrolled BIT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ACADEMIC', N'Enrollment', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM dbo.Course WHERE CourseID = @CourseID) THROW 50050, N'Unknown course.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Student WHERE StudentID = @StudentID) THROW 50050, N'Unknown student.', 1;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'ENROLL_STUDENT', N'Enrollment';
    IF @Enrolled = 1 AND NOT EXISTS (SELECT 1 FROM dbo.Enrollment WHERE StudentID = @StudentID AND CourseID = @CourseID)
        INSERT dbo.Enrollment (StudentID, CourseID) VALUES (@StudentID, @CourseID);
    IF @Enrolled = 0 AND EXISTS (SELECT 1 FROM dbo.Enrollment WHERE StudentID = @StudentID AND CourseID = @CourseID)
    BEGIN
        IF EXISTS (SELECT 1 FROM dbo.Grades WHERE StudentID = @StudentID AND CourseID = @CourseID)
           OR EXISTS (SELECT 1 FROM dbo.Attendance WHERE StudentID = @StudentID AND CourseID = @CourseID)
            THROW 50050, N'This student already has grades or attendance in the course, so the enrollment is kept (academic records are never orphaned).', 1;
        DELETE dbo.Enrollment WHERE StudentID = @StudentID AND CourseID = @CourseID;
    END
    DECLARE @d NVARCHAR(200) = CONCAT(N'Student #', @StudentID, CASE WHEN @Enrolled = 1 THEN N' enrolled in' ELSE N' removed from' END, N' course #', @CourseID);
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'ENROLL_STUDENT', N'Enrollment', 'ALLOWED', @d;
END
GO
CREATE PROCEDURE api.usp_Audit_List
    @Token UNIQUEIDENTIFIER, @Model VARCHAR(12) = NULL, @Outcome VARCHAR(10) = NULL,
    @From DATETIME = NULL, @To DATETIME = NULL, @Top INT = 500
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'VIEW_AUDIT', N'AuditLog', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'VIEW_AUDIT', N'AuditLog';
    SELECT TOP (@Top) AuditID, EventTime, UserID, Role, DbUser, Model, Action, ObjectName, Outcome, Detail
    FROM sec.AuditLog
    WHERE (@Model IS NULL OR Model = @Model) AND (@Outcome IS NULL OR Outcome = @Outcome)
      AND (@From IS NULL OR EventTime >= @From) AND (@To IS NULL OR EventTime < @To)
    ORDER BY AuditID DESC;
END
GO
CREATE PROCEDURE api.usp_Audit_Summary @Token UNIQUEIDENTIFIER, @From DATETIME = NULL, @To DATETIME = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'VIEW_AUDIT', N'AuditLog', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'VIEW_AUDIT', N'AuditLog';
    SELECT m.Model,
           SUM(CASE WHEN a.Outcome = 'DENIED'  THEN 1 ELSE 0 END) AS Denied,
           SUM(CASE WHEN a.Outcome = 'ALLOWED' THEN 1 ELSE 0 END) AS Allowed
    FROM (VALUES (1,'AUTH'),(2,'RBAC'),(3,'MLS'),(4,'INFERENCE'),(5,'FLOW'),(6,'ADMIN'),(7,'DATA')) m(Ord, Model)
    LEFT JOIN sec.AuditLog a ON a.Model = m.Model
         AND (@From IS NULL OR a.EventTime >= @From) AND (@To IS NULL OR a.EventTime < @To)
    GROUP BY m.Ord, m.Model
    ORDER BY m.Ord;
END
GO
CREATE PROCEDURE api.usp_Dashboard @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student', N'VIEW_DASHBOARD', N'Dashboard', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    DECLARE @sid INT, @iid INT, @stid INT;
    SELECT @sid = StudentID, @iid = InstructorID, @stid = StaffID FROM dbo.Users WHERE UserID = @uid;
    DECLARE @k TABLE (Ord INT IDENTITY, Title NVARCHAR(60), Value NVARCHAR(40) NULL, Note NVARCHAR(150), Level INT);

    IF @role = N'Admin'
        INSERT @k (Title, Value, Note, Level) VALUES
         (N'Courses', (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Course), N'In the course catalogue', 1),
         (N'Students', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Student) END, N'Student profiles', 2),
         (N'Draft grades', CASE WHEN @lvl >= 3 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Grades WHERE Published = 0) END, N'Waiting to be published', 3),
         (N'Role requests', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.RoleRequest WHERE Status = N'Pending') END, N'Pending role upgrade requests', 2),
         (N'Active accounts', CASE WHEN @lvl >= 4 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Users WHERE IsActive = 1) END, N'Login accounts', 4),
         (N'Locked accounts', CASE WHEN @lvl >= 4 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Users WHERE LockedUntil > GETDATE()) END, N'Locked after 5 failed logins', 4),
         (N'Denials (24 h)', CASE WHEN @lvl >= 4 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM sec.AuditLog
                                      WHERE Outcome = 'DENIED' AND EventTime > DATEADD(HOUR, -24, GETDATE())) END, N'Blocked operations in the audit log', 4);

    ELSE IF @role = N'Instructor'
        INSERT @k (Title, Value, Note, Level) VALUES
         (N'My courses', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Teaching WHERE InstructorID = @iid) END, N'Courses you teach', 2),
         (N'My students', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(DISTINCT e.StudentID) AS NVARCHAR(40)) FROM dbo.Enrollment e
                          JOIN dbo.Teaching t ON t.CourseID = e.CourseID WHERE t.InstructorID = @iid) END, N'Registered in your courses', 2),
         (N'Draft grades', CASE WHEN @lvl >= 3 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Grades g
                           JOIN dbo.Teaching t ON t.CourseID = g.CourseID WHERE t.InstructorID = @iid AND g.Published = 0) END, N'Not yet visible to students', 3),
         (N'Attendance rate', CASE WHEN @lvl >= 2 THEN (SELECT ISNULL(CAST(CAST(100.0 * SUM(CAST(a.Status AS INT)) / NULLIF(COUNT(*), 0) AS DECIMAL(5,1)) AS NVARCHAR(10)) + N'%', N'-')
                              FROM dbo.Attendance a JOIN dbo.Teaching t ON t.CourseID = a.CourseID WHERE t.InstructorID = @iid) END, N'Across your courses', 2);

    ELSE IF @role = N'TA'
        INSERT @k (Title, Value, Note, Level) VALUES
         (N'Assisted courses', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.TA_Assignment WHERE StaffID = @stid) END, N'Courses you assist', 2),
         (N'My students', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(DISTINCT e.StudentID) AS NVARCHAR(40)) FROM dbo.Enrollment e
                          JOIN dbo.TA_Assignment t ON t.CourseID = e.CourseID WHERE t.StaffID = @stid) END, N'Registered in your courses', 2),
         (N'Attendance rate', CASE WHEN @lvl >= 2 THEN (SELECT ISNULL(CAST(CAST(100.0 * SUM(CAST(a.Status AS INT)) / NULLIF(COUNT(*), 0) AS DECIMAL(5,1)) AS NVARCHAR(10)) + N'%', N'-')
                              FROM dbo.Attendance a JOIN dbo.TA_Assignment t ON t.CourseID = a.CourseID WHERE t.StaffID = @stid) END, N'Across your courses', 2),
         (N'Lectures (last 7 days)', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(DISTINCT CONCAT(a.CourseID, N'|', a.SessionDate)) AS NVARCHAR(40))
                              FROM dbo.Attendance a JOIN dbo.TA_Assignment t ON t.CourseID = a.CourseID
                              WHERE t.StaffID = @stid AND a.SessionDate >= DATEADD(DAY, -7, CAST(GETDATE() AS DATE))) END, N'With recorded attendance', 2);

    ELSE
    BEGIN
        DECLARE @avg DECIMAL(6,2);
        IF @lvl >= 2
        BEGIN
            BEGIN TRY
                EXEC sec.usp_OpenDataKey;
                SELECT @avg = AVG(Grade) FROM dbo.vw_Student_MyGrades;
                CLOSE SYMMETRIC KEY SRMS_DataKey;
            END TRY
            BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
        END
        INSERT @k (Title, Value, Note, Level) VALUES
         (N'Enrolled courses', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Enrollment WHERE StudentID = @sid) END, N'This term', 2),
         (N'Published grades', CASE WHEN @lvl >= 2 THEN (SELECT CAST(COUNT(*) AS NVARCHAR(40)) FROM dbo.Grades WHERE StudentID = @sid AND Published = 1) END, N'Released by your instructors', 2),
         (N'My average', CASE WHEN @lvl >= 2 THEN ISNULL(CAST(CAST(@avg AS DECIMAL(5,1)) AS NVARCHAR(40)), N'-') END, N'Of your published grades', 2),
         (N'My attendance', CASE WHEN @lvl >= 2 THEN (SELECT ISNULL(CAST(CAST(100.0 * SUM(CAST(Status AS INT)) / NULLIF(COUNT(*), 0) AS DECIMAL(5,1)) AS NVARCHAR(10)) + N'%', N'-')
                            FROM dbo.Attendance WHERE StudentID = @sid) END, N'Lectures attended', 2);
    END

    SELECT Title, Value, Note, Level, sec.fn_LevelName(Level) AS LevelName FROM @k ORDER BY Ord;
END
GO
CREATE PROCEDURE api.usp_Session_Unlock @Token UNIQUEIDENTIFIER, @Password NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student,Guest', N'UNLOCK_SESSION', N'Session', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    DECLARE @uh VARBINARY(32), @salt VARBINARY(16), @enc VARBINARY(256), @stored VARBINARY(64);
    SELECT @uh = UsernameHash, @salt = PasswordSalt, @enc = PasswordEnc FROM dbo.Users WHERE UserID = @uid;
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SET @stored = CONVERT(VARBINARY(64), DecryptByKey(@enc, 1, sec.fn_UserAuth(@uh)));
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH

    IF @stored IS NULL OR @stored <> sec.fn_HashPassword(@Password, @salt)
    BEGIN
        UPDATE dbo.Users SET FailedAttempts = FailedAttempts + 1 WHERE UserID = @uid;
        IF (SELECT FailedAttempts FROM dbo.Users WHERE UserID = @uid) >= 5
        BEGIN
            UPDATE dbo.Users SET FailedAttempts = 0, LockedUntil = DATEADD(MINUTE, 5, GETDATE()) WHERE UserID = @uid;
            UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE SessionToken = @Token;
        END
        EXEC sec.usp_Audit @uid, @role, 'AUTH', N'UNLOCK_SESSION', N'Session', 'DENIED', N'Wrong password on the lock screen';
        THROW 50002, N'Incorrect password.', 1;
    END
    UPDATE dbo.Users SET FailedAttempts = 0 WHERE UserID = @uid;
    EXEC sec.usp_Audit @uid, @role, 'AUTH', N'UNLOCK_SESSION', N'Session', 'ALLOWED', NULL;
END
GO
CREATE PROCEDURE api.usp_Flow_LogClientEvent
    @Token UNIQUEIDENTIFIER, @Action NVARCHAR(60), @Panel NVARCHAR(60), @PanelLevel INT, @Model VARCHAR(12) = 'FLOW'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin,Instructor,TA,Student,Guest', N'CLIENT_FLOW_EVENT', N'GUI', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    IF @Model NOT IN ('FLOW', 'MLS') SET @Model = 'FLOW';
    DECLARE @d NVARCHAR(400) = CONCAT(N'Blocked ', @Action, N' on ', sec.fn_LevelName(@PanelLevel), N' panel "', @Panel, N'" from a ',
                                      sec.fn_LevelName(@lvl), N' session', CASE WHEN @Model = 'MLS' THEN N' (No Write Down)' END);
    EXEC sec.usp_Audit @uid, @role, @Model, @Action, @Panel, 'DENIED', @d;
END
GO

CREATE PROCEDURE api.usp_RoleRequest_Targets @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Student,TA', N'REQUEST_ROLE_UPGRADE', N'RoleRequest', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    SELECT p.ToRole AS Role, sec.fn_LevelName(r.DefaultClearance) AS Clearance
    FROM sec.RoleUpgradePath p
    JOIN sec.RoleClearance r ON r.Role = p.ToRole
    WHERE p.FromRole = @role
    ORDER BY p.ToRole;
END
GO
CREATE PROCEDURE api.usp_RoleRequest_Submit
    @Token UNIQUEIDENTIFIER, @RequestedRole NVARCHAR(20), @Reason NVARCHAR(500), @Comments NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Student,TA', N'REQUEST_ROLE_UPGRADE', N'RoleRequest', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    SET @RequestedRole = LTRIM(RTRIM(@RequestedRole));
    SET @Reason        = LTRIM(RTRIM(@Reason));
    SET @Comments      = NULLIF(LTRIM(RTRIM(@Comments)), N'');

    IF NOT EXISTS (SELECT 1 FROM sec.RoleUpgradePath WHERE FromRole = @role AND ToRole = @RequestedRole)
    BEGIN
        DECLARE @d1 NVARCHAR(400) = CONCAT(N'Requested ', ISNULL(@RequestedRole, N'(none)'), N' as ', @role, N' - not an allowed upgrade');
        EXEC sec.usp_Audit @uid, @role, 'RBAC', N'REQUEST_ROLE_UPGRADE', N'RoleRequest', 'DENIED', @d1;
        DECLARE @m1 NVARCHAR(400) = CONCAT(N'Access denied (RBAC): a ', @role, N' can only request the next role up (',
                ISNULL((SELECT STRING_AGG(ToRole, N', ') FROM sec.RoleUpgradePath WHERE FromRole = @role), N'none'), N').');
        THROW 50010, @m1, 1;
    END
    IF LEN(ISNULL(@Reason, N'')) < 10
        THROW 50050, N'Please give a reason of at least 10 characters.', 1;
    IF EXISTS (SELECT 1 FROM dbo.RoleRequest WHERE UserID = @uid AND Status = N'Pending')
        THROW 50050, N'You already have a pending request. Wait for the administrator''s decision before sending another one.', 1;

    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'W', 2, N'REQUEST_ROLE_UPGRADE', N'RoleRequest';

    INSERT dbo.RoleRequest (UserID, CurrentRole, RequestedRole, Reason, Comments)
    VALUES (@uid, @role, @RequestedRole, @Reason, @Comments);
    DECLARE @id INT = SCOPE_IDENTITY();

    DECLARE @d NVARCHAR(400) = CONCAT(N'Request #', @id, N': ', @role, N' -> ', @RequestedRole, N' submitted (Pending). Role unchanged.');
    EXEC sec.usp_Audit @uid, @role, 'RBAC', N'REQUEST_ROLE_UPGRADE', N'RoleRequest', 'ALLOWED', @d;
    SELECT @id AS RequestID, N'Pending' AS Status;
END
GO
CREATE PROCEDURE api.usp_RoleRequest_Mine @Token UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Student,TA', N'VIEW_OWN_ROLE_REQUESTS', N'RoleRequest', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 2, N'VIEW_OWN_ROLE_REQUESTS', N'RoleRequest';
    SELECT RequestID, CurrentRole, RequestedRole, Reason, Comments, Status, SubmittedAt, DecidedAt, DecisionNote
    FROM dbo.vw_MLS_RoleRequest
    WHERE UserID = @uid
    ORDER BY SubmittedAt DESC, RequestID DESC;
END
GO
CREATE PROCEDURE api.usp_RoleRequest_List @Token UNIQUEIDENTIFIER, @Status NVARCHAR(10) = N'Pending'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'MANAGE_ROLE_REQUESTS', N'RoleRequest', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'MANAGE_ROLE_REQUESTS', N'Users';
    IF @Status IS NOT NULL AND @Status NOT IN (N'Pending', N'Approved', N'Denied')
        THROW 50050, N'Unknown status filter.', 1;
    BEGIN TRY
        EXEC sec.usp_OpenDataKey;
        SELECT r.RequestID, r.UserID,
               CONVERT(NVARCHAR(50), DecryptByKey(u.UsernameEnc)) AS Username,
               COALESCE(s.FullName, i.FullName, st.FullName) AS FullName,
               r.CurrentRole, r.RequestedRole, r.Reason, r.Comments,
               r.SubmittedAt, r.Status, r.DecidedAt, r.DecisionNote
        FROM dbo.vw_MLS_RoleRequest r
        JOIN dbo.Users u ON u.UserID = r.UserID
        LEFT JOIN dbo.Student    s  ON s.StudentID    = u.StudentID
        LEFT JOIN dbo.Instructor i  ON i.InstructorID = u.InstructorID
        LEFT JOIN dbo.Staff      st ON st.StaffID     = u.StaffID
        WHERE @Status IS NULL OR r.Status = @Status
        ORDER BY CASE r.Status WHEN N'Pending' THEN 0 ELSE 1 END, r.SubmittedAt DESC, r.RequestID DESC;
        CLOSE SYMMETRIC KEY SRMS_DataKey;
    END TRY
    BEGIN CATCH CLOSE ALL SYMMETRIC KEYS; THROW; END CATCH
END
GO
CREATE PROCEDURE api.usp_RoleRequest_Approve @Token UNIQUEIDENTIFIER, @RequestID INT, @Note NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'APPROVE_ROLE_REQUEST', N'RoleRequest', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'APPROVE_ROLE_REQUEST', N'Users';
    SET @Note = NULLIF(LTRIM(RTRIM(@Note)), N'');

    DECLARE @target INT, @from NVARCHAR(20), @to NVARCHAR(20), @status NVARCHAR(10), @liveRole NVARCHAR(20),
            @active BIT, @sid INT, @stid INT, @newClr INT, @msg NVARCHAR(400);
    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @target = UserID, @from = CurrentRole, @to = RequestedRole, @status = Status
        FROM dbo.RoleRequest WITH (UPDLOCK, HOLDLOCK)
        WHERE RequestID = @RequestID;
        IF @target IS NULL
            THROW 50050, N'Unknown request.', 1;
        IF @status <> N'Pending'
        BEGIN
            SET @msg = CONCAT(N'This request has already been decided (', @status, N').');
            THROW 50050, @msg, 1;
        END
        IF @target = @uid
            THROW 50010, N'Access denied (RBAC): you cannot decide your own request.', 1;

        SELECT @liveRole = Role, @active = IsActive, @sid = StudentID, @stid = StaffID
        FROM dbo.Users WITH (UPDLOCK) WHERE UserID = @target;
        IF @liveRole <> @from
            THROW 50050, N'The account''s role was changed after this request was submitted. Deny the request instead.', 1;
        IF @active = 0
            THROW 50050, N'The account is disabled. Re-activate it first, or deny the request.', 1;
        IF NOT ((@from = N'Student' AND @to = N'TA' AND @sid IS NOT NULL) OR (@from = N'TA' AND @to = N'Instructor' AND @stid IS NOT NULL))
            THROW 50050, N'The account has no profile matching its current role.', 1;
        SET @newClr = (SELECT DefaultClearance FROM sec.RoleClearance WHERE Role = @to);

        EXEC sec.usp_ChangeRole @target, @to, @newClr;

        EXEC sys.sp_set_session_context N'srms_trusted', 1;
        UPDATE dbo.RoleRequest
        SET Status = N'Approved', DecidedBy = @uid, DecidedAt = GETDATE(), DecisionNote = @Note
        WHERE RequestID = @RequestID;

        EXEC sys.sp_set_session_context N'srms_trusted', 0;

        UPDATE sec.UserSession SET EndedAt = GETDATE() WHERE UserID = @target AND EndedAt IS NULL;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC sys.sp_set_session_context N'srms_trusted', 0;
        THROW;
    END CATCH

    DECLARE @d NVARCHAR(400) = CONCAT(N'Request #', @RequestID, N' approved: user #', @target, N' ', @from, N' -> ', @to,
                                      N', clearance ', sec.fn_LevelName(@newClr), N'. Users.Role updated, sessions ended.');
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'APPROVE_ROLE_REQUEST', N'Users', 'ALLOWED', @d;
    SELECT @RequestID AS RequestID, N'Approved' AS Status, @to AS NewRole;
END
GO
CREATE PROCEDURE api.usp_RoleRequest_Deny @Token UNIQUEIDENTIFIER, @RequestID INT, @Note NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @uid INT, @role NVARCHAR(20), @lvl INT;
    EXEC sec.usp_Authorize @Token, N'Admin', N'DENY_ROLE_REQUEST', N'RoleRequest', @uid OUTPUT, @role OUTPUT, @lvl OUTPUT;
    EXEC sec.usp_CheckMLS @uid, @role, @lvl, 'R', 4, N'DENY_ROLE_REQUEST', N'Users';
    SET @Note = NULLIF(LTRIM(RTRIM(@Note)), N'');

    DECLARE @target INT, @from NVARCHAR(20), @to NVARCHAR(20), @status NVARCHAR(10), @msg NVARCHAR(400);
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @target = UserID, @from = CurrentRole, @to = RequestedRole, @status = Status
        FROM dbo.RoleRequest WITH (UPDLOCK, HOLDLOCK)
        WHERE RequestID = @RequestID;
        IF @target IS NULL
            THROW 50050, N'Unknown request.', 1;
        IF @status <> N'Pending'
        BEGIN
            SET @msg = CONCAT(N'This request has already been decided (', @status, N').');
            THROW 50050, @msg, 1;
        END
        IF @target = @uid
            THROW 50010, N'Access denied (RBAC): you cannot decide your own request.', 1;

        EXEC sys.sp_set_session_context N'srms_trusted', 1;
        UPDATE dbo.RoleRequest
        SET Status = N'Denied', DecidedBy = @uid, DecidedAt = GETDATE(), DecisionNote = @Note
        WHERE RequestID = @RequestID;
        EXEC sys.sp_set_session_context N'srms_trusted', 0;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC sys.sp_set_session_context N'srms_trusted', 0;
        THROW;
    END CATCH

    DECLARE @d NVARCHAR(400) = CONCAT(N'Request #', @RequestID, N' denied: user #', @target, N' stays ', @from,
                                      N' (asked for ', @to, N'). Users.Role unchanged.');
    EXEC sec.usp_Audit @uid, @role, 'ADMIN', N'DENY_ROLE_REQUEST', N'RoleRequest', 'ALLOWED', @d;
    SELECT @RequestID AS RequestID, N'Denied' AS Status;
END
GO

CREATE ROLE Admin;
CREATE ROLE Instructor;
CREATE ROLE TA;
CREATE ROLE Student;
CREATE ROLE GuestRole;
CREATE ROLE GatewayRole;

CREATE USER app_admin      WITHOUT LOGIN;  ALTER ROLE Admin      ADD MEMBER app_admin;
CREATE USER app_instructor WITHOUT LOGIN;  ALTER ROLE Instructor ADD MEMBER app_instructor;
CREATE USER app_ta         WITHOUT LOGIN;  ALTER ROLE TA         ADD MEMBER app_ta;
CREATE USER app_student    WITHOUT LOGIN;  ALTER ROLE Student    ADD MEMBER app_student;
CREATE USER app_guest      WITHOUT LOGIN;  ALTER ROLE GuestRole      ADD MEMBER app_guest;
CREATE USER app_gateway    WITHOUT LOGIN;  ALTER ROLE GatewayRole    ADD MEMBER app_gateway;
GO
REVOKE CONNECT FROM guest;
REVOKE EXECUTE ON SCHEMA::api FROM public;
REVOKE SELECT  ON SCHEMA::dbo FROM public;

DENY SELECT, INSERT, UPDATE, DELETE, REFERENCES ON SCHEMA::dbo
     TO Admin, Instructor, TA, Student, GuestRole, GatewayRole;
DENY SELECT, INSERT, UPDATE, DELETE, REFERENCES, EXECUTE ON SCHEMA::sec
     TO Admin, Instructor, TA, Student, GuestRole, GatewayRole;

GRANT EXECUTE ON api.usp_Login TO GatewayRole;

GRANT EXECUTE ON api.usp_Logout              TO Admin, Instructor, TA, Student, GuestRole;
GRANT EXECUTE ON api.usp_SetSessionLevel     TO Admin, Instructor, TA, Student, GuestRole;
GRANT EXECUTE ON api.usp_Course_List         TO Admin, Instructor, TA, Student, GuestRole;
GRANT EXECUTE ON api.usp_Flow_LogClientEvent TO Admin, Instructor, TA, Student, GuestRole;
GRANT EXECUTE ON api.usp_Session_Unlock      TO Admin, Instructor, TA, Student, GuestRole;
GRANT EXECUTE ON api.usp_Dashboard           TO Admin, Instructor, TA, Student;

GRANT EXECUTE ON api.usp_MyProfile_Get       TO Admin, Instructor, TA, Student;
GRANT EXECUTE ON api.usp_ChangeMyPassword    TO Admin, Instructor, TA, Student;
GRANT EXECUTE ON api.usp_Course_Mine         TO Admin, Instructor, TA, Student;
GRANT EXECUTE ON api.usp_Attendance_List     TO Admin, Instructor, TA, Student;

GRANT EXECUTE ON api.usp_MyProfile_Update    TO Admin, Instructor, TA;
GRANT EXECUTE ON api.usp_Attendance_Record   TO Admin, Instructor, TA;
GRANT EXECUTE ON api.usp_Students_List       TO Admin, Instructor, TA;
GRANT EXECUTE ON api.usp_Stats_Attendance    TO Admin, Instructor, TA;
GRANT EXECUTE ON api.usp_Stats_Department    TO Admin, Instructor, TA;

GRANT EXECUTE ON api.usp_Grades_List         TO Admin, Instructor;
GRANT EXECUTE ON api.usp_Grade_Save          TO Admin, Instructor;
GRANT EXECUTE ON api.usp_Grade_Publish       TO Admin, Instructor;
GRANT EXECUTE ON api.usp_Course_UpdateInfo   TO Admin, Instructor;
GRANT EXECUTE ON api.usp_Disciplinary_List   TO Admin, Instructor;
GRANT EXECUTE ON api.usp_Stats_CourseGrades  TO Admin, Instructor, Student;
GRANT EXECUTE ON api.usp_MyGrades            TO Student;

GRANT EXECUTE ON api.usp_Admin_ListUsers        TO Admin;
GRANT EXECUTE ON api.usp_Admin_UnlinkedProfiles TO Admin;
GRANT EXECUTE ON api.usp_Admin_CreateProfile    TO Admin;
GRANT EXECUTE ON api.usp_Admin_CreateUser       TO Admin;
GRANT EXECUTE ON api.usp_Admin_UpdateUser       TO Admin;
GRANT EXECUTE ON api.usp_Admin_ResetPassword    TO Admin;
GRANT EXECUTE ON api.usp_Audit_List             TO Admin;
GRANT EXECUTE ON api.usp_Audit_Summary          TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_Overview      TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_Save          TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_Staffing      TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_SetInstructor TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_SetTA         TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_Roster        TO Admin;
GRANT EXECUTE ON api.usp_Admin_Course_SetEnrollment TO Admin;
GRANT EXECUTE ON api.usp_Disciplinary_Add       TO Admin;

GRANT EXECUTE ON api.usp_RoleRequest_Targets TO Student, TA;
GRANT EXECUTE ON api.usp_RoleRequest_Submit  TO Student, TA;
GRANT EXECUTE ON api.usp_RoleRequest_Mine    TO Student, TA;
GRANT EXECUTE ON api.usp_RoleRequest_List    TO Admin;
GRANT EXECUTE ON api.usp_RoleRequest_Approve TO Admin;
GRANT EXECUTE ON api.usp_RoleRequest_Deny    TO Admin;

DENY EXECUTE ON api.usp_Grades_List      TO TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Grade_Save       TO TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Grade_Publish    TO TA, Student, GuestRole;
DENY EXECUTE ON api.usp_MyProfile_Update TO Student, GuestRole;
DENY EXECUTE ON api.usp_MyProfile_Get    TO GuestRole;
DENY EXECUTE ON api.usp_Attendance_Record TO Student, GuestRole;
DENY EXECUTE ON api.usp_Attendance_List  TO GuestRole;
DENY EXECUTE ON api.usp_Admin_ListUsers  TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_CreateUser TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_UpdateUser TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_ResetPassword TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_CreateProfile TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Audit_List       TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Audit_Summary    TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Dashboard        TO GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_Overview      TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_Save          TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_Staffing      TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_SetInstructor TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_SetTA         TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_Roster        TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Admin_Course_SetEnrollment TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_RoleRequest_Targets TO Admin, Instructor, GuestRole;
DENY EXECUTE ON api.usp_RoleRequest_Submit  TO Admin, Instructor, GuestRole;
DENY EXECUTE ON api.usp_RoleRequest_Mine    TO Admin, Instructor, GuestRole;
DENY EXECUTE ON api.usp_RoleRequest_List    TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_RoleRequest_Approve TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_RoleRequest_Deny    TO Instructor, TA, Student, GuestRole;
DENY EXECUTE ON api.usp_Login            TO Admin, Instructor, TA, Student, GuestRole;
GO

CREATE CERTIFICATE SRMS_SignCert
    ENCRYPTION BY PASSWORD = N'$(SignPassword)'
    WITH SUBJECT = N'SRMS procedure signing certificate', EXPIRY_DATE = '2035-12-31';
CREATE USER srms_keyaccess FROM CERTIFICATE SRMS_SignCert;
GRANT VIEW DEFINITION ON SYMMETRIC KEY::SRMS_DataKey TO srms_keyaccess;
GRANT CONTROL         ON CERTIFICATE::SRMS_EncCert   TO srms_keyaccess;
GO
DECLARE @p SYSNAME, @s NVARCHAR(MAX);
DECLARE pc CURSOR LOCAL FAST_FORWARD FOR
    SELECT QUOTENAME(SCHEMA_NAME(schema_id)) + N'.' + QUOTENAME(name)
    FROM sys.procedures WHERE SCHEMA_NAME(schema_id) = N'api' OR (SCHEMA_NAME(schema_id) = N'sec' AND name IN (N'usp_OpenDataKey', N'usp_CreateUserCore'));
OPEN pc; FETCH NEXT FROM pc INTO @p;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @s = N'ADD SIGNATURE TO ' + @p + N' BY CERTIFICATE SRMS_SignCert WITH PASSWORD = N''$(SignPassword)'';';
    EXEC (@s);
    FETCH NEXT FROM pc INTO @p;
END
CLOSE pc; DEALLOCATE pc;
ALTER CERTIFICATE SRMS_SignCert REMOVE PRIVATE KEY;
GO

OPEN SYMMETRIC KEY SRMS_DataKey DECRYPTION BY CERTIFICATE SRMS_EncCert WITH PASSWORD = N'$(EncPassword)';

INSERT dbo.Staff (StaffType, FullName, Email, PhoneEnc) VALUES
 (N'Admin', N'Admin',         N'admin@srms.edu',       EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'01000000001')),
 (N'TA',    N'Omar Khaled',   N'omar.khaled@srms.edu', EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'01000000002')),
 (N'TA',    N'Mona Farouk',   N'mona.farouk@srms.edu', EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'01000000003'));

INSERT dbo.Instructor (FullName, Email, PhoneEnc) VALUES
 (N'Dr. Ahmed Hassan',  N'ahmed.hassan@srms.edu',  EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'01100000001')),
 (N'Dr. Laila Mostafa', N'laila.mostafa@srms.edu', EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'01100000002'));

INSERT dbo.Course (CourseName, Description, PublicInfo) VALUES
 (N'Database Security', N'Access control, inference, flow control, MLS and encryption in DBMSs.',
  N'3 credit hours - Sunday 10:00, Hall B2. Open to CS and IS students.'),
 (N'Data Analysis Algorithms', N'Sorting, searching, graph and clustering algorithms for analysing data, with complexity analysis.',
  N'3 credit hours - Monday 12:00, Hall A1.'),
 (N'Data Management', N'Data modelling, data quality, storage, backup and governance of organisational data.',
  N'3 credit hours - Tuesday 09:00, Lab 3.'),
 (N'Machine Learning', N'Supervised and unsupervised learning, evaluation and model selection.',
  N'3 credit hours - Wednesday 14:00, Hall C1. Limited seats.'),
 (N'Advanced Database', N'Query optimisation, transactions and concurrency, indexing and distributed databases.',
  N'3 credit hours - Thursday 10:00, Hall B1.'),
 (N'Basic Of Ai Programming Skills', N'Python for AI: data handling, NumPy, simple search and first machine learning programs.',
  N'2 credit hours - Thursday 13:00, Lab 2.');
INSERT dbo.Teaching (CourseID, InstructorID) VALUES (1, 1), (2, 1), (3, 2), (4, 2), (5, 1), (6, 2);

DECLARE @students TABLE (No NVARCHAR(20), Name NVARCHAR(100), Email NVARCHAR(100), Phone NVARCHAR(20), DOB DATE, Dept NVARCHAR(50));
INSERT @students VALUES
 (N'20210001', N'Ali Mahmoud',    N'ali.mahmoud@students.srms.edu',   N'01200000001', '2003-02-11', N'Computer Science'),
 (N'20210002', N'Nour Samir',     N'nour.samir@students.srms.edu',    N'01200000002', '2003-07-23', N'Computer Science'),
 (N'20210003', N'Karim Youssef',  N'karim.youssef@students.srms.edu', N'01200000003', '2002-11-05', N'Computer Science'),
 (N'20210004', N'Hana Ibrahim',   N'hana.ibrahim@students.srms.edu',  N'01200000004', '2003-04-30', N'Information Systems'),
 (N'20210005', N'Yara Nabil',     N'yara.nabil@students.srms.edu',    N'01200000005', '2003-09-14', N'Information Systems'),
 (N'20210006', N'Ziad Fathy',     N'ziad.fathy@students.srms.edu',    N'01200000006', '2002-12-19', N'Information Systems'),
 (N'20210007', N'Salma Hesham',   N'salma.hesham@students.srms.edu',  N'01200000007', '2003-01-27', N'Artificial Intelligence'),
 (N'20210008', N'Tarek Adel',     N'tarek.adel@students.srms.edu',    N'01200000008', '2003-06-08', N'Artificial Intelligence');
INSERT dbo.Student (StudentNoEnc, StudentNoHash, FullName, Email, PhoneEnc, DOB, Department)
SELECT EncryptByKey(Key_GUID(N'SRMS_DataKey'), No), HASHBYTES('SHA2_256', No), Name, Email,
       EncryptByKey(Key_GUID(N'SRMS_DataKey'), Phone), DOB, Dept
FROM @students ORDER BY No;

INSERT dbo.Enrollment (StudentID, CourseID) VALUES
 (1,1),(2,1),(3,1),(4,1),(5,1),
 (1,2),(2,2),(3,2),(6,2),
 (4,3),(5,3),(6,3),(7,3),(8,3),
 (7,4),(8,4),
 (2,5),(3,5),(4,5),(5,5),
 (5,6),(6,6),(7,6),(8,6);

INSERT dbo.TA_Assignment (StaffID, CourseID) VALUES (2,1),(2,3),(3,2),(3,5),(3,6);

DECLARE @g TABLE (S INT, C INT, G DECIMAL(5,2));
INSERT @g VALUES
 (1,1,91),(2,1,84.5),(3,1,77),(4,1,88),(5,1,69.5),
 (1,2,95),(2,2,72),(3,2,81),(6,2,64),
 (4,3,79),(5,3,86),(6,3,90),(7,3,73.5),(8,3,82),
 (7,4,94),(8,4,58),
 (2,5,76),(3,5,88.5),(4,5,92),(5,5,67),
 (5,6,85),(6,6,71.5),(7,6,96),(8,6,80);
INSERT dbo.Grades (StudentID, CourseID, GradeEnc, EnteredBy, Published, ClearanceLevel, DateEntered)
SELECT S, C, EncryptByKey(Key_GUID(N'SRMS_DataKey'), CONVERT(NVARCHAR(10), G), 1, sec.fn_GradeAuth(S, C)),
       NULL, CASE WHEN C = 2 THEN 0 ELSE 1 END, CASE WHEN C = 2 THEN 3 ELSE 2 END, DATEADD(DAY, -7, GETDATE())
FROM @g;

INSERT dbo.Attendance (StudentID, CourseID, SessionDate, Status, DateRecorded)
SELECT e.StudentID, e.CourseID, d.SessionDate,
       CASE WHEN (e.StudentID + e.CourseID + DAY(d.SessionDate)) % 5 = 0 THEN 0 ELSE 1 END,
       DATEADD(HOUR, 2, CAST(d.SessionDate AS DATETIME))
FROM dbo.Enrollment e
CROSS JOIN (VALUES (DATEADD(DAY, -21, CAST(GETDATE() AS DATE))),
                   (DATEADD(DAY, -14, CAST(GETDATE() AS DATE))),
                   (DATEADD(DAY,  -7, CAST(GETDATE() AS DATE)))) d(SessionDate);

INSERT dbo.DisciplinaryRecord (StudentID, IncidentDate, DescriptionEnc) VALUES
 (3, DATEADD(DAY, -40, CAST(GETDATE() AS DATE)), EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'Academic integrity hearing: shared lab solution. Formal warning issued.')),
 (6, DATEADD(DAY, -12, CAST(GETDATE() AS DATE)), EncryptByKey(Key_GUID(N'SRMS_DataKey'), N'Unauthorised access attempt on the lab server. Case referred to the dean.'));

DECLARE @x INT;
EXEC sec.usp_CreateUserCore N'admin',  N'Admin@123', N'Admin',      4, NULL, NULL, 1, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'ahmed',  N'Instr@123', N'Instructor', 3, NULL, 1, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'laila',  N'Instr@123', N'Instructor', 3, NULL, 2, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'omar',   N'Ta@12345',  N'TA',         2, NULL, NULL, 2, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'mona',   N'Ta@12345',  N'TA',         2, NULL, NULL, 3, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'ali',    N'Stud@123',  N'Student',    2, 1, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'nour',   N'Stud@123',  N'Student',    2, 2, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'karim',  N'Stud@123',  N'Student',    2, 3, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'hana',   N'Stud@123',  N'Student',    2, 4, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'yara',   N'Stud@123',  N'Student',    2, 5, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'ziad',   N'Stud@123',  N'Student',    2, 6, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'salma',  N'Stud@123',  N'Student',    2, 7, NULL, NULL, @x OUTPUT;
EXEC sec.usp_CreateUserCore N'guest',  N'Guest@123', N'Guest',      1, NULL, NULL, NULL, @x OUTPUT;

INSERT dbo.RoleRequest (UserID, CurrentRole, RequestedRole, Reason, Comments, SubmittedAt)
SELECT UserID, N'Student', N'TA',
       N'I finished Database Security and would like to help in its SQL labs this term.',
       N'Available on Sundays and Tuesdays.', DATEADD(DAY, -2, GETDATE())
FROM dbo.Users WHERE StudentID = 3;
INSERT dbo.RoleRequest (UserID, CurrentRole, RequestedRole, Reason, Comments, SubmittedAt)
SELECT UserID, N'TA', N'Instructor',
       N'I have assisted in three courses and completed my PhD; I am ready to teach a course.',
       NULL, DATEADD(DAY, -1, GETDATE())
FROM dbo.Users WHERE StaffID = 3;

CLOSE SYMMETRIC KEY SRMS_DataKey;
GO
PRINT N'SRMS database created successfully.';
GO
