# Architecture — Scheduled Job Monitor

## Overview

The component follows a **3-tier architecture** keeping UI, business logic, and data concerns strictly separated.

```
┌─────────────────────────────────────────────────────────────────────────┐
│  TIER 1 — LIGHTNING PAGE  (Presentation)                                │
│                                                                         │
│  ┌──────────────────────────────────────────────────────────────────┐   │
│  │  scheduledJobMonitor  (Parent LWC)                               │   │
│  │                                                                  │   │
│  │  ┌──────────────────┐  ┌──────────────────┐  ┌───────────────┐  │   │
│  │  │  Filter Toolbar  │  │   Data Table     │  │  Pagination   │  │   │
│  │  │ • Search         │  │ • State badge    │  │ • Prev / Next │  │   │
│  │  │   (debounced)    │  │ • Fire times     │  │ • Range label │  │   │
│  │  │ • State picker   │  │ • Cron expr      │  └───────────────┘  │   │
│  │  │ • Page size      │  │ • Abort icon     │                     │   │
│  │  │ • Refresh btn    │  │ • Reschedule icon│                     │   │
│  │  └──────────────────┘  └──────────────────┘                     │   │
│  │                                                                  │   │
│  │  ┌──────────────────────┐  ┌──────────────────────────────────┐ │   │
│  │  │  Abort Modal         │  │  scheduledJobRescheduleModal     │ │   │
│  │  │  (inline template)   │  │  (Child LWC)                     │ │   │
│  │  │ • Confirmation msg   │  │ • New cron expression input      │ │   │
│  │  │ • Destructive button │  │ • Optional new job name          │ │   │
│  │  │ • Toast on result    │  │ • Clickable cron examples        │ │   │
│  │  └──────────────────────┘  │ • Format reference table         │ │   │
│  │                            │ • Client-side cron validation    │ │   │
│  │                            │ • Fires 'reschedule' / 'cancel'  │ │   │
│  │                            └──────────────────────────────────┘ │   │
│  └──────────────────────────────┬───────────────────────────────────┘   │
│                                 │                                       │
│            @wire (cacheable) / imperative Apex calls                    │
└─────────────────────────────────┼───────────────────────────────────────┘
                                  │
┌─────────────────────────────────▼───────────────────────────────────────┐
│  TIER 2 — APEX CONTROLLER  (Business Logic, with sharing)               │
│                                                                         │
│  ┌────────────────────┐  ┌──────────────────┐  ┌────────────────────┐  │
│  │ getScheduledJobs() │  │ getStateOptions()│  │  checkIsAdmin()    │  │
│  │ @AuraEnabled       │  │ @AuraEnabled     │  │  @AuraEnabled      │  │
│  │ cacheable=true     │  │ cacheable=true   │  │  cacheable=true    │  │
│  │ • Dynamic SOQL     │  │ • Static map →   │  │ • FeatureMgmt      │  │
│  │ • Paged (OFFSET)   │  │   label/value    │  │ • Profile fallback │  │
│  │ • State + name     │  │   pairs          │  └────────────────────┘  │
│  │   filters          │  └──────────────────┘                          │
│  │ • JobWrapper DTOs  │                                                 │
│  │ • canAbort /       │  ┌──────────────────┐  ┌────────────────────┐  │
│  │   canReschedule    │  │   abortJob()     │  │  rescheduleJob()   │  │
│  └────────────────────┘  │ @AuraEnabled     │  │  @AuraEnabled      │  │
│                          │ • Admin check    │  │ • Admin check      │  │
│                          │ • System.abort   │  │ • Cron validation  │  │
│                          │   Job(id)        │  │ • Type.forName()   │  │
│                          └──────────────────┘  │ • Savepoint wrap   │  │
│                                                │ • abortJob +       │  │
│                                                │   schedule()       │  │
│                                                └────────────────────┘  │
│  Shared: isAdminUser() · checkAdminAccess() · toWrapper()               │
│  DTOs:   JobWrapper · PagedResult · RescheduleRequest                   │
└─────────────────────────────────┬───────────────────────────────────────┘
                                  │
                    SOQL queries / DML / System API
                                  │
┌─────────────────────────────────▼───────────────────────────────────────┐
│  TIER 3 — SALESFORCE PLATFORM  (Data & Runtime)                         │
│                                                                         │
│  CronTrigger · CronJobDetail · User · Apex Scheduler · PermissionModel  │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Data Flow

### Read Path

```
User changes filter / page
  → reactive properties change ($selectedState, $searchTerm, $pageSizeInt, $pageNumber)
  → @wire auto-re-invokes getScheduledJobs()
  → Dynamic SOQL on CronTrigger + CronJobDetail + User
  → List<JobWrapper> wrapped into PagedResult
  → scheduledJobMonitor.html renders table rows
```

### Abort Path

```
Admin clicks Abort → confirmation modal
  → abortJob(jobId) [imperative Apex]
  → checkAdminAccess() → System.abortJob(id)
  → refreshApex() → table refreshes
  → ShowToastEvent: success
```

### Reschedule Path

```
Admin clicks Reschedule → scheduledJobRescheduleModal opens
  → Admin enters cron expression (or clicks example)
  → Client-side validation (field count check)
  → fires CustomEvent('reschedule', { cronExpression, jobName })
  → parent calls rescheduleJob(RescheduleRequest) [imperative Apex]
  → checkAdminAccess() → Type.forName(className) → Schedulable instance
  → Savepoint → System.abortJob() + System.schedule()
  → refreshApex() → table refreshes
  → ShowToastEvent: success with new Job ID
```

---

## Security Model (Defence-in-Depth)

```
UI Layer     — Abort/Reschedule buttons rendered only when isAdmin = true
Apex Layer   — abortJob() / rescheduleJob() call checkAdminAccess() on every invocation
               FeatureManagement.checkPermission('Scheduled_Job_Monitor_Admin')
               OR Profile.PermissionsModifyAllData (System Admin fallback)
Platform     — with sharing enforces record-level visibility on CronTrigger
```

---

## Component Communication

```
scheduledJobMonitor (parent)
  │  @api: job-id · job-name · current-cron
  ▼
scheduledJobRescheduleModal (child)
  │  CustomEvent 'reschedule' → { cronExpression, jobName }
  │  CustomEvent 'cancel'     → (no detail)
  ▼
scheduledJobMonitor.handleRescheduleConfirm() / handleRescheduleCancel()
```

---

## Key Design Decisions

| Decision | Rationale |
|---|---|
| `cacheable=true` on read methods | Reduces server round-trips; `refreshApex` used after mutations to bust cache |
| Dynamic SOQL for filters | Avoids redundant queries; stays within governor limits |
| `with sharing` | Respects org sharing model |
| `Type.forName()` for reschedule | Standard dynamic Apex pattern; avoids hardcoding class names |
| `Savepoint` on reschedule | Atomicity — if `System.schedule` fails the aborted job is not lost |
| Debounced search (400 ms) | Prevents wire re-invocation on every keystroke |
| Child component for modal | Parent JS stays clean; modal is independently testable; `isExposed=false` |
| Permission set + profile fallback | Admins without the perm set still work via profile check |
