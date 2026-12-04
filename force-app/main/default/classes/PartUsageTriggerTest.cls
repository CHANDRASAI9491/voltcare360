@IsTest
private class PartUsageTriggerTest {
    @TestSetup
    static void setupData() {
        Service_Center__c center = TestDataFactory.createServiceCenter(
            'Bengaluru Center',
            'India',
            'Karnataka',
            UserInfo.getUserId(),
            true
        );
        Technician__c tech = TestDataFactory.createTechnician(
            'Ravi Kumar',
            center.Id,
            'EMP-001',
            'AC',
            'Available',
            UserInfo.getUserId(),
            true
        );
        Account acc = TestDataFactory.createAccount('Bengaluru Home', false, true);
        Contact con = TestDataFactory.createContact('Rao', acc.Id, 'India', '9845012345', true);
        Asset ast = TestDataFactory.createAsset('Split AC', acc.Id, 'AC', Date.today().addDays(-5), true);
        Case c = TestDataFactory.createCase(acc.Id, con.Id, ast.Id, center.Id, 'AC', true);
        TestDataFactory.createServiceVisit(c.Id, tech.Id, Datetime.now().addDays(1), 'Scheduled', true);

        TestDataFactory.createSparePart('Compressor', 'CMP-01', 'AC', 2500, 10, true);
        TestDataFactory.createSparePart('Capacitor', 'CAP-02', 'AC', 350, 500, true);
    }

    @IsTest
    static void testInsertUpdateDeleteUndeleteStockAndPriceDefault() {
        Service_Visit__c visit = [SELECT Id FROM Service_Visit__c LIMIT 1];
        Spare_Part__c comp = [SELECT Id, Unit_Price__c, Stock_Quantity__c FROM Spare_Part__c WHERE Part_Code__c = 'CMP-01'];

        Test.startTest();
        // Insert with blank Unit_Price_at_Use__c -> defaults from Spare_Part__c.Unit_Price__c
        Part_Usage__c pu = TestDataFactory.createPartUsage(visit.Id, comp.Id, 4, null, true);
        pu = [SELECT Id, Unit_Price_at_Use__c, Line_Total__c FROM Part_Usage__c WHERE Id = :pu.Id];
        comp = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :comp.Id];
        System.assertEquals(2500, pu.Unit_Price_at_Use__c, 'Unit price should default from Spare Part.');
        System.assertEquals(10000, pu.Line_Total__c, 'Line Total formula mismatch.');
        System.assertEquals(6, comp.Stock_Quantity__c, 'Stock should decrease from 10 to 6.');

