import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getWorkload from '@salesforce/apex/TechnicianWorkloadController.getWorkload';
import reassignVisit from '@salesforce/apex/TechnicianWorkloadController.reassignVisit';

const SKILL_OPTIONS = [
    { label: 'All Skills', value: 'ALL' },
    { label: 'AC', value: 'AC' },
    { label: 'Washing Machine', value: 'Washing Machine' },
    { label: 'Refrigerator', value: 'Refrigerator' }
];

export default class TechnicianWorkloadBoard extends LightningElement {
    @api recordId;

    selectedSkill = 'ALL';
    technicians = [];
    errorMessage;
    isLoading = true;
    isSaving = false;

    isModalOpen = false;
    selectedVisitId;
    selectedVisitName;
    selectedCurrentTechId;
    selectedTargetTechId;

    wiredWorkloadResult;

    get skillOptions() {
        return SKILL_OPTIONS;
    }

    @wire(getWorkload, { centerId: '$recordId' })
    wiredWorkload(result) {
        this.wiredWorkloadResult = result;
        const { data, error } = result;

        if (data) {
            this.isLoading = false;
            this.errorMessage = undefined;
            this.technicians = data.map((tech) => this.enrichTechnician(tech));
        } else if (error) {
            this.isLoading = false;
            this.technicians = [];
            this.errorMessage = this.extractErrorMessage(error);
        }
    }

    get filteredTechnicians() {
        if (this.selectedSkill === 'ALL') {
            return this.technicians;
        }
        return this.technicians.filter((tech) =>
            tech.skillList.includes(this.selectedSkill)
        );
    }

    get hasTechnicians() {
        return this.filteredTechnicians.length > 0;
    }

    get showEmptyState() {
        return !this.isLoading && !this.errorMessage && !this.hasTechnicians;
    }

    get reassignTechOptions() {
        return this.technicians
            .filter(
                (tech) =>
                    tech.Status === 'Available' &&
                    tech.Id !== this.selectedCurrentTechId
            )
            .map((tech) => ({
                label: `${tech.Name} (${tech.OpenVisitCount} open)`,
                value: tech.Id
            }));
    }

    get hasReassignTargets() {
        return this.reassignTechOptions.length > 0;
    }

    get isConfirmDisabled() {
        return this.isSaving || !this.selectedTargetTechId || !this.hasReassignTargets;
    }

    enrichTechnician(tech) {
        const count = tech.OpenVisitCount || 0;
        const skillList = tech.Skills ? tech.Skills.split(';') : [];
        const formattedVisits = (tech.OpenVisits || []).map((visit) => ({
            ...visit,
            caseNumber: visit.Case__r ? visit.Case__r.CaseNumber : 'N/A',
            productCategory: visit.Case__r && visit.Case__r.Product_Category__c
                ? visit.Case__r.Product_Category__c
                : 'General'
        }));

        return {
            ...tech,
            skillList,
            skillsDisplay: skillList.length > 0 ? skillList.join(', ') : 'None',
            badgeClass: this.computeBadgeClass(count),
            badgeLabel: `${count} Open`,
            hasOpenVisits: formattedVisits.length > 0,
            formattedVisits
        };
    }

    computeBadgeClass(openCount) {
        if (openCount >= 5) {
            return 'slds-badge slds-theme_error';
        }
        if (openCount >= 3) {
            return 'slds-badge slds-theme_warning';
        }
        return 'slds-badge slds-theme_success';
    }

    handleSkillChange(event) {
        this.selectedSkill = event.detail.value;
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await refreshApex(this.wiredWorkloadResult);
        } catch (error) {
            this.errorMessage = this.extractErrorMessage(error);
        } finally {
            this.isLoading = false;
        }
    }

    handleOpenReassignModal(event) {
        const { visitId, visitName, techId } = event.currentTarget.dataset;
        this.selectedVisitId = visitId;
        this.selectedVisitName = visitName;
        this.selectedCurrentTechId = techId;
        this.selectedTargetTechId = undefined;
        this.isModalOpen = true;
    }

    handleCloseModal() {
        this.isModalOpen = false;
        this.selectedVisitId = undefined;
        this.selectedVisitName = undefined;
        this.selectedCurrentTechId = undefined;
        this.selectedTargetTechId = undefined;
    }

    handleTargetTechChange(event) {
        this.selectedTargetTechId = event.detail.value;
    }

    async handleConfirmReassign() {
        if (!this.selectedVisitId || !this.selectedTargetTechId) {
            return;
        }

        this.isSaving = true;
        try {
            await reassignVisit({
                visitId: this.selectedVisitId,
                newTechnicianId: this.selectedTargetTechId
            });
            this.showToast(
                'Visit Reassigned',
                `Service Visit ${this.selectedVisitName} has been reassigned.`,
                'success'
            );
            this.handleCloseModal();
            await refreshApex(this.wiredWorkloadResult);
        } catch (error) {
            this.showToast(
                'Reassignment Failed',
                this.extractErrorMessage(error),
                'error'
            );
        } finally {
            this.isSaving = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }

    extractErrorMessage(error) {
        if (!error) {
            return 'An unknown error occurred.';
        }
        if (typeof error === 'string') {
            return error;
        }
        if (error.body) {
            if (Array.isArray(error.body)) {
                return error.body.map((item) => item.message).join(', ');
            }
            if (typeof error.body.message === 'string') {
                return error.body.message;
            }
        }
        if (typeof error.message === 'string') {
            return error.message;
        }
        return 'An unexpected error occurred while processing the request.';
    }
}
