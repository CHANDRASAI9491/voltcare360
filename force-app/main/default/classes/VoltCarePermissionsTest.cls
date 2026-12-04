/**
 * Verifies permission boundaries for VoltCare_Technician vs VoltCare_Admin via System.runAs.
 */
@IsTest
private class VoltCarePermissionsTest {
    @IsTest
    static void testTechnicianPermissionsAndNoBypassValidation() {
        User adminUser = TestDataFactory.createUserWithPermissionSet('pmadm', 'System Administrator', 'VoltCare_Admin');
        User techUser = TestDataFactory.createUserWithPermissionSet('pmtec', 'Standard User', 'VoltCare_Technician');

        Service_Center__c center = TestDataFactory.createServiceCenter(
            'Perm Test Center',
            'India',
            'Karnataka',
            adminUser.Id,
            true
        );
        Service_Center__c otherCenter = TestDataFactory.createServiceCenter(
            'Perm Other Center',
            'India',
            'Tamil Nadu',
            adminUser.Id,
            true
        );
        Technician__c tech = TestDataFactory.createTechnician(
            'Field Tech',
            center.Id,
            'EMP-PERM1',
            'AC',
            'Available',
            techUser.Id,
            true
        );
        Technician__c otherTech = TestDataFactory.createTechnician(
            'Other Tech',
            otherCenter.Id,
            'EMP-PERM2',
            'AC',
            'Available',
            null,
            true
        );

        Account acc = TestDataFactory.createAccount('Perm Customer', false, true);
        Contact con = TestDataFactory.createContact('PermCon', acc.Id, 'India', '9876543210', true);
        Asset ast = TestDataFactory.createAsset('Perm AC', acc.Id, 'AC', Date.today().addDays(-15), true);
        Case cs = TestDataFactory.createCase(acc.Id, con.Id, ast.Id, center.Id, 'AC', true);
        Spare_Part__c part = TestDataFactory.createSparePart('Perm Valve', 'PV-01', 'AC', 400, 10, true);
        Service_Visit__c visit = TestDataFactory.createServiceVisit(
            cs.Id,
            tech.Id,
            Datetime.now().addDays(1),
            'Scheduled',
            true
        );

        System.runAs(adminUser) {
            System.assertEquals(
                true,
                FeatureManagement.checkPermission('Bypass_Validation'),
                'VoltCare_Admin must have Bypass_Validation.'
            );
        }

        System.runAs(techUser) {
            Test.startTest();
            System.assertEquals(
                false,
                FeatureManagement.checkPermission('Bypass_Validation'),
                'VoltCare_Technician must NOT have Bypass_Validation.'
            );

            // Technician can read visits with USER_MODE
            List<Service_Visit__c> myVisits = [
                SELECT Id, Status__c, Visit_Notes__c
                FROM Service_Visit__c
                WHERE Technician__c = :tech.Id
                WITH USER_MODE
            ];
            System.assertEquals(1, myVisits.size(), 'Technician must be able to read assigned Service Visit.');

            // Technician can update visit status and notes
            myVisits[0].Status__c = 'In Progress';
            myVisits[0].Visit_Notes__c = 'Diagnosing compressor pressure';
            Database.update(myVisits[0], AccessLevel.USER_MODE);

            Service_Visit__c updatedVisit = [
                SELECT Status__c, Visit_Notes__c
                FROM Service_Visit__c
                WHERE Id = :visit.Id
                WITH USER_MODE
            ];
            System.assertEquals('In Progress', updatedVisit.Status__c, 'Technician must be able to update visit status.');

            // Technician can read Spare_Part__c and create Part_Usage__c
            Spare_Part__c queriedPart = [
                SELECT Id, Stock_Quantity__c
                FROM Spare_Part__c
                WHERE Id = :part.Id
                WITH USER_MODE
            ];
            System.assertEquals(10, queriedPart.Stock_Quantity__c, 'Technician must be able to read Spare Parts.');

            Part_Usage__c usage = TestDataFactory.createPartUsage(visit.Id, part.Id, 2, null, false);
            Database.insert(usage, AccessLevel.USER_MODE);
            System.assertNotEquals(null, usage.Id, 'Technician must be able to create Part_Usage__c.');

            // Technician cannot delete Service_Visit__c or create Spare_Part__c
            System.assertEquals(
                false,
                Schema.sObjectType.Service_Visit__c.isDeletable(),
                'Technician should not have delete permission on Service_Visit__c.'
            );
            System.assertEquals(
                false,
                Schema.sObjectType.Spare_Part__c.isCreateable(),
                'Technician should not have create permission on Spare_Part__c.'
            );

            // Technician cannot create or delete Service_Visit__c
            System.assertEquals(
                false,
                Schema.sObjectType.Service_Visit__c.isCreateable(),
                'Technician should not have create permission on Service_Visit__c.'
            );
            Service_Visit__c unauthorizedVisit = TestDataFactory.createServiceVisit(
                cs.Id,
                tech.Id,
                Datetime.now().addDays(2),
                'Scheduled',
                false
            );
            try {
                Database.insert(unauthorizedVisit, AccessLevel.USER_MODE);
                System.assert(false, 'Expected USER_MODE insert on Service_Visit__c to fail for Technician.');
            } catch (Exception ex) {
                System.assert(
                    ex.getMessage().contains('not allowed'),
                    'Expected access denial on Service_Visit__c insert, got: ' + ex.getMessage()
                );
            }
            System.assertNotEquals(null, otherTech.Id);
            Test.stopTest();
        }
    }
}
