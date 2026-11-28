- T4C System

"Time for Class System" is an academic scheduling web application with a Dart / Flutter interface, a Python API, and a SQLite database. Its screens and workflows follow the supplied Class Scheduling System project brief.

This delivery contains the application source, backend tests, Flutter widget tests, and the requirements checklist. The backend passed 37 tests. The Flutter SDK was unavailable in the build environment and its download was blocked, so the Flutter frontend has **not been compiled, analyzed by Dart, or visually tested**. There is no prebuilt web bundle or hosted deployment in this package. Run the Flutter checks below before presenting the application.

-- Start on Windows

Install Flutter with web support, Python 3.11 or newer, and Chrome. Make sure `flutter` and `py` are available in your terminal. Flutter setup: https://docs.flutter.dev/install

Extract the ZIP, open PowerShell inside `t4c_system`, and run:

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r server/requirements.txt
flutter pub get
flutter analyze
flutter test --platform chrome
flutter build web --no-web-resources-cdn
.\.venv\Scripts\python.exe server/app.py --init-admin
.\.venv\Scripts\python.exe server/app.py --seed-demo
.\.venv\Scripts\python.exe server/app.py
```

Open **http://localhost:8080** and sign in with the account you just created. Passwords are hidden while you type them in the terminal. No default password is shipped. The demo-data step is optional and should run only once on an empty academic database.

After the first setup, start the app with:

```powershell
.\.venv\Scripts\python.exe server/app.py
```

After Dart changes, rebuild with `flutter build web --no-web-resources-cdn`, then refresh the browser. Do not run `flutter create .` over the delivered sources.

-- Start on macOS or Linux

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r server/requirements.txt
flutter pub get
flutter analyze
flutter test --platform chrome
flutter build web --no-web-resources-cdn
.venv/bin/python server/app.py --init-admin
.venv/bin/python server/app.py --seed-demo
.venv/bin/python server/app.py
```

The app serves the compiled Flutter files and its API from one origin. `--no-web-resources-cdn` keeps Flutter rendering resources in the local build. Dependency installation and the first build still need internet access. Python's included server is intended for local coursework and evaluation; it is not a production application server.

-- Included workflows

- Dashboard: real resource totals, conflict audit, quick actions, and schedule overview.
- Schedules: create, validate, edit, delete, search, filter, and paginate. Each record has a subject, instructor, room, section, days, start/end time, semester, and school year.
- Rooms: capacity, location, maintenance state, current-use indication, and utilization summary.
- Subjects: code, name, credit units, department, optional description, and a desktop side editor.
- Instructors: department, available days/hours, and computed teaching load.
- Sections: class group, grade/year level, and student count.
- Reports: class schedules, instructor loads, room utilization, and section schedules. Each supports preview, printing, and PDF export; all four can be exported together.
- Account: password changes; administrators can create accounts with specific roles.

| Role | Read and report | Manage schedules | Manage resources | Create users |
| --- | --- | --- | --- | --- |
| Admin | Yes | Yes | Yes | Yes |
| Scheduler | Yes | Yes | No | No |
| Viewer | Yes | No | No | No |

Server-side rules enforce these permissions even if someone sends a request outside the UI. Every signed-in user can change their own password.

-- Build a schedule

1. Select the semester and school year at the top of the workspace.
2. Add rooms, subjects, instructors, and sections, or use the optional demo records.
3. Open **Schedules** and choose its four resources.
4. Select individual days. Enter times in 24-hour `HH:MM` format.
5. Use **Validate schedule** for feedback, then **Save schedule**. Saving independently repeats all checks.
6. To edit, use the pencil beside an existing schedule. To delete, use its trash action and confirm.

A class is rejected if it overlaps another assignment for its instructor, room, or section in the same semester and school year. Duplicate entries, unavailable instructors, maintenance rooms, undersized rooms, invalid time ranges, and missing resources are also rejected. End-to-start meetings are allowed, for example 08:00–09:00 followed by 09:00–10:00. Overnight meetings are not supported.

