/**
 * Invocable assignment engine that pairs Service Visits with the least-loaded Available technician
 * matching the Case Service Center and Product Category, or creates a Manager follow-up Task.
 */
public with sharing class TechnicianAssignmentService {
    private static final String STATUS_AVAILABLE = 'Available';
    private static final Set<String> OPEN_VISIT_STATUSES = new Set<String>{ 'Scheduled', 'In Progress' };

    /**
     * Assigns the least-loaded matching Available technician to each Service Visit.
     *
     * @param visitIds List of Service_Visit__c record IDs to assign.
     */
    @InvocableMethod(
        label='Assign Technician to Service Visits'
        description='Assigns the least-loaded Available technician matching center and product category, or creates a manager follow-up Task.'
    )
    public static void assign(List<Id> visitIds) {
        Integer queriesBefore = Limits.getQueries();
        System.debug(LoggingLevel.INFO, 'TechnicianAssignmentService.assign queries before: ' + queriesBefore);

        if (visitIds == null || visitIds.isEmpty()) {
            return;
        }

        List<Service_Visit__c> visits = [
            SELECT
                Id,
                Name,
                Technician__c,
                OwnerId,
                Case__c,
                Case__r.Service_Center__c,
                Case__r.Service_Center__r.Manager__c,
                Case__r.Product_Category__c
            FROM Service_Visit__c
            WHERE Id IN :visitIds
        ];

        if (visits.isEmpty()) {
            return;
        }

        Set<Id> centerIds = new Set<Id>();
        Set<String> categories = new Set<String>();
        for (Service_Visit__c visit : visits) {
            if (visit.Case__r != null && visit.Case__r.Service_Center__c != null) {
                centerIds.add(visit.Case__r.Service_Center__c);
            }
            if (visit.Case__r != null && String.isNotBlank(visit.Case__r.Product_Category__c)) {
                categories.add(visit.Case__r.Product_Category__c);
            }
        }

        Map<Id, List<Technician__c>> techsByCenter = new Map<Id, List<Technician__c>>();
        Set<Id> candidateTechIds = new Set<Id>();

        if (!centerIds.isEmpty() && !categories.isEmpty()) {
            Map<String, Object> bindParams = new Map<String, Object>{
                'centerIds' => centerIds,
                'statusAvailable' => STATUS_AVAILABLE
            };
            List<String> includeBindTokens = new List<String>();
            Integer catIndex = 0;
            for (String category : categories) {
                String bindKey = 'cat' + catIndex;
                catIndex++;
                bindParams.put(bindKey, category);
                includeBindTokens.add(':' + bindKey);
            }

            String techSoql =
                'SELECT Id, Name, Service_Center__c, Employee_ID__c, Skills__c, User__c ' +
                'FROM Technician__c ' +
                'WHERE Service_Center__c IN :centerIds ' +
                'AND Status__c = :statusAvailable ' +
                'AND Skills__c INCLUDES (' +
                String.join(includeBindTokens, ', ') +
                ') ' +
                'ORDER BY Employee_ID__c ASC NULLS LAST';

            List<Technician__c> matchingTechs = Database.queryWithBinds(
                techSoql,
                bindParams,
                AccessLevel.SYSTEM_MODE
            );

            for (Technician__c tech : matchingTechs) {
                candidateTechIds.add(tech.Id);
                if (!techsByCenter.containsKey(tech.Service_Center__c)) {
                    techsByCenter.put(tech.Service_Center__c, new List<Technician__c>());
                }
                techsByCenter.get(tech.Service_Center__c).add(tech);
            }
        }

        Map<Id, Integer> openLoadByTech = new Map<Id, Integer>();
        for (Id techId : candidateTechIds) {
            openLoadByTech.put(techId, 0);
        }

        if (!candidateTechIds.isEmpty()) {
            for (AggregateResult ar : [
                SELECT Technician__c techId, COUNT(Id) openCount
                FROM Service_Visit__c
                WHERE Technician__c IN :candidateTechIds AND Status__c IN :OPEN_VISIT_STATUSES
                GROUP BY Technician__c
            ]) {
                Id techId = (Id) ar.get('techId');
                Integer openCount = (Integer) ar.get('openCount');
                openLoadByTech.put(techId, openCount == null ? 0 : openCount);
            }
        }

        List<Service_Visit__c> visitsToUpdate = new List<Service_Visit__c>();
        List<Task> followUpTasks = new List<Task>();

        for (Service_Visit__c visit : visits) {
            Id centerId = visit.Case__r != null ? visit.Case__r.Service_Center__c : null;
            String category = visit.Case__r != null ? visit.Case__r.Product_Category__c : null;
            Technician__c selectedTech = pickLeastLoadedTechnician(
                techsByCenter.get(centerId),
                category,
                openLoadByTech
            );

            if (selectedTech != null) {
                visit.Technician__c = selectedTech.Id;
                if (selectedTech.User__c != null) {
                    visit.OwnerId = selectedTech.User__c;
                }
                visitsToUpdate.add(visit);
                openLoadByTech.put(selectedTech.Id, openLoadByTech.get(selectedTech.Id) + 1);
            } else {
                if (visit.Technician__c != null) {
                    visit.Technician__c = null;
                    visitsToUpdate.add(visit);
                }
                Id managerId = (visit.Case__r != null && visit.Case__r.Service_Center__r != null)
                    ? visit.Case__r.Service_Center__r.Manager__c
                    : null;
                followUpTasks.add(
                    new Task(
                        Subject = 'Assign Technician Manually - ' + visit.Name,
                        WhatId = visit.Id,
                        OwnerId = managerId != null ? managerId : UserInfo.getUserId(),
                        Status = 'Not Started',
                        Priority = 'High',
                        ActivityDate = Date.today().addDays(1),
                        Description = 'No Available technician matched Service Center and Product Category (' +
                            String.valueOf(category) +
                            ').'
                    )
                );
            }
        }

        if (!visitsToUpdate.isEmpty()) {
            update visitsToUpdate;
        }
        if (!followUpTasks.isEmpty()) {
            insert followUpTasks;
        }

        Integer queriesAfter = Limits.getQueries();
        System.debug(LoggingLevel.INFO, 'TechnicianAssignmentService.assign queries after: ' + queriesAfter);
    }

    private static Technician__c pickLeastLoadedTechnician(
        List<Technician__c> centerTechs,
        String requiredCategory,
        Map<Id, Integer> openLoadByTech
    ) {
        if (centerTechs == null || centerTechs.isEmpty() || String.isBlank(requiredCategory)) {
            return null;
        }

        Technician__c bestTech;
        Integer bestLoad;

        for (Technician__c tech : centerTechs) {
            if (!hasSkill(tech.Skills__c, requiredCategory)) {
                continue;
            }
            Integer currentLoad = openLoadByTech.containsKey(tech.Id) ? openLoadByTech.get(tech.Id) : 0;
            if (bestTech == null || currentLoad < bestLoad) {
                bestTech = tech;
                bestLoad = currentLoad;
            } else if (currentLoad == bestLoad && compareEmployeeIds(tech.Employee_ID__c, bestTech.Employee_ID__c) < 0) {
                bestTech = tech;
            }
        }
        return bestTech;
    }

    private static Boolean hasSkill(String skillsValue, String requiredCategory) {
        if (String.isBlank(skillsValue)) {
            return false;
        }
        Set<String> skillSet = new Set<String>(skillsValue.split(';'));
        return skillSet.contains(requiredCategory);
    }

    private static Integer compareEmployeeIds(String leftId, String rightId) {
        if (leftId == rightId) {
            return 0;
        }
        if (leftId == null) {
            return 1;
        }
        if (rightId == null) {
            return -1;
        }
        return leftId.compareTo(rightId);
    }
}
