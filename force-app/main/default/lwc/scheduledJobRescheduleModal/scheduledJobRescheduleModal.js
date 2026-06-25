import { LightningElement, api, track } from 'lwc';

const CRON_FIELDS = [
    { name: 'Seconds',      position: '1', values: '0-59',       special: ', - * /'        },
    { name: 'Minutes',      position: '2', values: '0-59',       special: ', - * /'        },
    { name: 'Hours',        position: '3', values: '0-23',       special: ', - * /'        },
    { name: 'Day of Month', position: '4', values: '1-31',       special: ', - * ? / L W'  },
    { name: 'Month',        position: '5', values: '1-12 or JAN-DEC', special: ', - * /'   },
    { name: 'Day of Week',  position: '6', values: '1-7 or SUN-SAT', special: ', - * ? / L #' },
    { name: 'Year',         position: '7 (optional)', values: '1970-2099', special: ', - * /' }
];

const CRON_EXAMPLES = [
    { label: 'Every day at 2:00 AM',         cron: '0 0 2 * * ?'     },
    { label: 'Every hour',                    cron: '0 0 * * * ?'     },
    { label: 'Every Monday at 8:00 AM',       cron: '0 0 8 ? * MON'   },
    { label: 'Every weekday at 6:00 AM',      cron: '0 0 6 ? * MON-FRI' },
    { label: 'Every 15 minutes',              cron: '0 0/15 * * * ?'  },
    { label: '1st of each month at midnight', cron: '0 0 0 1 * ?'     },
    { label: 'Every Sunday at midnight',      cron: '0 0 0 ? * SUN'   },
    { label: 'Every 6 hours',                 cron: '0 0 0/6 * * ?'   }
];

export default class ScheduledJobRescheduleModal extends LightningElement {

    @api jobId;
    @api jobName;
    @api currentCron;

    @track newCronExpression = '';
    @track newJobName        = '';
    @track validationError   = '';

    // ── Static data for template ──────────────────────────────────────────────

    get cronFields() {
        return CRON_FIELDS;
    }

    get cronExamples() {
        return CRON_EXAMPLES;
    }

    // ── Computed ──────────────────────────────────────────────────────────────

    get isSaveDisabled() {
        return !this.newCronExpression.trim();
    }

    // ── Handlers ──────────────────────────────────────────────────────────────

    handleCronChange(event) {
        this.newCronExpression = event.target.value;
        this.validationError   = '';
    }

    handleJobNameChange(event) {
        this.newJobName = event.target.value;
    }

    handleExampleClick(event) {
        const cron = event.currentTarget.dataset.cron;
        this.newCronExpression = cron;
        this.validationError   = '';
        // Sync the input field value
        const input = this.template.querySelector('lightning-input[type="text"]');
        if (input) input.value = cron;
    }

    handleSave() {
        const error = this._validateCron(this.newCronExpression.trim());
        if (error) {
            this.validationError = error;
            return;
        }

        this.dispatchEvent(new CustomEvent('reschedule', {
            detail: {
                cronExpression: this.newCronExpression.trim(),
                jobName:        this.newJobName.trim() || this.jobName
            }
        }));
    }

    handleCancel() {
        this.dispatchEvent(new CustomEvent('cancel'));
    }

    // ── Private ───────────────────────────────────────────────────────────────

    _validateCron(expr) {
        if (!expr) return 'Cron expression is required.';
        const parts = expr.split(/\s+/);
        if (parts.length < 6 || parts.length > 7) {
            return 'Expected 6–7 space-separated fields: Seconds Minutes Hours Day-of-Month Month Day-of-Week [Year].';
        }
        return null;
    }
}
