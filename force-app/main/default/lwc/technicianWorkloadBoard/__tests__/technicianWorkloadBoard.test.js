import { createElement } from 'lwc';
import { registerApexTestWireAdapter } from '@salesforce/sfdx-lwc-jest';
import TechnicianWorkloadBoard from 'c/technicianWorkloadBoard';
import getWorkload from '@salesforce/apex/TechnicianWorkloadController.getWorkload';
import reassignVisit from '@salesforce/apex/TechnicianWorkloadController.reassignVisit';

jest.mock(
    '@salesforce/apex/TechnicianWorkloadController.reassignVisit',
    () => ({
        default: jest.fn()
    }),
    { virtual: true }
);

const getWorkloadAdapter = registerApexTestWireAdapter(getWorkload);

const MOCK_WORKLOAD = [
    {
        Id: 'a0B000000000001AAA',
        Name: 'Amit Green',
        Skills: 'AC',
        Status: 'Available',
        OpenVisitCount: 2,
        OpenVisits: [
            {
                Id: 'a0C000000000001AAA',
                Name: 'SV-00001',
                Status__c: 'Scheduled',
                Scheduled_Date_Time__c: '2026-12-10T10:00:00.000Z',
                Case__r: {
                    CaseNumber: '00001001',
                    Product_Category__c: 'AC'
                }
            }
        ]
    },
    {
        Id: 'a0B000000000002AAA',
        Name: 'Neha Amber',
        Skills: 'Washing Machine',
        Status: 'Available',
        OpenVisitCount: 3,
        OpenVisits: []
    },
    {
        Id: 'a0B000000000003AAA',
        Name: 'Ravi Red',
        Skills: 'Refrigerator',
        Status: 'Available',
        OpenVisitCount: 5,
        OpenVisits: []
    }
];

async function flushPromises() {
    await Promise.resolve();
    await Promise.resolve();
}

function findComboboxByName(shadowRoot, name) {
    return Array.from(shadowRoot.querySelectorAll('lightning-combobox')).find(
        (el) => el.name === name
    );
}

describe('c-technician-workload-board', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('shows loading spinner before wire adapter emits data', () => {
        const element = createElement('c-technician-workload-board', {
            is: TechnicianWorkloadBoard
        });
        element.recordId = 'a0A000000000001AAA';
        document.body.appendChild(element);

        const spinner = element.shadowRoot.querySelector('lightning-spinner');
        expect(spinner).not.toBeNull();
    });

    it('renders Green (0-2), Amber (3-4), and Red (5+) load badges and filters by skill', async () => {
        const element = createElement('c-technician-workload-board', {
            is: TechnicianWorkloadBoard
        });
        element.recordId = 'a0A000000000001AAA';
        document.body.appendChild(element);

        getWorkloadAdapter.emit(MOCK_WORKLOAD);
        await flushPromises();

        expect(element.shadowRoot.querySelector('lightning-spinner')).toBeNull();

        const badges = element.shadowRoot.querySelectorAll('.slds-badge');
        expect(badges.length).toBe(3);

        expect(badges[0].textContent.trim()).toBe('2 Open');
        expect(badges[0].classList.contains('slds-theme_success')).toBe(true);

        expect(badges[1].textContent.trim()).toBe('3 Open');
        expect(badges[1].classList.contains('slds-theme_warning')).toBe(true);

        expect(badges[2].textContent.trim()).toBe('5 Open');
        expect(badges[2].classList.contains('slds-theme_error')).toBe(true);

        // Client-side skill filter
        const combobox = findComboboxByName(element.shadowRoot, 'skillFilter');
        expect(combobox).not.toBeUndefined();
        combobox.dispatchEvent(new CustomEvent('change', { detail: { value: 'AC' } }));
        await flushPromises();

        const filteredCards = element.shadowRoot.querySelectorAll('.tech-card');
        expect(filteredCards.length).toBe(1);
    });

    it('renders empty state when no technicians are returned', async () => {
        const element = createElement('c-technician-workload-board', {
            is: TechnicianWorkloadBoard
        });
        element.recordId = 'a0A000000000001AAA';
        document.body.appendChild(element);

        getWorkloadAdapter.emit([]);
        await flushPromises();

        expect(element.shadowRoot.querySelector('lightning-spinner')).toBeNull();
        expect(element.shadowRoot.querySelectorAll('.tech-card').length).toBe(0);
        const emptyHeading = element.shadowRoot.querySelector('.slds-illustration .slds-text-heading_small');
        expect(emptyHeading).not.toBeNull();
        expect(emptyHeading.textContent).toBe('No Technicians Found');
    });

    it('renders error alert when wire adapter emits an error', async () => {
        const element = createElement('c-technician-workload-board', {
            is: TechnicianWorkloadBoard
        });
        element.recordId = 'a0A000000000001AAA';
        document.body.appendChild(element);

        getWorkloadAdapter.error({ message: 'Insufficient access to Service Center' });
        await flushPromises();

        expect(element.shadowRoot.querySelector('lightning-spinner')).toBeNull();
        const alertBox = element.shadowRoot.querySelector('[role="alert"]');
        expect(alertBox).not.toBeNull();
        expect(alertBox.textContent).toContain('Insufficient access to Service Center');
    });

    it('opens reassignment modal and invokes reassignVisit imperatively', async () => {
        reassignVisit.mockResolvedValue();

        const element = createElement('c-technician-workload-board', {
            is: TechnicianWorkloadBoard
        });
        element.recordId = 'a0A000000000001AAA';
        document.body.appendChild(element);

        const toastHandler = jest.fn();
        element.addEventListener('lightning__showtoast', toastHandler);

        getWorkloadAdapter.emit(MOCK_WORKLOAD);
        await flushPromises();

        const reassignButton = element.shadowRoot.querySelector('lightning-button[data-visit-id]');
        reassignButton.click();
        await flushPromises();

        const modal = element.shadowRoot.querySelector('section[role="dialog"]');
        expect(modal).not.toBeNull();

        const targetSelect = findComboboxByName(element.shadowRoot, 'targetTechnician');
        expect(targetSelect).not.toBeUndefined();
        targetSelect.dispatchEvent(new CustomEvent('change', { detail: { value: 'a0B000000000002AAA' } }));
        await flushPromises();

        const confirmBtn = Array.from(element.shadowRoot.querySelectorAll('lightning-button')).find(
            (btn) => btn.label === 'Confirm Reassign'
        );
        confirmBtn.click();
        await flushPromises();

        expect(reassignVisit).toHaveBeenCalledWith({
            visitId: 'a0C000000000001AAA',
            newTechnicianId: 'a0B000000000002AAA'
        });
        expect(toastHandler).toHaveBeenCalled();
    });
});
