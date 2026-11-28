# T4C System — project compliance map

Source: the supplied **Class Scheduling System.pdf**, prepared by Eduardo S. Gallenito on 14 November 2026. Page references are PDF page numbers (1-based). Application name: **T4C System / Time for Class System**.

“Implemented” below means present in source. The Flutter frontend must still be compiled and visually checked on a machine with Flutter installed.

| PDF reference | Required content / layout | Implementation |
| --- | --- | --- |
| pp. 2–5 | Centralized instructors, subjects, rooms, sections, time slots | Related SQLite tables and Flutter resource pages; time slots belong to schedule records |
| p. 6 | Login, secure credentials, role access, password changes | Login, Account screen, PBKDF2 hashes, session cookies, CSRF validation, admin/scheduler/viewer roles |
| pp. 7–9 | Assign → validate → commit; block conflicts | Server conflict engine and transactional write; separate Validate and Save actions |
| p. 8 | Sidebar, dashboard greeting, academic period and admin identity | Dark teal sidebar, greeting, header term/year selectors, signed-in user and role |
| p. 8 | Four total cards | Instructors, rooms, subjects, and term-filtered schedules |
| p. 8 | Conflict panel beside Quick Actions | Desktop two-column panels, stacked on narrow screens; real conflict audit instead of hardcoded sample errors |
| p. 9 | Left schedule form; right conflict banner and existing-schedules table | Wide-screen split view; stacked layout on smaller screens; conditional live error notice above table |
| p. 9 | Subject, instructor, room, section, day/time, semester, year | Four dropdowns, explicit day chips, validated 24-hour start/end inputs; term/year selectors in workspace header and repeated in form |
| p. 9 | Existing table with subject, instructor, room, section, days, time | All columns plus edit/delete actions, query/filter controls, pagination, horizontal scrolling |
| p. 10 | Room search, status filter, table, utilization side panel | Capacity/location/status/actions, pagination, usage ring and counts, report link |
| p. 11 | Subject search, department and unit filters, table, side editor | All fields: code, name, units, department, optional description; Save and Cancel |
| p. 12 | Instructor search/filter, availability, teaching load, actions | Department filter; days and start/end availability; computed term-specific units |
| pp. 13–14 | Four report cards and filters | Class Schedule, Instructor Load, Room Utilization, Section Schedule; year/term/instructor/room/section filters |
| pp. 13–14 | Print, PDF export, export all | Authenticated HTML previews, browser print, generated PDF for one or all reports |
| p. 13 | Totals, load, utilization, peak usage, students and time blocks | Computed report summaries and report tables; formulas documented in README |
| p. 15 | Relational Users, Instructors, Subjects, Rooms, Sections, Schedules | SQLite IDs and foreign keys; unique subject codes, room names, section names, usernames; schedule references a stable subject ID while code remains unique |
| p. 16 | Printable sample schedule | Real report rows with assigned subject, instructor, room, days, and times |
| p. 17 | Future auto-generation, optimization, alerts, student portal | Explicit roadmap; not represented as implemented. Workload computation and PDF export are already included |

## Design choices

The source preserves the PDF's information hierarchy and desktop layout patterns without copying its sample counts or deliberately conflicting records. Branding uses the requested T4C name, dark teal navigation, white content cards, slate text, and green confirmation states. Color is accompanied by text and icons. Flutter semantics are enabled; forms have persistent labels, buttons have tooltips where needed, and dialogs use Material focus handling. Data tables scroll horizontally rather than dropping columns. These behaviors still need browser and screen-reader verification.

Semester names are 1st Semester, 2nd Semester, and Summer rather than the PDF's sample “Fall 2026.” The 2026-2027 demo data uses 1st Semester. The time picker is an explicit 24-hour text field with both client and server validation. The PDF does not provide institutional semester dates, time-zone settings, opening hours, or real academic records; assumptions are stated in the README rather than silently invented.

## Manual acceptance checklist

Run after installing Flutter and building the app.

- [ ] `flutter analyze`, Chrome widget tests, and the release web build complete successfully.
- [ ] Log in with the administrator created during setup; wrong credentials show a readable error.
- [ ] At 1440px, the sidebar and four dashboard totals are visible; conflict and quick-action panels sit side by side.
- [ ] At 1366px, the schedule editor sits beside the table; all table columns remain reachable by horizontal scrolling.
- [ ] At 390px, navigation opens from the menu, panels stack, and no controls fall offscreen.
- [ ] Keyboard Tab reaches inputs and actions; dialogs contain focus and Escape closes them.
- [ ] At 200% text size, form labels, notices, and report controls remain usable.
- [ ] Screen-reader announcements identify input labels, action names, selected days, and validation errors.
- [ ] Create, edit, search, filter, and delete an unassigned room, subject, instructor, and section.
- [ ] The subject side editor changes to the selected row and Cancel clears editing.
- [ ] Create a conflict-free schedule, reload the browser, and confirm persistence.
- [ ] Recreate a demo schedule exactly; saving is rejected as a duplicate.
- [ ] Overlap only the instructor, only the room, and only the section; each is rejected.
- [ ] Try an unavailable instructor, maintenance room, insufficient capacity, zero days, and end-before-start; each is rejected.
- [ ] Schedule an adjacent meeting ending/starting at the same time; it is allowed.
- [ ] Change the semester or school year; unrelated terms do not conflict.
- [ ] Reduce an assigned room's capacity below enrollment; the update is rejected and its old value remains.
- [ ] Edit an existing schedule without changing it; it does not conflict with itself.
- [ ] Remove a schedule; then delete its now-unassigned resources as appropriate.
- [ ] Create viewer and scheduler accounts and verify the role matrix using separate browser sessions.
- [ ] Change a password; existing sessions are invalidated and the new password works.
- [ ] Preview, print, and export each of the four reports; filters and totals match the displayed records.
- [ ] Export PDF (all); confirm all four report types and summaries are present.
- [ ] Close and restart the server; existing records remain available.
