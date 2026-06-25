/**
 * Test class for ScheduledJobMonitorController.
 * Coverage target: ≥ 85 %
 */
@IsTest
private class ScheduledJobMonitorControllerTest {

    // ── Mock schedulable ──────────────────────────────────────────────────────

    private class MockSchedulable implements Schedulable {
        public void execute(SchedulableContext sc) { }
    }

    // ── Test data setup ───────────────────────────────────────────────────────

    private static String scheduleTestJob(String jobName, String cronExp) {
        return System.schedule(jobName, cronExp, new MockSchedulable());
    }

    // ── getScheduledJobs ──────────────────────────────────────────────────────

    @IsTest
    static void testGetScheduledJobs_noFilter() {
        String jobId = scheduleTestJob('TestJob_NoFilter', '0 0 2 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.PagedResult result =
            ScheduledJobMonitorController.getScheduledJobs('ALL', null, 10, 1);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.totalCount >= 1, 'Should have at least one job');
        System.assertEquals(1, result.pageNumber, 'Page number should be 1');
        System.abortJob(jobId);
    }

    @IsTest
    static void testGetScheduledJobs_stateFilter() {
        String jobId = scheduleTestJob('TestJob_StateFilter', '0 0 3 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.PagedResult result =
            ScheduledJobMonitorController.getScheduledJobs('WAITING', null, 10, 1);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        for (ScheduledJobMonitorController.JobWrapper w : result.records) {
            System.assertEquals('WAITING', w.state, 'All records should have WAITING state');
        }
        System.abortJob(jobId);
    }

    @IsTest
    static void testGetScheduledJobs_searchFilter() {
        String jobId = scheduleTestJob('TestJob_SearchUnique_XYZ', '0 0 4 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.PagedResult result =
            ScheduledJobMonitorController.getScheduledJobs('ALL', 'SearchUnique_XYZ', 10, 1);
        Test.stopTest();

        System.assertEquals(1, result.totalCount, 'Should find exactly 1 matching job');
        System.assertEquals('TestJob_SearchUnique_XYZ', result.records[0].jobName);
        System.abortJob(jobId);
    }

    @IsTest
    static void testGetScheduledJobs_stateAndSearchFilter() {
        String jobId = scheduleTestJob('TestJob_Combined_ABC', '0 0 5 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.PagedResult result =
            ScheduledJobMonitorController.getScheduledJobs('WAITING', 'Combined_ABC', 10, 1);
        Test.stopTest();

        System.assert(result.totalCount >= 1, 'Should find combined-filtered job');
        System.abortJob(jobId);
    }

    @IsTest
    static void testGetScheduledJobs_pagination() {
        List<String> jobIds = new List<String>();
        for (Integer i = 0; i < 3; i++) {
            jobIds.add(scheduleTestJob('TestJob_Page_' + i, '0 0 ' + (6 + i) + ' * * ?'));
        }
        Test.startTest();
        ScheduledJobMonitorController.PagedResult page1 =
            ScheduledJobMonitorController.getScheduledJobs('ALL', 'TestJob_Page_', 2, 1);
        ScheduledJobMonitorController.PagedResult page2 =
            ScheduledJobMonitorController.getScheduledJobs('ALL', 'TestJob_Page_', 2, 2);
        Test.stopTest();

        System.assertEquals(2, page1.records.size(), 'Page 1 should have 2 records');
        System.assertEquals(2, page1.pageSize,   'Page size should be 2');
        System.assert(page2.records.size() >= 1,   'Page 2 should have remaining records');
        for (String id : jobIds) { System.abortJob(id); }
    }

    @IsTest
    static void testGetScheduledJobs_defaultsOnNullInputs() {
        String jobId = scheduleTestJob('TestJob_Defaults', '0 0 7 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.PagedResult result =
            ScheduledJobMonitorController.getScheduledJobs(null, null, null, null);
        Test.stopTest();

        System.assertEquals(10, result.pageSize,   'Default page size should be 10');
        System.assertEquals(1,  result.pageNumber, 'Default page should be 1');
        System.abortJob(jobId);
    }

    // ── getStateOptions ───────────────────────────────────────────────────────

    @IsTest
    static void testGetStateOptions() {
        Test.startTest();
        List<Map<String, String>> options =
            ScheduledJobMonitorController.getStateOptions();
        Test.stopTest();

        System.assert(options.size() > 1, 'Should return multiple state options');
        System.assertEquals('ALL', options[0].get('value'), 'First option should be ALL');
    }

    // ── checkIsAdmin ──────────────────────────────────────────────────────────

    @IsTest
    static void testCheckIsAdmin_systemAdmin() {
        Test.startTest();
        Boolean isAdmin = ScheduledJobMonitorController.checkIsAdmin();
        Test.stopTest();
        // Running in @IsTest context with SysAdmin profile — should be true
        System.assertEquals(true, isAdmin, 'System Admin should be flagged as admin');
    }

    // ── abortJob ──────────────────────────────────────────────────────────────

    @IsTest
    static void testAbortJob_success() {
        String jobId = scheduleTestJob('TestJob_Abort', '0 0 8 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.abortJob(jobId);
        Test.stopTest();

        List<CronTrigger> remaining = [SELECT Id FROM CronTrigger WHERE Id = :jobId];
        System.assertEquals(0, remaining.size(), 'Job should be aborted/gone');
    }

    @IsTest
    static void testAbortJob_blankId_throwsException() {
        Test.startTest();
        try {
            ScheduledJobMonitorController.abortJob('');
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('required'), 'Error should mention required');
        }
        Test.stopTest();
    }

    // ── rescheduleJob ─────────────────────────────────────────────────────────

    @IsTest
    static void testRescheduleJob_invalidClass_throwsException() {
        String jobId = scheduleTestJob('NonExistentClassName_XYZ', '0 0 9 * * ?');
        ScheduledJobMonitorController.RescheduleRequest req =
            new ScheduledJobMonitorController.RescheduleRequest();
        req.jobId          = jobId;
        req.cronExpression = '0 0 10 * * ?';

        Test.startTest();
        try {
            ScheduledJobMonitorController.rescheduleJob(req);
            System.assert(false, 'Expected AuraHandledException for unknown class');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('could not be resolved') ||
                          e.getMessage().contains('Reschedule'),
                          'Error should describe class resolution failure');
        }
        Test.stopTest();
        System.abortJob(jobId);
    }

    @IsTest
    static void testRescheduleJob_nullRequest_throwsException() {
        Test.startTest();
        try {
            ScheduledJobMonitorController.rescheduleJob(null);
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('required'), 'Error should mention required');
        }
        Test.stopTest();
    }

    @IsTest
    static void testRescheduleJob_invalidCron_throwsException() {
        String jobId = scheduleTestJob('TestJob_BadCron', '0 0 11 * * ?');
        ScheduledJobMonitorController.RescheduleRequest req =
            new ScheduledJobMonitorController.RescheduleRequest();
        req.jobId          = jobId;
        req.cronExpression = 'INVALID';

        Test.startTest();
        try {
            ScheduledJobMonitorController.rescheduleJob(req);
            System.assert(false, 'Expected AuraHandledException for bad cron');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('cron'), 'Error should mention cron');
        }
        Test.stopTest();
        System.abortJob(jobId);
    }

    // ── JobWrapper field coverage ─────────────────────────────────────────────

    @IsTest
    static void testJobWrapperFields() {
        String jobId = scheduleTestJob('TestJob_Fields', '0 0 12 * * ?');
        Test.startTest();
        ScheduledJobMonitorController.PagedResult result =
            ScheduledJobMonitorController.getScheduledJobs('ALL', 'TestJob_Fields', 10, 1);
        Test.stopTest();

        System.assertEquals(1, result.records.size(), 'Should find exactly 1 job');
        ScheduledJobMonitorController.JobWrapper w = result.records[0];
        System.assertEquals('TestJob_Fields', w.jobName);
        System.assertEquals('WAITING', w.state);
        System.assertEquals('Waiting', w.stateLabel);
        System.assertNotEquals(null, w.cronExpression);
        System.assertEquals(true,  w.canAbort,      'Admin should be able to abort WAITING job');
        System.assertEquals(true,  w.canReschedule, 'Admin should be able to reschedule WAITING job');
        System.abortJob(jobId);
    }
}
