/**
 * Controller for the scheduledJobMonitor LWC component.
 * Provides read, abort, and reschedule operations on CronTrigger records.
 *
 * Requires the Scheduled_Job_Monitor_Admin permission set (or System Admin profile)
 * for abort and reschedule actions.
 */
public with sharing class ScheduledJobMonitorController {

    // ── Inner DTOs ────────────────────────────────────────────────────────────

    public class JobWrapper {
        @AuraEnabled public String   id               { get; set; }
        @AuraEnabled public String   jobName          { get; set; }
        @AuraEnabled public String   jobType          { get; set; }
        @AuraEnabled public String   state            { get; set; }
        @AuraEnabled public String   stateLabel       { get; set; }
        @AuraEnabled public String   cronExpression   { get; set; }
        @AuraEnabled public String   timeZone         { get; set; }
        @AuraEnabled public Datetime nextFireTime     { get; set; }
        @AuraEnabled public Datetime previousFireTime { get; set; }
        @AuraEnabled public Datetime startTime        { get; set; }
        @AuraEnabled public Datetime endTime          { get; set; }
        @AuraEnabled public Integer  timesTriggered   { get; set; }
        @AuraEnabled public Boolean  canAbort         { get; set; }
        @AuraEnabled public Boolean  canReschedule    { get; set; }
        @AuraEnabled public String   ownerName        { get; set; }
    }

    public class PagedResult {
        @AuraEnabled public List<JobWrapper> records    { get; set; }
        @AuraEnabled public Integer          totalCount { get; set; }
        @AuraEnabled public Integer          pageSize   { get; set; }
        @AuraEnabled public Integer          pageNumber { get; set; }
        @AuraEnabled public Integer          totalPages { get; set; }
    }

    public class RescheduleRequest {
        @AuraEnabled public String jobId          { get; set; }
        @AuraEnabled public String jobName        { get; set; }
        @AuraEnabled public String cronExpression { get; set; }
    }

    // ── Constants ─────────────────────────────────────────────────────────────

    private static final Map<String, String> STATE_LABELS = new Map<String, String>{
        'WAITING'        => 'Waiting',
        'ACQUIRED'       => 'Acquired',
        'EXECUTING'      => 'Executing',
        'COMPLETE'       => 'Complete',
        'ERROR'          => 'Error',
        'DELETED'        => 'Deleted',
        'PAUSED'         => 'Paused',
        'BLOCKED'        => 'Blocked',
        'PAUSED_BLOCKED' => 'Paused/Blocked'
    };

    private static final Set<String> ABORTABLE_STATES = new Set<String>{
        'WAITING', 'ACQUIRED', 'PAUSED', 'BLOCKED', 'PAUSED_BLOCKED'
    };

    // ── Query methods ─────────────────────────────────────────────────────────

    /**
     * Returns a paged, filtered list of CronTrigger records.
     *
     * @param stateFilter  'ALL' or a specific CronTrigger State value
     * @param searchTerm   Partial name match (case-insensitive)
     * @param pageSize     Records per page (max 200)
     * @param pageNumber   1-based page index
     */
    @AuraEnabled(cacheable=true)
    public static PagedResult getScheduledJobs(
        String  stateFilter,
        String  searchTerm,
        Integer pageSize,
        Integer pageNumber
    ) {
        try {
            pageSize   = (pageSize   == null || pageSize   < 1) ? 10 : Math.min(pageSize, 200);
            pageNumber = (pageNumber == null || pageNumber < 1) ? 1  : pageNumber;

            String  nameFilter    = String.isBlank(searchTerm) ? null
                : '%' + String.escapeSingleQuotes(searchTerm.trim()) + '%';
            Boolean filterByState = !String.isBlank(stateFilter) && stateFilter != 'ALL';

            Integer totalCount = countJobs(filterByState, stateFilter, nameFilter);
            Integer offset     = (pageNumber - 1) * pageSize;
            Integer totalPages = (Integer) Math.ceil((Decimal) totalCount / pageSize);

            List<CronTrigger> triggers = queryJobs(
                filterByState, stateFilter, nameFilter, pageSize, offset
            );

            Boolean isAdmin = isAdminUser();
            List<JobWrapper> wrappers = new List<JobWrapper>();
            for (CronTrigger ct : triggers) {
                wrappers.add(toWrapper(ct, isAdmin));
            }

            PagedResult result = new PagedResult();
            result.records     = wrappers;
            result.totalCount  = totalCount;
            result.pageSize    = pageSize;
            result.pageNumber  = pageNumber;
            result.totalPages  = totalPages;
            return result;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Failed to retrieve scheduled jobs: ' + e.getMessage());
        }
    }

    /**
     * Returns picklist options for the State filter dropdown.
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getStateOptions() {
        List<Map<String, String>> options = new List<Map<String, String>>();
        options.add(new Map<String, String>{ 'label' => 'All States', 'value' => 'ALL' });
        List<String> orderedStates = new List<String>{
            'WAITING','EXECUTING','ACQUIRED','PAUSED','BLOCKED','PAUSED_BLOCKED','COMPLETE','ERROR','DELETED'
        };
        for (String state : orderedStates) {
            options.add(new Map<String, String>{
                'label' => STATE_LABELS.get(state),
                'value' => state
            });
        }
        return options;
    }

    /**
     * Returns whether the running user has admin rights over scheduled jobs.
     */
    @AuraEnabled(cacheable=true)
    public static Boolean checkIsAdmin() {
        return isAdminUser();
    }

    // ── Action methods ────────────────────────────────────────────────────────

    /**
     * Aborts a scheduled job by Id. Admin only.
     */
    @AuraEnabled
    public static void abortJob(String jobId) {
        checkAdminAccess();
        if (String.isBlank(jobId)) {
            throw new AuraHandledException('Job ID is required.');
        }
        try {
            System.abortJob(jobId);
        } catch (Exception e) {
            throw new AuraHandledException('Failed to abort job: ' + e.getMessage());
        }
    }

    /**
     * Aborts the current job and reschedules it with a new cron expression.
     * The Apex class is resolved by name via Type.forName(). Admin only.
     *
     * @param request  RescheduleRequest containing jobId, optional jobName, and new cronExpression
     * @return         New CronTrigger Id on success
     */
    @AuraEnabled
    public static String rescheduleJob(RescheduleRequest request) {
        checkAdminAccess();
        validateRescheduleRequest(request);

        List<CronTrigger> jobs = [
            SELECT Id, CronJobDetail.Name, CronJobDetail.JobType
            FROM   CronTrigger
            WHERE  Id = :request.jobId
            LIMIT  1
        ];
        if (jobs.isEmpty()) {
            throw new AuraHandledException('Scheduled job not found.');
        }

        CronTrigger ct      = jobs[0];
        String      jobName = String.isNotBlank(request.jobName)
                                ? request.jobName
                                : ct.CronJobDetail.Name;

        Type schedulableType = Type.forName(ct.CronJobDetail.Name);
        if (schedulableType == null) {
            throw new AuraHandledException(
                'Cannot reschedule: Apex class "' + ct.CronJobDetail.Name +
                '" could not be resolved. Reschedule manually from Setup > Apex Jobs.'
            );
        }

        Schedulable instance;
        try {
            instance = (Schedulable) schedulableType.newInstance();
        } catch (Exception e) {
            throw new AuraHandledException(
                'Cannot instantiate "' + ct.CronJobDetail.Name + '": ' + e.getMessage()
            );
        }

        Savepoint sp = Database.setSavepoint();
        try {
            System.abortJob(request.jobId);
            String newJobId = System.schedule(jobName, request.cronExpression, instance);
            return newJobId;
        } catch (Exception e) {
            Database.rollback(sp);
            throw new AuraHandledException('Reschedule failed: ' + e.getMessage());
        }
    }

    // ── Private helpers ───────────────────────────────────────────────────────

    private static Integer countJobs(
        Boolean filterByState, String stateFilter, String nameFilter
    ) {
        if (filterByState && nameFilter != null) {
            return [
                SELECT COUNT() FROM CronTrigger
                WHERE State = :stateFilter AND CronJobDetail.Name LIKE :nameFilter
            ];
        } else if (filterByState) {
            return [SELECT COUNT() FROM CronTrigger WHERE State = :stateFilter];
        } else if (nameFilter != null) {
            return [
                SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name LIKE :nameFilter
            ];
        }
        return [SELECT COUNT() FROM CronTrigger];
    }

    private static List<CronTrigger> queryJobs(
        Boolean filterByState, String stateFilter,
        String  nameFilter,    Integer pageSize, Integer offset
    ) {
        String baseSelect =
            'SELECT Id, State, CronExpression, TimeZoneSidKey, ' +
            'NextFireTime, PreviousFireTime, StartTime, EndTime, ' +
            'TimesTriggered, OwnerId, Owner.Name, ' +
            'CronJobDetailId, CronJobDetail.Name, CronJobDetail.JobType ' +
            'FROM CronTrigger ';

        String whereClause = '';
        if (filterByState && nameFilter != null) {
            whereClause = 'WHERE State = :stateFilter AND CronJobDetail.Name LIKE :nameFilter ';
        } else if (filterByState) {
            whereClause = 'WHERE State = :stateFilter ';
        } else if (nameFilter != null) {
            whereClause = 'WHERE CronJobDetail.Name LIKE :nameFilter ';
        }

        String query = baseSelect + whereClause +
            'ORDER BY NextFireTime ASC NULLS LAST LIMIT :pageSize OFFSET :offset';

        return Database.query(query);
    }

    private static JobWrapper toWrapper(CronTrigger ct, Boolean isAdmin) {
        JobWrapper w        = new JobWrapper();
        w.id                = ct.Id;
        w.jobName           = ct.CronJobDetail.Name;
        w.jobType           = ct.CronJobDetail.JobType;
        w.state             = ct.State;
        w.stateLabel        = STATE_LABELS.containsKey(ct.State) ? STATE_LABELS.get(ct.State) : ct.State;
        w.cronExpression    = ct.CronExpression;
        w.timeZone          = ct.TimeZoneSidKey;
        w.nextFireTime      = ct.NextFireTime;
        w.previousFireTime  = ct.PreviousFireTime;
        w.startTime         = ct.StartTime;
        w.endTime           = ct.EndTime;
        w.timesTriggered    = ct.TimesTriggered;
        w.ownerName         = ct.Owner?.Name;
        w.canAbort          = isAdmin && ABORTABLE_STATES.contains(ct.State);
        w.canReschedule     = isAdmin && ct.State == 'WAITING';
        return w;
    }

    private static Boolean isAdminUser() {
        try {
            if (FeatureManagement.checkPermission('Scheduled_Job_Monitor_Admin')) {
                return true;
            }
        } catch (Exception e) {
            // Permission set may not exist in all orgs
        }
        User u = [
            SELECT Profile.PermissionsModifyAllData
            FROM   User
            WHERE  Id = :UserInfo.getUserId()
            LIMIT  1
        ];
        return u.Profile.PermissionsModifyAllData;
    }

    private static void checkAdminAccess() {
        if (!isAdminUser()) {
            throw new AuraHandledException(
                'You do not have permission to manage scheduled jobs. ' +
                'Contact your Salesforce Administrator.'
            );
        }
    }

    private static void validateRescheduleRequest(RescheduleRequest request) {
        if (request == null || String.isBlank(request.jobId)) {
            throw new AuraHandledException('Job ID is required.');
        }
        if (String.isBlank(request.cronExpression)) {
            throw new AuraHandledException('Cron expression is required.');
        }
        List<String> parts = request.cronExpression.trim().split('\\s+');
        if (parts.size() < 6 || parts.size() > 7) {
            throw new AuraHandledException(
                'Invalid cron expression. Expected 6–7 fields: ' +
                'Seconds Minutes Hours Day-of-Month Month Day-of-Week [Year].'
            );
        }
    }
}