        // Update quantity from 4 -> 7 (delta +3)
        pu.Quantity__c = 7;
        update pu;
        comp = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :comp.Id];
        System.assertEquals(3, comp.Stock_Quantity__c, 'Stock should decrease to 3 after quantity increase.');

        // Update quantity from 7 -> 5 (delta -2)
        pu.Quantity__c = 5;
        update pu;
        comp = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :comp.Id];
        System.assertEquals(5, comp.Stock_Quantity__c, 'Stock should restore by 2 to 5.');

        // Delete restores stock back to 10
        delete pu;
        comp = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :comp.Id];
        System.assertEquals(10, comp.Stock_Quantity__c, 'Stock should restore to 10 on delete.');

        // Undelete deducts stock back to 5
        undelete pu;
        comp = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :comp.Id];
        System.assertEquals(5, comp.Stock_Quantity__c, 'Stock should deduct to 5 on undelete.');
        Test.stopTest();
    }

    @IsTest
    static void testNegativeInsufficientStockInsertAndBatchAndUpdate() {
        Service_Visit__c visit = [SELECT Id FROM Service_Visit__c LIMIT 1];
        Spare_Part__c comp = [SELECT Id, Name, Stock_Quantity__c FROM Spare_Part__c WHERE Part_Code__c = 'CMP-01'];

        // Single insert exceeding stock
        Part_Usage__c overLimit = TestDataFactory.createPartUsage(visit.Id, comp.Id, 11, null, false);
        try {
            insert overLimit;
            System.assert(false, 'Expected insufficient stock error on insert.');
        } catch (DmlException ex) {
            System.assert(
                ex.getMessage().contains('Only 10 units of Compressor in stock'),
                'Unexpected stock error message: ' + ex.getMessage()
            );
        }

        // Batch insert aggregating > available stock (6 + 6 = 12 > 10)
        List<Part_Usage__c> batchOver = new List<Part_Usage__c>{
            TestDataFactory.createPartUsage(visit.Id, comp.Id, 6, null, false),
            TestDataFactory.createPartUsage(visit.Id, comp.Id, 6, null, false)
        };
        try {
            insert batchOver;
            System.assert(false, 'Expected aggregate batch insufficient stock error.');
        } catch (DmlException ex) {
            System.assert(
                ex.getMessage().contains('Only 10 units of Compressor in stock'),
                'Unexpected batch stock error message: ' + ex.getMessage()
            );
        }

        // Valid insert then invalid update exceeding remaining stock
        Part_Usage__c validPu = TestDataFactory.createPartUsage(visit.Id, comp.Id, 4, null, true);
        validPu.Quantity__c = 12; // delta +8 > remaining 6
        try {
            update validPu;
            System.assert(false, 'Expected insufficient stock error on update.');
        } catch (DmlException ex) {
            System.assert(
                ex.getMessage().contains('Only 6 units of Compressor in stock'),
                'Unexpected update stock error message: ' + ex.getMessage()
            );
        }

        // Zero / negative quantity checks
        Part_Usage__c zeroQty = TestDataFactory.createPartUsage(visit.Id, comp.Id, 0, null, false);
        try {
            insert zeroQty;
            System.assert(false, 'Expected quantity > 0 error on insert.');
        } catch (DmlException ex) {
            System.assert(ex.getMessage().contains('greater than zero'), 'Unexpected zero qty error: ' + ex.getMessage());
        }

        validPu.Quantity__c = 0;
        try {
            update validPu;
            System.assert(false, 'Expected quantity > 0 error on update.');
        } catch (DmlException ex) {
            System.assert(ex.getMessage().contains('greater than zero'), 'Unexpected zero qty update error: ' + ex.getMessage());
        }
    }

    @IsTest
    static void testBulk200PartUsageRecords() {
        Service_Visit__c visit = [SELECT Id FROM Service_Visit__c LIMIT 1];
        Spare_Part__c cap = [SELECT Id, Stock_Quantity__c FROM Spare_Part__c WHERE Part_Code__c = 'CAP-02'];

        List<Part_Usage__c> usages = new List<Part_Usage__c>();
        for (Integer i = 0; i < 200; i++) {
            usages.add(TestDataFactory.createPartUsage(visit.Id, cap.Id, 2, null, false));
        }

        Test.startTest();
        insert usages;
        cap = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :cap.Id];
        System.assertEquals(100, cap.Stock_Quantity__c, '200 x 2 = 400 units should be deducted from 500.');

        delete usages;
        cap = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :cap.Id];
        System.assertEquals(500, cap.Stock_Quantity__c, 'Deleting 200 records should restore stock to 500.');
        Test.stopTest();
    }

    @IsTest
    static void testTriggerToggleAndRunAsTechnician() {
        Service_Visit__c visit = [SELECT Id FROM Service_Visit__c LIMIT 1];
        Spare_Part__c cap = [SELECT Id, Stock_Quantity__c FROM Spare_Part__c WHERE Part_Code__c = 'CAP-02'];

        // Trigger disabled via toggle override
        PartUsageTriggerHandler.testActiveOverride = false;
        Part_Usage__c skipped = TestDataFactory.createPartUsage(visit.Id, cap.Id, 5, 350, true);
        cap = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :cap.Id];
        System.assertEquals(500, cap.Stock_Quantity__c, 'Disabled trigger must not modify stock.');
        delete skipped;
        PartUsageTriggerHandler.testActiveOverride = null;

        // Run as Technician with VoltCare_Technician permission set
        User techUser = TestDataFactory.createUserWithPermissionSet('vctec', 'Standard User', 'VoltCare_Technician');
        System.runAs(techUser) {
            Part_Usage__c techUsage = TestDataFactory.createPartUsage(visit.Id, cap.Id, 3, null, true);
            System.assertNotEquals(null, techUsage.Id, 'Technician should be able to create Part_Usage__c.');
        }

        cap = [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :cap.Id];
        System.assertEquals(497, cap.Stock_Quantity__c, 'Stock should reflect technician usage.');
    }
}
