@IsTest
private class ServiceChargeCalculatorTest {
    @TestSetup
    static void setupData() {
        Service_Center__c center = TestDataFactory.createServiceCenter(
            'Hyderabad Hub',
            'India',
            'Telangana',
            UserInfo.getUserId(),
            true
        );

        Account standardAcc = TestDataFactory.createAccount('Standard Customer', false, true);
        Account amcAcc = TestDataFactory.createAccount('AMC Customer', true, true);

        Contact con = TestDataFactory.createContact('Sharma', standardAcc.Id, 'India', '9876543210', true);

        Asset warrantyAsset = TestDataFactory.createAsset(
            'AC Warranty Unit',
            amcAcc.Id,
            'AC',
            Date.today().addDays(60),
            true
        );
        Asset expiredAssetAmc = TestDataFactory.createAsset(
            'Washer Expired Unit',
            amcAcc.Id,
            'Washing Machine',
            Date.today().addDays(-10),
            true
        );
        Asset expiredAssetStd = TestDataFactory.createAsset(
            'Fridge Expired Unit',
            standardAcc.Id,
            'Refrigerator',
            Date.today().addDays(-30),
            true
        );

        List<Case> cases = new List<Case>{
            TestDataFactory.createCase(amcAcc.Id, con.Id, warrantyAsset.Id, center.Id, 'AC', false),
            TestDataFactory.createCase(amcAcc.Id, con.Id, expiredAssetAmc.Id, center.Id, 'Washing Machine', false),
            TestDataFactory.createCase(standardAcc.Id, con.Id, expiredAssetStd.Id, center.Id, 'Refrigerator', false)
        };
        insert cases;
    }

    @IsTest
    static void testWarrantyPriorityReturnsZero() {
        Case warrantyCase = [
            SELECT Id, Asset.Under_Warranty__c, Account.AMC_Active__c, Goodwill_Approved__c, Goodwill_Amount__c
            FROM Case
            WHERE Product_Category__c = 'AC'
            LIMIT 1
        ];
        Service_Visit__c visit = TestDataFactory.createServiceVisit(warrantyCase.Id, null, null, 'Scheduled', true);

        Test.startTest();
        IServiceChargeCalculator calc = ServiceChargeCalculatorFactory.getCalculator(
            warrantyCase,
            warrantyCase.Account
        );
        Decimal charge = calc.calculate(visit, warrantyCase);
        Test.stopTest();

        System.assert(calc instanceof WarrantyChargeCalculator, 'Expected WarrantyChargeCalculator.');
        System.assertEquals(0.00, charge, 'Under-warranty service visit should be free.');
    }

    @IsTest
    static void testAmcCalculatorAppliesDiscountAndGstWithoutVisitFee() {
        Case amcCase = [
            SELECT Id, Asset.Under_Warranty__c, Account.AMC_Active__c, Goodwill_Approved__c, Goodwill_Amount__c
            FROM Case
            WHERE Product_Category__c = 'Washing Machine'
            LIMIT 1
        ];
        Service_Visit__c visit = TestDataFactory.createServiceVisit(amcCase.Id, null, null, 'Scheduled', true);
        Spare_Part__c part = TestDataFactory.createSparePart('Drum Belt', 'DB-100', 'Washing Machine', 1000, 10, true);
        TestDataFactory.createPartUsage(visit.Id, part.Id, 1, null, true);

        visit = [SELECT Id, Parts_Cost__c FROM Service_Visit__c WHERE Id = :visit.Id];

        Test.startTest();
        IServiceChargeCalculator calc = ServiceChargeCalculatorFactory.getCalculator(amcCase, amcCase.Account);
        Decimal charge = calc.calculate(visit, amcCase);
        Test.stopTest();

        // Parts 1000 - 20% AMC discount = 800; + 18% GST = 944.00
        System.assert(calc instanceof AmcChargeCalculator, 'Expected AmcChargeCalculator.');
        System.assertEquals(944.00, charge, 'AMC charge should be discounted parts plus GST with no visit fee.');

        // Zero parts cost on AMC visit -> 0.00
        Service_Visit__c zeroVisit = new Service_Visit__c();
        System.assertEquals(0.00, calc.calculate(zeroVisit, amcCase), 'Zero parts cost AMC visit should be 0.');

        // Null rateConfig fallback defaults (499 / 18 / 20)
        IServiceChargeCalculator nullStd = new StandardChargeCalculator(null);
        System.assertEquals(588.82, nullStd.calculate(zeroVisit, amcCase), 'Null rate Standard should default to 499 + 18% GST.');
        IServiceChargeCalculator nullAmc = new AmcChargeCalculator(null);
        System.assertEquals(944.00, nullAmc.calculate(visit, amcCase), 'Null rate AMC should default to 20% discount + 18% GST.');
    }

