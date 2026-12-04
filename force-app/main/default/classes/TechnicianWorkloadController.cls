/**
 * Apex controller for the technicianWorkloadBoard LWC on Service_Center__c record pages.
 */
public with sharing class TechnicianWorkloadController {
    private static final Set<String> OPEN_VISIT_STATUSES = new Set<String>{ 'Scheduled', 'In Progress' };

    /**
     * Wrapper exposing Technician metadata and current open Service Visits to LWC.
     */
    public class TechnicianWorkloadWrapper {
        @AuraEnabled
        public Id Id;
        @AuraEnabled
        public String Name;
        @AuraEnabled
        public String Skills;
        @AuraEnabled
        public String Status;
        @AuraEnabled
        public Integer OpenVisitCount;
        @AuraEnabled
        public List<Service_Visit__c> OpenVisits;

        /**
         * Constructs a workload wrapper for a Technician.
         *
         * @param tech Technician__c record.
         * @param visits Open Service_Visit__c records assigned to this technician.
         */
        public TechnicianWorkloadWrapper(Technician__c tech, List<Service_Visit__c> visits) {
            this.Id = tech.Id;
            this.Name = tech.Name;
            this.Skills = tech.Skills__c;
            this.Status = tech.Status__c;
            this.OpenVisits = visits != null ? visits : new List<Service_Visit__c>();
            this.OpenVisitCount = this.OpenVisits.size();
        }
    }

    /**
     * Returns workload wrappers for all Technicians at the specified Service Center using USER_MODE.
     *
     * @param centerId Service_Center__c record ID.
     * @return List of TechnicianWorkloadWrapper ordered by Technician Name.
     */
    @AuraEnabled(cacheable=true)
    public static List<TechnicianWorkloadWrapper> getWorkload(Id centerId) {
        if (centerId == null) {
            return new List<TechnicianWorkloadWrapper>();
        }

        List<Technician__c> technicians = [
            SELECT Id, Name, Skills__c, Status__c
            FROM Technician__c
            WHERE Service_Center__c = :centerId
            WITH USER_MODE
            ORDER BY Name ASC
        ];

        if (technicians.isEmpty()) {
            return new List<TechnicianWorkloadWrapper>();
        }

        Set<Id> techIds = new Set<Id>();
        for (Technician__c tech : technicians) {
            techIds.add(tech.Id);
        }

        Map<Id, List<Service_Visit__c>> visitsByTech = new Map<Id, List<Service_Visit__c>>();
        for (Service_Visit__c visit : [
            SELECT
                Id,
                Name,
                Case__c,
                Case__r.CaseNumber,
                Case__r.Subject,
                Case__r.Product_Category__c,
                Scheduled_Date_Time__c,
                Status__c,
                Technician__c
            FROM Service_Visit__c
            WHERE Technician__c IN :techIds AND Status__c IN :OPEN_VISIT_STATUSES
            WITH USER_MODE
            ORDER BY Scheduled_Date_Time__c ASC NULLS LAST
        ]) {
            if (!visitsByTech.containsKey(visit.Technician__c)) {
                visitsByTech.put(visit.Technician__c, new List<Service_Visit__c>());
            }
            visitsByTech.get(visit.Technician__c).add(visit);
        }

        List<TechnicianWorkloadWrapper> results = new List<TechnicianWorkloadWrapper>();
        for (Technician__c tech : technicians) {
            results.add(new TechnicianWorkloadWrapper(tech, visitsByTech.get(tech.Id)));
        }
        return results;
    }

    /**
     * Reassigns an open Service Visit to another Available technician.
     *
     * @param visitId Service_Visit__c record ID to reassign.
     * @param newTechnicianId Target Technician__c record ID.
     */
    @AuraEnabled
    public static void reassignVisit(Id visitId, Id newTechnicianId) {
        if (visitId == null || newTechnicianId == null) {
            throw createAuraException('Both Service Visit and target Technician are required.');
        }

        List<Service_Visit__c> visits = [
            SELECT Id, Technician__c, OwnerId, Case__r.Service_Center__c
            FROM Service_Visit__c
            WHERE Id = :visitId
            WITH USER_MODE
            LIMIT 1
        ];
        if (visits.isEmpty()) {
            throw createAuraException('Service Visit was not found or is not accessible.');
        }

        List<Technician__c> technicians = [
            SELECT Id, Status__c, User__c, Service_Center__c
            FROM Technician__c
            WHERE Id = :newTechnicianId
            WITH USER_MODE
            LIMIT 1
        ];
        if (technicians.isEmpty()) {
            throw createAuraException('Selected Technician was not found or is not accessible.');
        }

        Service_Visit__c visitToUpdate = visits[0];
        Technician__c targetTech = technicians[0];
        if (targetTech.Status__c != 'Available') {
            throw createAuraException('Only Available technicians can be assigned to a Service Visit.');
        }
        if (
            visitToUpdate.Case__r != null &&
            visitToUpdate.Case__r.Service_Center__c != null &&
            targetTech.Service_Center__c != visitToUpdate.Case__r.Service_Center__c
        ) {
            throw createAuraException('Assigned Technician must belong to the Case Service Center.');
        }
        visitToUpdate.Technician__c = targetTech.Id;
        if (targetTech.User__c != null) {
            visitToUpdate.OwnerId = targetTech.User__c;
        }

        try {
            Database.update(visitToUpdate, AccessLevel.USER_MODE);
        } catch (DmlException ex) {
            throw createAuraException(ex.getDmlMessage(0));
        }
    }

    private static AuraHandledException createAuraException(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
