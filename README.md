# DocStudy

A native study planner for macOS, in the same look as DocShelf and DocMark. Each course is a
**module** with its own folders, tasks and study blocks.

- **Modules** connect to any number of local folders. A built-in file browser shows them with a
  breadcrumb, sortable columns, Quick Look (Space), Open With, rename, new folder, Move to Trash and drag and drop.
- **Tasks** are saved in Apple Reminders, in one list per module named `DocStudy · <module>`, so they sync to
  your iPhone.
- **Study blocks** are calendar events that DocStudy plans for one or more modules. A block with several modules
  lists the open tasks of all of them in one list. They're saved to your default calendar and can repeat weekly. When you open a block it shows a timer, its goal, the module's
  folders and the module's tasks that are up next: first the ones due by the end of the block, then later ones, then undated ones.
- **Grades per module** (module → Grades tab): graded parts such as exams or projects, each with its share of the final
  grade in % and the grade once known. The tab shows the current weighted average, the final grade once 100 % are graded,
  a warning if the parts don't add up to 100 %, and the average you still need in the open parts to pass or to reach a
  target grade. Exams linked to the module can be added from the calendar. Each part has a **Counts** checkbox (on by default): untick it to keep a grade visible
  but leave it out of the final grade, the 100 % check and the "needed" calculation, e.g. for a retaken exam. Each module also stores its ECTS. A module can be **Pass / Fail**: it can still have graded parts, but its result
  is passed/failed (set by hand, or else decided by the grades). It is marked as such everywhere and counts only towards
  ECTS, not towards averages.
- **Grades overview** (sidebar → Grades, ⇧⌘G): one section per semester, archived ones included, with the ECTS-weighted
  average and ECTS earned/planned. Each module row shows ECTS, graded %, grade and status. On top: overall average,
  total ECTS earned and modules passed. The grading scale (default Swiss 1–6, 4 passes) can be changed in Settings.
- **Semesters**: add a semester with its first and last day (sidebar switcher at the top, or Go → Semesters & Archive).
  Modules belong to a semester, and the sidebar, dashboard, board and pages show the chosen semester (or all). Modules
  without a semester show everywhere. A study block only counts while one of its modules' semesters runs. Saving a
  semester can end weekly study-block series on its last day.
- **Archive**: archive single modules or a whole semester when it's over. They leave every view but keep their files,
  tasks, study blocks and logs, and can be restored from "Semesters & Archive".
- **All-day study blocks**: turn on "All day (no fixed time)" in the editor for a study day without set hours. They show as "Study Day", collect checked-off tasks all day (a timed block running at the same time wins), and count 0 min towards planned study time.
- **Editing study blocks**: change the time, length, title, modules, notes or calendar for only this block or
  for this block and all following ones with the same title and modules. This covers the rest of a weekly series and
  other series or single blocks with that title, e.g. a second weekly "LAG" slot. Only the fields you change are copied,
  and times move by the same amount. Deleting offers the same choice.
- **Task Board** (⌘3): all open tasks on one canvas, with one column per module grouped into Overdue / Today / This week / Later /
  No date. Each column has quick add. Drag a card onto another column to move it to that module. You can filter by text,
  hide modules and show tasks done this week.
- **Pomodoro** in every study block: focus, short and long breaks (lengths in Settings), with a sound and a
  notification when a phase ends. The remaining time also shows in the sidebar. Finished focus phases count for the block.
- **Past study blocks are read-only**: once a block has ended it opens as a review with planned time, tasks done
  (with time), Pomodoros, focus time and the goal. You can still give it a 1–5 rating and write a short "How did it go?"
  note, which is saved in the log and not in the calendar. To fix a mistake, use "…" → "Edit Anyway…".
- **Block log**: tasks checked off during a study block are saved with that block. This covers tasks checked off in the open
  block view, while a block of their module is running, or on another device while the block ran. The block view
  lists them with the time, and past blocks show "3 done" and their Pomodoro count. Reopening a task removes it from the log.
