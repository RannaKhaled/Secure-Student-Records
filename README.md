# Secure Student Records Management System

A desktop app for managing student records, where the database enforces the security rules. It is built with C# (.NET 10, Windows Forms) and SQL Server.

The app never reads or writes a table directly. Every screen calls a stored procedure, and the procedure checks the user's session, role and clearance before it does anything.

![Pending role requests](docs/images/role-requests.png)

## Security features

| Feature | How it works |
|---|---|
| Access control | Five roles: Admin, Instructor, TA, Student and Guest. Each role can run only the procedures it needs, and direct table access is denied to all of them. |
| Inference control | Averages and rates are hidden when fewer than three students are behind them. |
| Flow control | Triggers block writing secret data to a lower level. Copy, export and print are blocked on Secret and Top Secret screens. |
| Multilevel security | Bell-LaPadula: no read up and no write down, across four levels. |
| Encryption | Grades, student IDs, phone numbers and usernames are stored with AES-256. Passwords are salted, hashed with SHA-512 10,000 times, then encrypted. |
| Sign-in | Five wrong passwords lock the account for five minutes. Sessions expire after 30 minutes without activity. |
| Audit log | Denied operations are recorded with the user, the action and the security rule that stopped them. |

Students and TAs can also ask for the next role up. Nothing changes until an Admin approves the request.

Statistics for small groups are hidden:

![A department with fewer than three students is hidden](docs/images/inference-control.png)

Copying secret grades is blocked and logged:

![Copying secret grades is blocked and logged](docs/images/flow-control.png)

## Architecture

![Architecture](docs/images/architecture.png)

![Database tables](docs/images/database.png)

## Run it

You need Windows, the .NET 10 SDK, SQL Server 2022 (Express is enough) and `sqlcmd`.

1. Clone the repository:

   ```powershell
   git clone https://github.com/RannaKhaled/Secure-Student-Records.git
   cd Secure-Student-Records
   ```

2. Create the database, using your own server name:

   ```powershell
   powershell -ExecutionPolicy Bypass -File setup.ps1 -Server ".\SQLEXPRESS"
   ```

   The script generates new random passwords for the encryption certificates each time, so none are stored in this repository. It stops if a database named `SRMS` already exists. Add `-Recreate` to delete that database and create it again.

3. Start the app:

   ```powershell
   dotnet run --project SRMS.App
   ```

   If your server isn't `.\SQLEXPRESS`, choose **Database connection settings** on the sign-in screen.

### Demo accounts

All the people and records are made up.

| Role | Username | Password |
|---|---|---|
| Admin | `admin` | `Admin@123` |
| Instructor | `ahmed` | `Instr@123` |
| TA | `omar` | `Ta@12345` |
| Student | `ali` | `Stud@123` |
| Guest | `guest` | `Guest@123` |

## Tests

```powershell
powershell -ExecutionPolicy Bypass -File setup.ps1 -Server ".\SQLEXPRESS" -Recreate -Test
```

This runs 100 SQL tests and then leaves a clean database. The tests sign in as each role and try things that role shouldn't be able to do, such as reading another student's grades, approving their own request or moving an encrypted grade to another row.

| Test file | Covers | Tests |
|---|---|---:|
| `02_Security_Tests.sql` | The security rules, sign-in and encryption | 62 |
| `04_PartB_RoleRequest_Tests.sql` | Role requests | 27 |
| `05_RoleEdit_Tests.sql` | Role changes by an Admin | 8 |
| `06_Inference_Session_Tests.sql` | Inference and session attacks | 3 |

## Project structure

```
Database/     database script and SQL tests
SRMS.App/     Windows Forms app
  Data/       connection, session and procedure calls
  Security/   clearance levels, copy/export blocking, idle lock
  Forms/      sign-in, main window and dialogs
  UI/         one panel per screen and shared controls
setup.ps1     creates the database and runs the tests
```

## Known limits

- The password that opens the encryption key is stored inside a database procedure, so the database owner can read it. A real system would keep the key outside the database.
- The app connects with a Windows account that can switch to every role's database user. In production, a separate service should hold that connection.
- SQL Server has no built-in bcrypt or Argon2, so passwords use repeated SHA-512.

## About

A university team project for a Database Security course. I worked on the role request screens, inference control and academic management.
