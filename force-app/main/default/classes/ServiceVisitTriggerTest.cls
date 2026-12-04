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

    @IsTest
    static void testStatusTransitionsChargeAndCaseReparenting() {
        Case case1 = [
            SELECT Id, AccountId, ContactId, AssetId, Service_Center__c, Product_Category__c
            FROM Case
            LIMIT 1
        ];
        Case case2 = TestDataFactory.createCase(
            case1.AccountId,
            case1.ContactId,
            case1.AssetId,
            case1.Service_Center__c,
            case1.Product_Category__c,
            true
        );
        Technician__c techA = [SELECT Id FROM Technician__c WHERE Employee_ID__c = 'EMP-A1' LIMIT 1];

        Service_Visit__c visit = TestDataFactory.createServiceVisit(
            case1.Id,
            techA.Id,
            Datetime.now().addDays(1),
            'Cancelled',
            true
        );
        Case c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(0, c1Check.Total_Visits__c, 'Initial Cancelled visit should not count.');
        System.assertEquals(0, c1Check.Total_Service_Charge__c, 'Initial Cancelled visit should have 0 charge.');

        Test.startTest();
        // 1. Cancelled -> Scheduled
        visit.Status__c = 'Scheduled';
        update visit;
        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(1, c1Check.Total_Visits__c, 'Cancelled -> Scheduled should increment Total_Visits__c.');
        System.assertEquals(0, c1Check.Total_Service_Charge__c, 'Scheduled visit should not add service charge.');

        // 2. Scheduled -> Completed
        visit.Status__c = 'Completed';
        update visit;
        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(1, c1Check.Total_Visits__c, 'Completed visit should count in Total_Visits__c.');
        System.assertEquals(588.82, c1Check.Total_Service_Charge__c, 'Scheduled -> Completed should add 588.82.');

        // 3. Completed -> In Progress
        visit.Status__c = 'In Progress';
        update visit;
        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(1, c1Check.Total_Visits__c, 'In Progress visit remains counted in Total_Visits__c.');
        System.assertEquals(0, c1Check.Total_Service_Charge__c, 'Completed -> In Progress must remove charge from Case total.');

        // 4. In Progress -> Cancelled
        visit.Status__c = 'Cancelled';
        update visit;
        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(0, c1Check.Total_Visits__c, 'In Progress -> Cancelled must drop Total_Visits__c to 0.');
        System.assertEquals(0, c1Check.Total_Service_Charge__c, 'Cancelled visit must have 0 total charge.');

        // 5. Cancelled -> Completed
        visit.Status__c = 'Completed';
        update visit;
        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(1, c1Check.Total_Visits__c, 'Cancelled -> Completed must increment Total_Visits__c.');
        System.assertEquals(588.82, c1Check.Total_Service_Charge__c, 'Cancelled -> Completed must compute and sum charge.');

        // 6. Service_Charge__c change while Completed
        visit.Service_Charge__c = 1000.00;
        update visit;
        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        System.assertEquals(1000.00, c1Check.Total_Service_Charge__c, 'Service_Charge__c change must refresh Case total.');

        // 7. Case__c reparenting
        visit.Case__c = case2.Id;
        update visit;
        Test.stopTest();

        c1Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case1.Id];
        Case c2Check = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :case2.Id];
        System.assertEquals(0, c1Check.Total_Visits__c, 'Old Case Total_Visits__c should reset to 0 after reparent.');
        System.assertEquals(0, c1Check.Total_Service_Charge__c, 'Old Case Total_Service_Charge__c should reset to 0.');
        System.assertEquals(1, c2Check.Total_Visits__c, 'New Case Total_Visits__c should become 1 after reparent.');
        System.assertEquals(1000.00, c2Check.Total_Service_Charge__c, 'New Case Total_Service_Charge__c should become 1000.00.');
    }
}
