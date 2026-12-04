@IsTest
private class TechnicianAssignmentTest {
    @TestSetup
    static void setupData() {
        User techUser1 = TestDataFactory.createUserWithPermissionSet('tusr1', 'Standard User', 'VoltCare_Technician');
        User techUser2 = TestDataFactory.createUserWithPermissionSet('tusr2', 'Standard User', 'VoltCare_Technician');

        Service_Center__c hydCenter = TestDataFactory.createServiceCenter(
            'Hyderabad Center',
            'India',
            'Telangana',
            UserInfo.getUserId(),
            true
        );
        Service_Center__c sfCenter = TestDataFactory.createServiceCenter(
            'San Francisco Center',
            'United States',
            'California',
            UserInfo.getUserId(),
            true
        );

        // Two Available AC techs in Hyderabad (tie-break EMP-001 vs EMP-002), one On Leave, one wrong skill
        Technician__c t1 = TestDataFactory.createTechnician(
            'Tech One',
            hydCenter.Id,
            'EMP-002',
            'AC;Refrigerator',
            'Available',
            techUser1.Id,
            true
        );
        TestDataFactory.createTechnician(
            'Tech Two',
            hydCenter.Id,
            'EMP-001',
            'AC',
            'Available',
            techUser2.Id,
            true
        );
        TestDataFactory.createTechnician(
            'Tech OnLeave',
            hydCenter.Id,
            'EMP-000',
            'AC',
            'On Leave',
            null,
            true
        );
        TestDataFactory.createTechnician(
            'Tech OtherCenter',
            sfCenter.Id,
            'EMP-003',
            'AC',
            'Available',
            null,
            true
        );

        Account acc = TestDataFactory.createAccount('Test Account', false, true);
        Contact con = TestDataFactory.createContact('Patel', acc.Id, 'India', '9876501234', true);
        Asset acAsset = TestDataFactory.createAsset('Split AC', acc.Id, 'AC', Date.today().addDays(-10), true);
        Asset wmAsset = TestDataFactory.createAsset('Washer', acc.Id, 'Washing Machine', Date.today().addDays(-10), true);

        Case acCase = TestDataFactory.createCase(acc.Id, con.Id, acAsset.Id, hydCenter.Id, 'AC', true);
        Case wmCase = TestDataFactory.createCase(acc.Id, con.Id, wmAsset.Id, hydCenter.Id, 'Washing Machine', true);

        // Give Tech One 1 existing open visit so Tech Two (0 open) is picked first
        TestDataFactory.createServiceVisit(acCase.Id, t1.Id, Datetime.now().addDays(1), 'In Progress', true);

        // Unassigned visits for test
        TestDataFactory.createServiceVisit(acCase.Id, null, Datetime.now().addDays(2), 'Scheduled', true);
        TestDataFactory.createServiceVisit(wmCase.Id, null, Datetime.now().addDays(2), 'Scheduled', true);
    }

    @IsTest
    static void testLeastLoadedAssignmentTieBreakerAndUnmatchedTask() {
        List<Service_Visit__c> unassigned = [
            SELECT Id, Case__r.Product_Category__c
            FROM Service_Visit__c
            WHERE Technician__c = NULL
        ];
        List<Id> visitIds = new List<Id>();
        Id acVisitId;
        Id wmVisitId;
        for (Service_Visit__c v : unassigned) {
            visitIds.add(v.Id);
            if (v.Case__r.Product_Category__c == 'AC') {
                acVisitId = v.Id;
            } else {
                wmVisitId = v.Id;
            }
        }

        Test.startTest();
        TechnicianAssignmentService.assign(visitIds);
        // Empty input guard coverage
        TechnicianAssignmentService.assign(new List<Id>());
        Test.stopTest();

        Technician__c techTwo = [SELECT Id, User__c FROM Technician__c WHERE Employee_ID__c = 'EMP-001' LIMIT 1];
        Service_Visit__c assignedAcVisit = [SELECT Technician__c, OwnerId FROM Service_Visit__c WHERE Id = :acVisitId];
        System.assertEquals(techTwo.Id, assignedAcVisit.Technician__c, 'Least-loaded available AC tech should be chosen.');
        System.assertEquals(techTwo.User__c, assignedAcVisit.OwnerId, 'OwnerId should match Technician User__c.');

        Service_Visit__c unmatchedWmVisit = [SELECT Technician__c FROM Service_Visit__c WHERE Id = :wmVisitId];
        System.assertEquals(null, unmatchedWmVisit.Technician__c, 'Unmatched visit should stay unassigned.');

        List<Task> tasks = [SELECT Id, Subject, WhatId, OwnerId FROM Task WHERE WhatId = :wmVisitId];
        System.assertEquals(1, tasks.size(), 'Manager follow-up Task should be created for unmatched visit.');
    }

    @IsTest
    static void testTieBreakerAndBulkBalancing() {
        Case acCase = [SELECT Id FROM Case WHERE Product_Category__c = 'AC' LIMIT 1];
        // Close existing visits so both EMP-001 and EMP-002 start with 0 open visits
        List<Service_Visit__c> existing = [SELECT Id, Status__c FROM Service_Visit__c WHERE Technician__c != NULL];
        for (Service_Visit__c v : existing) {
            v.Status__c = 'Completed';
        }
        update existing;

        List<Service_Visit__c> newVisits = new List<Service_Visit__c>{
            TestDataFactory.createServiceVisit(acCase.Id, null, Datetime.now().addDays(3), 'Scheduled', false),
            TestDataFactory.createServiceVisit(acCase.Id, null, Datetime.now().addDays(4), 'Scheduled', false)
        };
        insert newVisits;

        Test.startTest();
        TechnicianAssignmentService.assign(new List<Id>{ newVisits[0].Id, newVisits[1].Id });
        Test.stopTest();

        List<Service_Visit__c> results = [
            SELECT Technician__r.Employee_ID__c
            FROM Service_Visit__c
            WHERE Id IN :newVisits
            ORDER BY Scheduled_Date_Time__c ASC
        ];
        System.assertEquals('EMP-001', results[0].Technician__r.Employee_ID__c, 'Lowest Employee_ID__c breaks 0-0 tie.');
        System.assertEquals('EMP-002', results[1].Technician__r.Employee_ID__c, 'Second visit balances to EMP-002.');
    }
}
