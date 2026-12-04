@IsTest
private class ServiceVisitTriggerTest {
    @TestSetup
    static void setupData() {
        Service_Center__c centerA = TestDataFactory.createServiceCenter(
            'Chennai Center',
            'India',
            'Tamil Nadu',
            UserInfo.getUserId(),
            true
        );
        Service_Center__c centerB = TestDataFactory.createServiceCenter(
            'Austin Center',
            'United States',
            'Texas',
            UserInfo.getUserId(),
            true
        );

        TestDataFactory.createTechnician('Arjun', centerA.Id, 'EMP-A1', 'AC', 'Available', UserInfo.getUserId(), true);
        TestDataFactory.createTechnician('Bob', centerB.Id, 'EMP-B1', 'AC', 'Available', UserInfo.getUserId(), true);

        Account acc = TestDataFactory.createAccount('Chennai Corp', false, true);
        Contact con = TestDataFactory.createContact('Iyer', acc.Id, 'India', '9840011223', true);
        Asset ast = TestDataFactory.createAsset('Window AC', acc.Id, 'AC', Date.today().addDays(-20), true);
        TestDataFactory.createCase(acc.Id, con.Id, ast.Id, centerA.Id, 'AC', true);
        TestDataFactory.createSparePart('Fan Motor', 'FM-01', 'AC', 501, 20, true);
    }

    @IsTest
    static void testCompletedChargeCalculationAndCaseTotalsLifecycle() {
        Case parentCase = [SELECT Id FROM Case LIMIT 1];
        Technician__c techA = [SELECT Id FROM Technician__c WHERE Employee_ID__c = 'EMP-A1' LIMIT 1];
        Spare_Part__c part = [SELECT Id FROM Spare_Part__c WHERE Part_Code__c = 'FM-01' LIMIT 1];

        Service_Visit__c visit1 = TestDataFactory.createServiceVisit(
            parentCase.Id,
            techA.Id,
            Datetime.now().addDays(1),
            'Scheduled',
            true
        );
        Service_Visit__c visit2 = TestDataFactory.createServiceVisit(
            parentCase.Id,
            techA.Id,
            Datetime.now().addDays(2),
            'Scheduled',
            true
        );
        TestDataFactory.createPartUsage(visit1.Id, part.Id, 1, null, true);

        Case caseAfterInsert = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :parentCase.Id];
        System.assertEquals(2, caseAfterInsert.Total_Visits__c, 'Two non-cancelled visits expected.');
        System.assertEquals(0, caseAfterInsert.Total_Service_Charge__c, 'No completed visits yet.');

        Test.startTest();
        visit1.Status__c = 'Completed';
        visit2.Status__c = 'Cancelled';
        update new List<Service_Visit__c>{ visit1, visit2 };
        Test.stopTest();

        visit1 = [SELECT Service_Charge__c FROM Service_Visit__c WHERE Id = :visit1.Id];
        // (499 + 501) * 1.18 = 1180.00
        System.assertEquals(1180.00, visit1.Service_Charge__c, 'Completed visit Service_Charge__c mismatch.');

        Case caseAfterComplete = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :parentCase.Id];
        System.assertEquals(1, caseAfterComplete.Total_Visits__c, 'Cancelled visit must be excluded from Total_Visits__c.');
        System.assertEquals(1180.00, caseAfterComplete.Total_Service_Charge__c, 'Case total charge mismatch.');

        // Delete & undelete adjust Case totals
        delete visit1;
        Case caseAfterDelete = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :parentCase.Id];
        System.assertEquals(0, caseAfterDelete.Total_Visits__c, 'Totals should reset to 0 after delete.');
        System.assertEquals(0, caseAfterDelete.Total_Service_Charge__c, 'Charge should reset to 0 after delete.');

        undelete visit1;
        Case caseAfterUndelete = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :parentCase.Id];
        System.assertEquals(1, caseAfterUndelete.Total_Visits__c, 'Totals should restore on undelete.');
        System.assertEquals(1180.00, caseAfterUndelete.Total_Service_Charge__c, 'Charge should restore on undelete.');
    }

    @IsTest
    static void testBulk200ServiceVisits() {
        Case parentCase = [SELECT Id FROM Case LIMIT 1];
        Technician__c techA = [SELECT Id FROM Technician__c WHERE Employee_ID__c = 'EMP-A1' LIMIT 1];

        List<Service_Visit__c> visits = new List<Service_Visit__c>();
        for (Integer i = 0; i < 200; i++) {
            visits.add(
                TestDataFactory.createServiceVisit(
                    parentCase.Id,
                    techA.Id,
                    Datetime.now().addDays(1),
                    'Scheduled',
                    false
                )
            );
        }

        Test.startTest();
        insert visits;
        for (Service_Visit__c v : visits) {
            v.Status__c = 'Completed';
        }
        update visits;
        Test.stopTest();

        Case updatedCase = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :parentCase.Id];
        // Each visit: 499 * 1.18 = 588.82; 200 * 588.82 = 117764.00
        System.assertEquals(200, updatedCase.Total_Visits__c, 'All 200 visits should be counted.');
        System.assertEquals(117764.00, updatedCase.Total_Service_Charge__c, 'Bulk total charge mismatch.');
    }

    @IsTest
    static void testValidationRulesVr02AndVr03AndTriggerToggle() {
        Case parentCase = [SELECT Id FROM Case LIMIT 1];
        Technician__c techB = [SELECT Id FROM Technician__c WHERE Employee_ID__c = 'EMP-B1' LIMIT 1];
        User nonBypassUser = TestDataFactory.createUserWithPermissionSet('svnb', 'System Administrator', null);

        System.runAs(nonBypassUser) {
            // VR_02_Future_Scheduled_Date
            Service_Visit__c pastVisit = TestDataFactory.createServiceVisit(
                parentCase.Id,
                null,
                Datetime.now().addHours(-2),
                'Scheduled',
                false
            );
            try {
                insert pastVisit;
                System.assert(false, 'Expected VR_02_Future_Scheduled_Date to block past Scheduled_Date_Time__c.');
            } catch (DmlException ex) {
                System.assert(ex.getMessage().contains('cannot be in the past'), 'Unexpected VR_02 error: ' + ex.getMessage());
            }

            // VR_03_Technician_Center_Match
            Service_Visit__c crossCenterVisit = TestDataFactory.createServiceVisit(
                parentCase.Id,
                techB.Id,
                Datetime.now().addDays(1),
                'Scheduled',
                false
            );
            try {
                insert crossCenterVisit;
                System.assert(false, 'Expected VR_03_Technician_Center_Match to block cross-center technician.');
            } catch (DmlException ex) {
                System.assert(ex.getMessage().contains('Case Service Center'), 'Unexpected VR_03 error: ' + ex.getMessage());
            }
        }

        // Trigger toggle check
        ServiceVisitTriggerHandler.testActiveOverride = false;
        Service_Visit__c toggledVisit = TestDataFactory.createServiceVisit(
            parentCase.Id,
            null,
            Datetime.now().addDays(1),
            'Scheduled',
            true
        );
        toggledVisit.Status__c = 'Completed';
        update toggledVisit;
        ServiceVisitTriggerHandler.testActiveOverride = null;

        toggledVisit = [SELECT Service_Charge__c FROM Service_Visit__c WHERE Id = :toggledVisit.Id];
        System.assertEquals(null, toggledVisit.Service_Charge__c, 'Disabled trigger should skip charge calculation.');
    }
}
