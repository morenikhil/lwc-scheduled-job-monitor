import { LightningElement, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getScheduledJobs from '@salesforce/apex/ScheduledJobMonitorController.getScheduledJobs';
import getStateOptions  from '@salesforce/apex/ScheduledJobMonitorController.getStateOptions';
import checkIsAdmin     from '@salesforce/apex/ScheduledJobMonitorController.checkIsAdmin';
import abortJob         from '@salesforce/apex/ScheduledJobMonitorController.abortJob';
import rescheduleJob    from '@salesforce/apex/ScheduledJobMonitorController.rescheduleJob';

const STATE_BADGE_MAP = {
    WAITING:        'slds-badge_lightest',
    ACQUIRED:       '',
    EXECUTING:      'badge-success',
    COMPLETE:       'badge-success',
    ERROR:          'badge-error',
    DELETED:        'badge-error',
    PAUSED:         'badge-warning',
    BLOCKED:        'badge-warning',
    PAUSED_BLOCKED: 'badge-warning'
};

const ROW_CLASS_MAP = {
    ERROR:          'slds-theme_error row-error',
    DELETED:        'row-deleted',
    EXECUTING:      'row-executing'
};

const PAGE_SIZE_OPTIONS = [
    { label: '5',  value: '5'  },
    { label: '10', value: '10' },
    { label: '25', value: '25' },
    { label: '50', value: '50' }
];

const DEBOUNCE_DELAY = 400;

export default class ScheduledJobMonitor extends LightningElement {

    // ── Reactive state ────────────────────────────────────────────────────────

    @track searchTerm    = '';
    @track selectedState = 'ALL';
    @track pageSize      = '10';
    @track pageNumber    = 1;
    @track stateOptions  = [];
    @track isAdmin       = false;
    @track isLoading     = false;
    @track isProcessing  = false;
    @track errorMessage  = '';

    // Abort modal
    @track showAbortModal = false;
    @track abortJobId     = '';
    @track abortJobName   = '';

    // Reschedule modal
    @track showRescheduleModal = false;
    @track rescheduleJobId     = '';
    @track rescheduleJobName   = '';
    @track rescheduleCron      = '';

    // Paged data from wire
    _pagedResult   = null;
    _wiredResult   = null;
    _searchDebounce = null;

    // ── Wires ─────────────────────────────────────────────────────────────────

    @wire(checkIsAdmin)
    wiredIsAdmin({ data, error }) {
        if (data !== undefined) {
            this.isAdmin = data;
        }
    }

    @wire(getStateOptions)
    wiredStateOptions({ data, error }) {
        if (data) {
            this.stateOptions = data.map(opt => ({
                label: opt.label,
                value: opt.value
            }));
        }
    }

    @wire(getScheduledJobs, {
        stateFilter: '$selectedState',
        searchTerm:  '$searchTerm',
        pageSize:    '$pageSizeInt',
        pageNumber:  '$pageNumber'
    })
    wiredJobs(result) {
        this._wiredResult = result;
        this.isLoading    = false;
        if (result.data) {
            this._pagedResult = result.data;
            this.errorMessage = '';
        } else if (result.error) {
            this._pagedResult = null;
            this.errorMessage = this._extractError(result.error);
        }
    }

    // ── Computed properties ───────────────────────────────────────────────────

    get pageSizeInt() {
        return parseInt(this.pageSize, 10);
    }

    get jobs() {
        if (!this._pagedResult?.records) return [];
        return this._pagedResult.records.map(job => ({
            ...job,
            badgeClass: STATE_BADGE_MAP[job.state] ?? '',
            rowClass:   ROW_CLASS_MAP[job.state]   ?? ''
        }));
    }

    get totalCount() {
        return this._pagedResult?.totalCount ?? 0;
    }

    get totalPages() {
        return this._pagedResult?.totalPages ?? 0;
    }

    get hasRecords() {
        return this.jobs.length > 0 && !this.isLoading && !this.hasError;
    }

    get isEmpty() {
        return !this.isLoading && !this.hasError && this.jobs.length === 0;
    }

    get hasError() {
        return !!this.errorMessage;
    }

    get isPrevDisabled() {
        return this.pageNumber <= 1 || this.isLoading;
    }

    get isNextDisabled() {
        return this.pageNumber >= this.totalPages || this.isLoading;
    }

    get totalCountLabel() {
        if (this.isLoading) return 'Loading…';
        if (this.hasError)  return '';
        return `${this.totalCount} job${this.totalCount !== 1 ? 's' : ''} found`;
    }

    get paginationLabel() {
        if (!this._pagedResult) return '';
        const start = (this.pageNumber - 1) * this.pageSizeInt + 1;
        const end   = Math.min(this.pageNumber * this.pageSizeInt, this.totalCount);
        return `Showing ${start}–${end} of ${this.totalCount}`;
    }

    get pageSizeOptions() {
        return PAGE_SIZE_OPTIONS;
    }

    // ── Event handlers — filters ──────────────────────────────────────────────

    handleSearchChange(event) {
        const value = event.target.value;
        clearTimeout(this._searchDebounce);
        this._searchDebounce = setTimeout(() => {
            this.searchTerm = value;
            this.pageNumber = 1;
        }, DEBOUNCE_DELAY);
    }

    handleStateChange(event) {
        this.selectedState = event.detail.value;
        this.pageNumber    = 1;
    }

    handlePageSizeChange(event) {
        this.pageSize   = event.detail.value;
        this.pageNumber = 1;
    }

    handleRefresh() {
        this.isLoading = true;
        refreshApex(this._wiredResult);
    }

    // ── Event handlers — pagination ───────────────────────────────────────────

    handlePreviousPage() {
        if (this.pageNumber > 1) {
            this.pageNumber -= 1;
        }
    }

    handleNextPage() {
        if (this.pageNumber < this.totalPages) {
            this.pageNumber += 1;
        }
    }

    // ── Event handlers — abort ────────────────────────────────────────────────

    handleAbortClick(event) {
        this.abortJobId   = event.currentTarget.dataset.jobId;
        this.abortJobName = event.currentTarget.dataset.jobName;
        this.showAbortModal = true;
    }

    handleAbortCancel() {
        this.showAbortModal = false;
        this.abortJobId     = '';
        this.abortJobName   = '';
    }

    async handleAbortConfirm() {
        this.isProcessing = true;
        try {
            await abortJob({ jobId: this.abortJobId });
            this._showToast('success', 'Job Aborted', `"${this.abortJobName}" has been aborted.`);
            this.handleAbortCancel();
            await refreshApex(this._wiredResult);
        } catch (error) {
            this._showToast('error', 'Abort Failed', this._extractError(error));
        } finally {
            this.isProcessing = false;
        }
    }

    // ── Event handlers — reschedule ───────────────────────────────────────────

    handleRescheduleClick(event) {
        this.rescheduleJobId   = event.currentTarget.dataset.jobId;
        this.rescheduleJobName = event.currentTarget.dataset.jobName;
        this.rescheduleCron    = event.currentTarget.dataset.cronExpression;
        this.showRescheduleModal = true;
    }

    handleRescheduleCancel() {
        this.showRescheduleModal = false;
        this.rescheduleJobId     = '';
        this.rescheduleJobName   = '';
        this.rescheduleCron      = '';
    }

    async handleRescheduleConfirm(event) {
        const { cronExpression, jobName } = event.detail;
        this.isProcessing = true;
        try {
            const request = {
                jobId:          this.rescheduleJobId,
                jobName:        jobName,
                cronExpression: cronExpression
            };
            const newJobId = await rescheduleJob({ request });
            this._showToast(
                'success', 'Job Rescheduled',
                `"${jobName}" rescheduled successfully. New Job ID: ${newJobId}`
            );
            this.handleRescheduleCancel();
            await refreshApex(this._wiredResult);
        } catch (error) {
            this._showToast('error', 'Reschedule Failed', this._extractError(error));
        } finally {
            this.isProcessing = false;
        }
    }

    // ── Private helpers ───────────────────────────────────────────────────────

    _showToast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({ variant, title, message }));
    }

    _extractError(error) {
        if (!error) return 'An unknown error occurred.';
        if (error.body?.message) return error.body.message;
        if (error.message)       return error.message;
        return JSON.stringify(error);
    }
}
