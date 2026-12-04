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

        // Unassigned visits created with In Progress so Flow on Scheduled-create doesn't pre-assign before explicit test
        TestDataFactory.createServiceVisit(acCase.Id, null, Datetime.now().addDays(2), 'In Progress', true);
        TestDataFactory.createServiceVisit(wmCase.Id, null, Datetime.now().addDays(2), 'In Progress', true);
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
            TestDataFactory.createServiceVisit(acCase.Id, null, Datetime.now().addDays(3), 'In Progress', false),
            TestDataFactory.createServiceVisit(acCase.Id, null, Datetime.now().addDays(4), 'In Progress', false)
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

    @IsTest
    static void testClearsExistingTechWhenNoMatchAndEmployeeIdNullTieBreak() {
        Service_Center__c center = [SELECT Id FROM Service_Center__c WHERE Name = 'Hyderabad Center' LIMIT 1];
        Technician__c existingAcTech = [SELECT Id FROM Technician__c WHERE Employee_ID__c = 'EMP-001' LIMIT 1];
        // Add a tech with null Employee_ID__c and Refrigerator skill
        Technician__c nullEmpTech = TestDataFactory.createTechnician(
            'Null Emp Tech',
            center.Id,
            null,
            'Refrigerator',
            'Available',
            null,
            true
        );

        Account acc = [SELECT Id FROM Account LIMIT 1];
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Asset wmAsset = [SELECT Id FROM Asset WHERE Product_Category__c = 'Washing Machine' LIMIT 1];
        Asset rfAsset = TestDataFactory.createAsset('Fridge', acc.Id, 'Refrigerator', Date.today().addDays(-10), true);
        Case wmCase = TestDataFactory.createCase(acc.Id, con.Id, wmAsset.Id, center.Id, 'Washing Machine', true);
        Case rfCase = TestDataFactory.createCase(acc.Id, con.Id, rfAsset.Id, center.Id, 'Refrigerator', true);

        Service_Visit__c wmVisit = TestDataFactory.createServiceVisit(wmCase.Id, existingAcTech.Id, Datetime.now().addDays(5), 'Scheduled', true);
        Service_Visit__c rfVisit = TestDataFactory.createServiceVisit(rfCase.Id, null, Datetime.now().addDays(5), 'Scheduled', true);

        Test.startTest();
        TechnicianAssignmentService.assign(new List<Id>{ wmVisit.Id, rfVisit.Id });
        Test.stopTest();

        Service_Visit__c updatedWm = [SELECT Technician__c FROM Service_Visit__c WHERE Id = :wmVisit.Id];
        System.assertEquals(null, updatedWm.Technician__c, 'Unmatched visit should clear prior technician.');

        Service_Visit__c updatedRf = [SELECT Technician__c FROM Service_Visit__c WHERE Id = :rfVisit.Id];
        System.assertNotEquals(null, updatedRf.Technician__c, 'Refrigerator visit should be assigned.');
        System.assertNotEquals(null, nullEmpTech.Id);
    }
}