    @IsTest
    static void testStandardCalculatorWithAndWithoutGoodwill() {
        Case stdCase = [
            SELECT Id, Asset.Under_Warranty__c, Account.AMC_Active__c, Goodwill_Approved__c, Goodwill_Amount__c
            FROM Case
            WHERE Product_Category__c = 'Refrigerator'
            LIMIT 1
        ];
        Service_Visit__c visit = TestDataFactory.createServiceVisit(stdCase.Id, null, null, 'Scheduled', true);
        Spare_Part__c part = TestDataFactory.createSparePart('Thermostat', 'TH-200', 'Refrigerator', 501, 10, true);
        TestDataFactory.createPartUsage(visit.Id, part.Id, 1, null, true);
        visit = [SELECT Id, Parts_Cost__c FROM Service_Visit__c WHERE Id = :visit.Id];

        // (499 + 501) * 1.18 = 1180.00
        IServiceChargeCalculator calc = ServiceChargeCalculatorFactory.getCalculator(stdCase, stdCase.Account);
        System.assert(calc instanceof StandardChargeCalculator, 'Expected StandardChargeCalculator.');
        System.assertEquals(1180.00, calc.calculate(visit, stdCase), 'Standard charge mismatch.');

        // Unapproved goodwill must not be deducted
        stdCase.Goodwill_Amount__c = 500;
        stdCase.Goodwill_Approved__c = false;
        System.assertEquals(1180.00, calc.calculate(visit, stdCase), 'Unapproved goodwill should not reduce charge.');

        // Approved goodwill reduces charge
        stdCase.Goodwill_Approved__c = true;
        System.assertEquals(680.00, calc.calculate(visit, stdCase), 'Approved goodwill should reduce charge.');

        // Goodwill exceeding total floors at 0
        stdCase.Goodwill_Amount__c = 5000;
        System.assertEquals(0.00, calc.calculate(visit, stdCase), 'Final charge should floor at 0.');
    }

    @IsTest
    static void testValidationRulesNegativeAndBypass() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Standard Customer' LIMIT 1];
        Case stdCase = [SELECT Id FROM Case WHERE Product_Category__c = 'Refrigerator' LIMIT 1];
        Case warrantyCase = [SELECT Id FROM Case WHERE Product_Category__c = 'AC' LIMIT 1];

        User nonBypassUser = TestDataFactory.createUserWithPermissionSet('nbusr', 'System Administrator', null);
        System.runAs(nonBypassUser) {
            // VR_01_Resolution_Notes_Required
            stdCase.Status = 'Closed';
            try {
                update stdCase;
                System.assert(false, 'Expected VR_01_Resolution_Notes_Required to block Case close without notes.');
            } catch (DmlException ex) {
                System.assert(ex.getMessage().contains('Resolution Notes'), 'Unexpected VR_01 error: ' + ex.getMessage());
            }

            // VR_04_Contact_Mobile_Format (India & US invalid)
            Contact invalidIndia = TestDataFactory.createContact('BadIN', acc.Id, 'India', '1234567890', false);
            try {
                insert invalidIndia;
                System.assert(false, 'Expected VR_04 to reject Indian mobile not starting with 6-9.');
            } catch (DmlException ex) {
                System.assert(ex.getMessage().contains('valid 10-digit mobile'), 'Unexpected VR_04 error: ' + ex.getMessage());
            }

            Contact validUs = TestDataFactory.createContact('GoodUS', acc.Id, 'United States', '4155551234', true);
            System.assertNotEquals(null, validUs.Id, 'Valid US mobile should succeed.');

            // VR_05_Goodwill_Validation (exceeds 20000 and warranty check)
            stdCase.Status = 'New';
            stdCase.Goodwill_Amount__c = 25000;
            try {
                update stdCase;
                System.assert(false, 'Expected VR_05 to reject Goodwill > 20,000.');
            } catch (DmlException ex) {
                System.assert(ex.getMessage().contains('20,000'), 'Unexpected VR_05 error: ' + ex.getMessage());
            }

            warrantyCase.Goodwill_Amount__c = 1000;
            try {
                update warrantyCase;
                System.assert(false, 'Expected VR_05 to reject Goodwill on under-warranty Asset.');
            } catch (DmlException ex) {
                System.assert(ex.getMessage().contains('under warranty'), 'Unexpected VR_05 warranty error: ' + ex.getMessage());
            }
        }

        // Bypass_Validation permission allows admin bypass
        User adminUser = TestDataFactory.createUserWithPermissionSet('vcadm', 'System Administrator', 'VoltCare_Admin');
        System.runAs(adminUser) {
            stdCase.Status = 'Closed';
            stdCase.Goodwill_Amount__c = 25000;
            update stdCase;
            Case updated = [SELECT Status, Goodwill_Amount__c FROM Case WHERE Id = :stdCase.Id];
            System.assertEquals('Closed', updated.Status, 'Bypass_Validation should allow closing without notes.');
        }
    }
}
