# Scheduled Job Monitor — Salesforce LWC

A reusable Lightning Web Component for Salesforce administrators to **view, abort, and reschedule** Apex scheduled jobs (`CronTrigger` records) directly from any Lightning page — no more navigating to Setup > Apex Jobs.

---

## Table of Contents

1. [Features](#features)
2. [Architecture](#architecture)
3. [Component Structure](#component-structure)
4. [Prerequisites](#prerequisites)
5. [Installation](#installation)
6. [Usage & Configuration](#usage--configuration)
7. [Security Model](#security-model)
8. [Apex API Reference](#apex-api-reference)
9. [LWC Events](#lwc-events)
10. [Cron Expression Reference](#cron-expression-reference)
11. [Testing](#testing)
12. [Known Limitations](#known-limitations)
13. [Contributing](#contributing)

---

## Features

| Feature | Detail |
|---|---|
| **Job List** | Paginated table of all `CronTrigger` records with Name, State, Next Fire Time, Previous Fire Time, Times Triggered, Cron Expression, and Owner |
| **State Filter** | Dropdown to filter by job state (WAITING, EXECUTING, ERROR, etc.) |
| **Search** | Debounced search by job name (400 ms delay) |
| **Pagination** | Client-configurable page size (5 / 10 / 25 / 50) |
| **Row Highlighting** | Visual cues: ERROR rows tinted red, EXECUTING rows tinted green, DELETED rows struck through |
| **Abort Action** | One-click abort with a confirmation modal (admin only) |
| **Reschedule Action** | Modal with new cron expression input, clickable examples, and format reference table (admin only) |
| **Toast Feedback** | Success / error toasts for every server action |
| **Auto Refresh** | Manual refresh button; wire adapter re-queries after every mutation |
| **Drag-and-Drop Placement** | Exposed to App Builder, Home pages, Record pages, and Tabs |
| **Configurable Defaults** | Admin can set default page size and default state filter per page placement via App Builder target configs |

---

## Architecture

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for the full diagram.

```
┌──────────────────────────────────────────────────────────────────┐
│                        Lightning Page                            │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │              scheduledJobMonitor  (LWC)                    │  │
│  │  ┌──────────┐  ┌──────────────┐  ┌──────────────────────┐ │  │
│  │  │ Filter   │  │  Data Table  │  │  Pagination Controls │ │  │
│  │  │ Toolbar  │  │              │  │                      │ │  │
│  │  └──────────┘  └──────────────┘  └──────────────────────┘ │  │
│  │                        │ fires events                       │  │
│  │              ┌─────────┴──────────┐                        │  │
│  │              │  Abort Modal       │                        │  │
│  │              │  (inline template) │                        │  │
│  │              └────────────────────┘                        │  │
│  │              ┌────────────────────────────────────────────┐│  │
│  │              │  scheduledJobRescheduleModal  (child LWC)  ││  │
│  │              └────────────────────────────────────────────┘│  │
│  └─────────────────────────┬──────────────────────────────────┘  │
│                            │ @wire / imperative Apex             │
│  ┌─────────────────────────▼──────────────────────────────────┐  │
│  │           ScheduledJobMonitorController  (Apex)            │  │
│  │  getScheduledJobs()  getStateOptions()  checkIsAdmin()     │  │
│  │  abortJob()          rescheduleJob()                       │  │
│  └─────────────────────────┬──────────────────────────────────┘  │
│                            │ SOQL / System.abortJob /            │
│                            │ System.schedule                     │
│  ┌─────────────────────────▼──────────────────────────────────┐  │
│  │              Salesforce Platform                           │  │
│  │   CronTrigger  ·  CronJobDetail  ·  User  ·  Apex Scheduler│  │
│  └────────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────────┘
```

---

## Component Structure

```
scheduled-job-monitor/
├── force-app/main/default/
│   ├── classes/
│   │   ├── ScheduledJobMonitorController.cls          # Apex controller
│   │   ├── ScheduledJobMonitorController.cls-meta.xml
│   │   ├── ScheduledJobMonitorControllerTest.cls      # Apex test class (≥85% coverage)
│   │   └── ScheduledJobMonitorControllerTest.cls-meta.xml
│   ├── lwc/
│   │   ├── scheduledJobMonitor/                       # Main container component
│   │   │   ├── scheduledJobMonitor.html
│   │   │   ├── scheduledJobMonitor.js
│   │   │   ├── scheduledJobMonitor.css
│   │   │   └── scheduledJobMonitor.js-meta.xml
│   │   └── scheduledJobRescheduleModal/               # Reschedule child component
│   │       ├── scheduledJobRescheduleModal.html
│   │       ├── scheduledJobRescheduleModal.js
│   │       ├── scheduledJobRescheduleModal.css
│   │       └── scheduledJobRescheduleModal.js-meta.xml
│   └── permissionsets/
│       └── Scheduled_Job_Monitor_Admin.permissionset-meta.xml
├── sfdx-project.json
├── README.md
└── ARCHITECTURE.md
```

---

## Prerequisites

| Requirement | Version |
|---|---|
| Salesforce CLI (`sf`) | v2.x or later |
| API Version | 59.0 (Winter '24) or later |
| Org Edition | Developer / Enterprise / Unlimited / Performance |
| Permission | System Administrator profile **or** `Scheduled_Job_Monitor_Admin` permission set |

---

## Installation

### Option A — Deploy with Salesforce CLI

```bash
# 1. Clone the repository
git clone https://github.com/your-org/scheduled-job-monitor.git
cd scheduled-job-monitor

# 2. Authenticate to your org
sf org login web --alias my-org

# 3. Deploy metadata
sf project deploy start --target-org my-org

# 4. Assign the permission set to admin users
sf org assign permset --name Scheduled_Job_Monitor_Admin --target-org my-org
```

### Option B — Deploy with Workbench

1. Zip the `force-app/` folder.
2. Go to **Workbench → Migration → Deploy**.
3. Upload the zip and deploy.

### Option C — VS Code with Salesforce Extensions

1. Open the project folder in VS Code.
2. Right-click `force-app/main/default` → **SFDX: Deploy Source to Org**.

---

## Usage & Configuration

### Add to a Lightning App Page

1. Open **Lightning App Builder** (Setup → App Builder).
2. Drag the **Scheduled Job Monitor** component onto your page.
3. In the Properties panel on the right, configure:
   - **Default Rows per Page** — initial page size (default: 10)
   - **Default State Filter** — initial state filter (default: ALL)
4. **Save** and **Activate**.

### Runtime Controls

| Control | Description |
|---|---|
| Search box | Filter jobs by partial name match |
| Status dropdown | Filter by CronTrigger state |
| Rows per Page | Change page size on the fly |
| Refresh button (↻) | Force re-query from the server |
| Clock icon (🕐) | Reschedule a WAITING job — opens the reschedule modal |
| Ban icon (🚫) | Abort a job — shows confirmation modal |

---

## Security Model

### Read access (all authenticated users)

- The component queries `CronTrigger` with `with sharing`, so Salesforce sharing rules apply.
- All authenticated users with access to the page can **view** scheduled jobs.

### Write access (abort / reschedule)

Abort and reschedule buttons are only rendered for users who hold **either**:

1. **System Administrator profile** (`PermissionsModifyAllData = true`), or
2. **`Scheduled_Job_Monitor_Admin` custom permission** (delivered via the included permission set).

The Apex controller enforces this server-side as well — the UI enforcement is a convenience only.

### Assign the permission set

```bash
# Single user
sf org assign permset --name Scheduled_Job_Monitor_Admin \
  --on-behalf-of user@example.com --target-org my-org

# Bulk via Data Loader / SOQL — assign PermissionSetAssignment records
```

---

## Apex API Reference

### `getScheduledJobs(stateFilter, searchTerm, pageSize, pageNumber)` → `PagedResult`

| Parameter | Type | Description |
|---|---|---|
| `stateFilter` | `String` | `'ALL'` or a CronTrigger state value |
| `searchTerm` | `String` | Partial job name match (case-insensitive) |
| `pageSize` | `Integer` | Rows per page (1–200, default 10) |
| `pageNumber` | `Integer` | 1-based page index (default 1) |

**Returns** `PagedResult` with fields: `records`, `totalCount`, `pageSize`, `pageNumber`, `totalPages`.

---

### `abortJob(jobId)` → `void`

Calls `System.abortJob(jobId)`. Requires admin access.

---

### `rescheduleJob(request)` → `String` (new Job Id)

| Field | Type | Description |
|---|---|---|
| `request.jobId` | `String` | Id of the existing CronTrigger |
| `request.jobName` | `String` | (Optional) New job name; defaults to current name |
| `request.cronExpression` | `String` | New Salesforce cron expression (6–7 fields) |

Aborts the old job and re-schedules via `System.schedule()`. The Apex class is resolved with `Type.forName(CronJobDetail.Name)`.

> **Note:** Reschedule only works when `CronJobDetail.Name` exactly matches an Apex class name accessible in the org. If the job was scheduled with a display name that differs from the class name, reschedule will fail with a descriptive error.

---

### `getStateOptions()` → `List<Map<String,String>>`

Returns label/value pairs for the state filter dropdown.

---

### `checkIsAdmin()` → `Boolean`

Returns `true` if the current user has admin access to manage scheduled jobs.

---

## LWC Events

### `scheduledJobRescheduleModal` dispatches

| Event | Detail | Description |
|---|---|---|
| `reschedule` | `{ cronExpression, jobName }` | User confirmed reschedule |
| `cancel` | — | User closed the modal |

---

## Cron Expression Reference

Salesforce uses a 6- or 7-field cron expression (not standard Unix 5-field):

```
Seconds  Minutes  Hours  Day-of-Month  Month  Day-of-Week  [Year]
   0        0       2         *           *        ?
```

| Field | Position | Allowed Values | Special Chars |
|---|---|---|---|
| Seconds | 1 | 0–59 | `, - * /` |
| Minutes | 2 | 0–59 | `, - * /` |
| Hours | 3 | 0–23 | `, - * /` |
| Day of Month | 4 | 1–31 | `, - * ? / L W` |
| Month | 5 | 1–12 or JAN–DEC | `, - * /` |
| Day of Week | 6 | 1–7 or SUN–SAT | `, - * ? / L #` |
| Year | 7 (optional) | 1970–2099 | `, - * /` |

**Common examples:**

| Description | Expression |
|---|---|
| Every day at 2:00 AM | `0 0 2 * * ?` |
| Every hour | `0 0 * * * ?` |
| Every Monday at 8:00 AM | `0 0 8 ? * MON` |
| Every weekday at 6:00 AM | `0 0 6 ? * MON-FRI` |
| Every 15 minutes | `0 0/15 * * * ?` |
| 1st of each month at midnight | `0 0 0 1 * ?` |

---

## Testing

### Run Apex tests

```bash
# Run all tests in the controller test class
sf apex test run \
  --class-names ScheduledJobMonitorControllerTest \
  --result-format human \
  --target-org my-org

# Run with code coverage
sf apex test run \
  --class-names ScheduledJobMonitorControllerTest \
  --code-coverage \
  --result-format human \
  --target-org my-org
```

**Test coverage targets:**

| Class | Target Coverage |
|---|---|
| `ScheduledJobMonitorController` | ≥ 85% |

### Run Jest tests (LWC unit tests)

```bash
# Install dependencies
npm install

# Run Jest
npm run test:unit

# With coverage
npm run test:unit -- --coverage
```

> LWC Jest tests require `@salesforce/sfdx-lwc-jest` configured in `package.json`.

---

## Known Limitations

1. **Reschedule class resolution** — The reschedule feature uses `Type.forName(className)` where `className` is `CronJobDetail.Name`. If the job was scheduled with a human-readable name (e.g., `"Nightly Sync"`) that does not match an Apex class name, the reschedule will fail with an informative error. In this case, reschedule manually from **Setup → Apex Jobs**.

2. **Managed package jobs** — Jobs scheduled by managed packages run in the package namespace. `Type.forName('namespace.ClassName')` is required. The current implementation does not handle namespaced classes automatically.

3. **`OFFSET` governor limit** — SOQL `OFFSET` is limited to 2,000 records. Jobs beyond page 200 (with page size 10) are inaccessible via this component. This is unlikely to be a practical limitation (most orgs have far fewer than 2,000 scheduled jobs).

4. **Cacheable wire** — `getScheduledJobs` is marked `cacheable=true` for performance. After abort/reschedule, `refreshApex` is called to invalidate the cache. There may be a brief moment where stale data is shown.

5. **`with sharing` enforcement** — The controller runs `with sharing`. If your org's sharing model restricts `CronTrigger` visibility for certain profiles, those users may see fewer (or zero) jobs than expected.

---

## Contributing

1. Fork the repository and create a feature branch.
2. Follow [Salesforce LWC best practices](https://developer.salesforce.com/docs/component-library/documentation/en/lwc/lwc.get_started_introduction).
3. Ensure all Apex tests pass and coverage remains ≥ 85%.
4. Add or update Jest tests for any new LWC logic.
5. Submit a pull request with a clear description of changes.

---

## License

MIT License — see [LICENSE](LICENSE) for details.