- **Setup from your calendar** (first launch, or File → Set Up Modules from Calendar… ⇧⌘I) finds the entries
  already in your calendars and groups them by title. Titles that name existing modules are matched and
  preselected ("SysProg repetieren" → Syspr, "DevOps + Projekt 3" → both). Exams, deadlines and meetings are proposed
  as module events. Other titles can become new modules. Times, calendar and repeat rules stay the same: only the link
  is added. Repeating entries are linked as a whole series. A link that was in the URL field is moved into the notes.
- **Default calendar** (Settings): every study block and event you create goes there unless you pick another one in the editor.
- **Calendar**: a month view of all your calendars with the selected day's agenda. You can create events and link them to a module.
- **Dashboard** with four views: **Today** (running or next block, schedule, tasks due now), **Week**
  (seven columns plus study time per module), **Tasks** (all open tasks by due date, filterable by module) and **Modules**.

## Use DocStudy from Claude (MCP)

`docstudy-mcp` is a small MCP server bundled in the app (`DocStudy.app/Contents/MacOS/docstudy-mcp`). Claude Desktop
starts it, and it forwards every tool call to the running app over a local socket
(`~/Library/Application Support/DocStudy/docstudy.sock`, readable only by you). That way only DocStudy needs access to
Calendar and Reminders and only the app writes its files. If DocStudy isn't running, it is started in the background.

```bash
scripts/build-app.sh release --install
scripts/install-mcp.sh   # adds "docstudy" to Claude Desktop's config (keeps a .bak), then restart Claude Desktop
```

Tools: `get_overview`, `list_semesters`, `list_modules`, `list_tasks`, `add_task`, `complete_task`,
`list_study_blocks`, `get_study_block`, `create_study_block`, `list_events`, `list_grades`, `add_grade`, `update_grade`.
Claude Desktop asks before running each tool unless you allow it permanently. This works with Claude Desktop on this
Mac only, not with claude.ai in the browser or on the phone.

## Build and install

```bash
scripts/build-app.sh release --install # builds, copies to /Applications and launches
scripts/build-app.sh release --open    # builds build/DocStudy.app and launches it
swift scripts/make-icon.swift Resources/AppIcon.svg Resources/AppIcon.icns  # regenerate the icon
```

Requires macOS 26+ and only the Command Line Tools. On first launch macOS asks for access to Calendars and
Reminders. Run the built `.app` rather than `swift run`: EventKit needs the usage strings in the app's Info.plist.
The app is signed ad hoc, so macOS may ask for that access again after a rebuild.

## Shortcuts

| Keys | Action |
|---|---|
| ⌘N | New module |
| ⌘B | New study block |
| ⌘E | New event |
| ⌘R | New task |
| ⌘1 / ⌘2 / ⌘3 | Dashboard / Calendar / Task Board |
| ⌘4 … ⌘9 | Modules in sidebar order |
| ⌘[ / ⌘] / ⌘↑ | Back, forward, enclosing folder in the file browser |
| Space | Quick Look the selected file |

## How things are stored

| What | Where |
|---|---|
| Modules and their folder paths | `~/Library/Application Support/DocStudy/modules.json` |
| Semesters | `~/Library/Application Support/DocStudy/semesters.json` |
| Tasks done, Pomodoros, rating and reflection per study block | `~/Library/Application Support/DocStudy/sessions.json` (local only) |
| Tasks | Apple Reminders, one list per module (its ID is stored in the module) |
| Study blocks and module events | Your calendars. The link `docstudy://link?kind=block&modules=<id>_<id>` is stored as the last line of the notes (`DocStudy: …`) and in the URL field. The notes line is read first because Google cuts the URL field short |

Deleting a module keeps its folders, Reminders list and events.

## Layout

```
Sources/DocStudy/
  App/       entry point, AppModel (navigation, sheets, editor drafts)
  Model/     Module, ModuleStore (JSON persistence)
  Services/  CalendarService (EventKit: events, study blocks, reminders), FileBrowser (+ folder watcher),
             AgentServer + AgentAPI (socket and tools for docstudy-mcp)
Sources/DocStudyMCP/  docstudy-mcp: MCP server (stdio) for Claude Desktop
  Support/   paths, formatting, @ViewState
  UI/        Dashboard, Calendar, Module (Files/Tasks/Study Blocks), Study Block, editors, theme (shared with DocShelf)
```