Resource changes that would invalidate existing assignments are blocked. Assigned resources cannot be deleted until their schedules are reassigned or removed. Validation and saving share a SQLite transaction to prevent double-booking from concurrent requests.

-- Reports and calculation rules

Choose the academic period in the header. Reports additionally allow all years/all semesters and instructor/room/section filters. Preview and Print open an authenticated report tab. Use its **Print / Save as PDF** button for the browser print dialog. Export PDF returns a generated PDF directly; ReportLab is required for this route.

- Hours = meeting duration × number of meeting days. Multi-term reports show the sum of weekly hours for the selected terms, not hours in one real calendar week.
- Teaching load counts subject units once per instructor + subject + section + term. Splitting a class across several records does not duplicate its units.
- Utilization uses a documented fixed 168-hour weekly window (7 × 24 hours). The dashboard room page uses all rooms in the selected term; the room report uses active assigned terms per room. This is a transparent baseline, not a campus opening-hours percentage.
- Peak usage identifies the earliest encountered highest concurrent class count within an individual academic term. It does not combine unrelated semesters.
- Enrolled-student counts sum distinct sections, avoiding duplication across their subjects.
- Room **In Use** is computed from the selected term and the device's current local weekday/time. There are no semester date boundaries, holiday exceptions, or configured campus timezone yet. Use a campus-local clock (for example Asia/Manila) and select the current term. Refresh to update status.

-- Test and inspect

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s server -v
flutter analyze
flutter test --platform chrome
dart format lib test
flutter build web --no-web-resources-cdn
```

The browser platform is required for these widget tests because the app uses browser HTTP and window APIs. The Python tests use temporary databases and do not touch your actual records.

See `docs/REQUIREMENTS.md` for the PDF-to-implementation mapping and a manual acceptance checklist. See `docs/VALIDATION.md` for what was and was not verified during creation.

-- Data and deployment boundaries

Your records live in `data/t4c.sqlite3` after initialization. Do not commit this database or distribute it with passwords or real student data. To back up, stop the server and copy the entire `data` directory. SQLite foreign keys preserve relational integrity. No accounts or real user records are bundled.

Passwords use PBKDF2-HMAC-SHA256 with random salts and 600,000 iterations. Sessions last eight hours and use HttpOnly/SameSite cookies, hashed session identifiers, and CSRF tokens. Password changes revoke all sessions. Login failures are limited to eight per username + source IP in 15 minutes. Public hosting needs a hardened HTTPS application-server/reverse-proxy configuration, trusted client-IP handling, request limits, backups, and deployment review. The default host is loopback only.

For a configured HTTPS origin, set `T4C_ORIGIN=https://your-domain.example`; this also enables Secure cookies. Set `T4C_DB` to change the database path. Do not expose the loopback development server directly to the internet.

Optional Flutter live-development mode uses the same hostname in both URLs:

```powershell
- Terminal 1
$env:T4C_ORIGIN="http://localhost:5173"
.\.venv\Scripts\python.exe server/app.py
# Terminal 2
flutter run -d chrome --web-hostname localhost --web-port 5173 --dart-define=API_BASE=http://localhost:8080
```

Restart the server with its default origin for the compiled single-origin build. Do not mix `127.0.0.1` and `localhost` in browser URLs, because strict cookies rely on a matching site.

-- Project structure

```text
t4c_system/
  lib/main.dart              Flutter screens and forms
  lib/api.dart               HTTP client and report navigation
  web/                       Flutter browser entry point
  server/app.py              API, database, permissions, conflicts, reports
  server/test_app.py         37 automated backend tests
  server/requirements.txt    PDF generation dependency
  test/ui_test.dart          Browser widget tests (not yet executed)
  docs/REQUIREMENTS.md       Project requirement and layout mapping
  docs/VALIDATION.md         Verification record and remaining checks
  pubspec.yaml              Flutter project dependencies
```

The roadmap slide's automatic timetable generation, optimization, SMS/email alerts, and student portal remain future features. This version implements the specified assisted scheduling workflow, with computed workload and PDF export already included.
