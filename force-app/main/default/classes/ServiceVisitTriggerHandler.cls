/**
 * Handler for ServiceVisitTrigger: calculates Service_Charge__c on completion and maintains
 * parent Case.Total_Visits__c and Case.Total_Service_Charge__c using a single aggregate query and DML.
 */
public with sharing class ServiceVisitTriggerHandler {
    private static final String TRIGGER_SETTING_NAME = 'ServiceVisitTrigger';
    private static final String STATUS_COMPLETED = 'Completed';
    private static final String STATUS_CANCELLED = 'Cancelled';
    private static Boolean isUpdatingCases = false;

    @TestVisible
    private static Boolean testActiveOverride;

    /**
     * Checks Trigger_Setting__mdt (and @TestVisible override during tests) to determine if active.
     *
     * @return True if trigger execution is enabled.
     */
    private static Boolean isTriggerActive() {
        if (Test.isRunningTest() && testActiveOverride != null) {
            return testActiveOverride;
        }
        Trigger_Setting__mdt setting = Trigger_Setting__mdt.getInstance(TRIGGER_SETTING_NAME);
        return setting == null || setting.Active__c;
    }

    /**
     * Calculates Service_Charge__c when Status__c transitions to Completed.
     *
     * @param newList Updated Service_Visit__c records.
     * @param oldMap Previous versions keyed by Id.
     */
    public static void handleBeforeUpdate(List<Service_Visit__c> newList, Map<Id, Service_Visit__c> oldMap) {
        if (!isTriggerActive() || newList == null || newList.isEmpty()) {
            return;
        }

        List<Service_Visit__c> completedVisits = new List<Service_Visit__c>();
        Set<Id> caseIds = new Set<Id>();

        for (Service_Visit__c visit : newList) {
            Service_Visit__c oldVisit = oldMap.get(visit.Id);
            if (
                visit.Status__c == STATUS_COMPLETED &&
                (oldVisit == null || oldVisit.Status__c != STATUS_COMPLETED)
            ) {
                completedVisits.add(visit);
                if (visit.Case__c != null) {
                    caseIds.add(visit.Case__c);
                }
            }
        }

        if (completedVisits.isEmpty()) {
            return;
        }

        Map<Id, Case> caseMap = caseIds.isEmpty()
            ? new Map<Id, Case>()
            : new Map<Id, Case>(
                  [
                      SELECT
                          Id,
                          Goodwill_Amount__c,
                          Goodwill_Approved__c,
                          AssetId,
                          Asset.Under_Warranty__c,
                          AccountId,
                          Account.AMC_Active__c
                      FROM Case
                      WHERE Id IN :caseIds
                  ]
              );

        for (Service_Visit__c visit : completedVisits) {
            Case parentCase = caseMap.get(visit.Case__c);
            Account parentAccount = parentCase != null ? parentCase.Account : null;
            IServiceChargeCalculator calculator = ServiceChargeCalculatorFactory.getCalculator(
                parentCase,
                parentAccount
            );
            visit.Service_Charge__c = calculator.calculate(visit, parentCase);
        }
    }

    /**
     * Recalculates parent Case totals after Service_Visit__c DML events.
     *
     * @param newList Current trigger records (null on delete).
     * @param oldList Prior trigger records (null on insert/undelete).
     * @param oldMap Prior trigger map (non-null on update).
     */
    public static void handleAfterChange(
        List<Service_Visit__c> newList,
        List<Service_Visit__c> oldList,
        Map<Id, Service_Visit__c> oldMap
    ) {
        if (!isTriggerActive() || isUpdatingCases) {
            return;
        }

        Set<Id> affectedCaseIds = new Set<Id>();
        if (oldMap != null && newList != null) {
            for (Service_Visit__c visit : newList) {
                Service_Visit__c oldVisit = oldMap.get(visit.Id);
                Boolean statusAffectsTotals =
                    oldVisit != null &&
                    visit.Status__c != oldVisit.Status__c &&
                    (visit.Status__c == STATUS_COMPLETED ||
                    oldVisit.Status__c == STATUS_COMPLETED ||
                    visit.Status__c == STATUS_CANCELLED ||
                    oldVisit.Status__c == STATUS_CANCELLED);
                if (
                    oldVisit == null ||
                    statusAffectsTotals ||
                    visit.Service_Charge__c != oldVisit.Service_Charge__c ||
                    visit.Case__c != oldVisit.Case__c
                ) {
                    if (visit.Case__c != null) {
                        affectedCaseIds.add(visit.Case__c);
                    }
                    if (oldVisit != null && oldVisit.Case__c != null) {
                        affectedCaseIds.add(oldVisit.Case__c);
                    }
                }
            }
        } else {
            if (newList != null) {
                for (Service_Visit__c visit : newList) {
                    if (visit.Case__c != null) {
                        affectedCaseIds.add(visit.Case__c);
                    }
                }
            }
            if (oldList != null) {
                for (Service_Visit__c visit : oldList) {
                    if (visit.Case__c != null) {
                        affectedCaseIds.add(visit.Case__c);
                    }
                }
            }
        }

        if (affectedCaseIds.isEmpty()) {
            return;
        }

        Map<Id, Integer> totalVisitsByCase = new Map<Id, Integer>();
        Map<Id, Decimal> totalChargeByCase = new Map<Id, Decimal>();
        for (Id caseId : affectedCaseIds) {
            totalVisitsByCase.put(caseId, 0);
            totalChargeByCase.put(caseId, 0);
        }

        for (AggregateResult ar : [
            SELECT Case__c caseId, Status__c status, COUNT(Id) visitCount, SUM(Service_Charge__c) totalCharge
            FROM Service_Visit__c
            WHERE Case__c IN :affectedCaseIds
            GROUP BY Case__c, Status__c
        ]) {
            Id caseId = (Id) ar.get('caseId');
            String status = (String) ar.get('status');
            Integer countVal = (Integer) ar.get('visitCount');
            Decimal chargeVal = (Decimal) ar.get('totalCharge');

            if (status != STATUS_CANCELLED && countVal != null) {
                totalVisitsByCase.put(caseId, totalVisitsByCase.get(caseId) + countVal);
            }
            if (status == STATUS_COMPLETED && chargeVal != null) {
                totalChargeByCase.put(caseId, totalChargeByCase.get(caseId) + chargeVal);
            }
        }

        List<Case> casesToUpdate = new List<Case>();
        for (Id caseId : affectedCaseIds) {
            casesToUpdate.add(
                new Case(
                    Id = caseId,
                    Total_Visits__c = totalVisitsByCase.get(caseId),
                    Total_Service_Charge__c = totalChargeByCase.get(caseId)
                )
            );
        }

        isUpdatingCases = true;
        try {
            update casesToUpdate;
        } finally {
            isUpdatingCases = false;
        }
    }
}
