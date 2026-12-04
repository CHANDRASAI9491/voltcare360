@IsTest
private class TechnicianWorkloadControllerTest {
    @TestSetup
    static void setupData() {
        User techUser1 = TestDataFactory.createUserWithPermissionSet('wlusr1', 'Standard User', 'VoltCare_Technician');
        User techUser2 = TestDataFactory.createUserWithPermissionSet('wlusr2', 'Standard User', 'VoltCare_Technician');

        Service_Center__c center = TestDataFactory.createServiceCenter(
            'Pune Center',
            'India',
            'Karnataka',
            UserInfo.getUserId(),
            true
        );

        Technician__c tech1 = TestDataFactory.createTechnician(
            'Amit Shah',
            center.Id,
            'EMP-101',
            'AC;Washing Machine',
            'Available',
            techUser1.Id,
            true
        );
        TestDataFactory.createTechnician(
            'Neha Verma',
            center.Id,
            'EMP-102',
            'AC',
            'Available',
            techUser2.Id,
            true
        );
        TestDataFactory.createTechnician(
            'Suresh Nair',
            center.Id,
            'EMP-103',
            'Refrigerator',
            'On Leave',
            null,
            true
        );

        Account acc = TestDataFactory.createAccount('Pune Customer', false, true);
        Contact con = TestDataFactory.createContact('Desai', acc.Id, 'India', '9822012345', true);
        Asset ast = TestDataFactory.createAsset('Inverter AC', acc.Id, 'AC', Date.today().addDays(-10), true);
        Case c = TestDataFactory.createCase(acc.Id, con.Id, ast.Id, center.Id, 'AC', true);

        TestDataFactory.createServiceVisit(c.Id, tech1.Id, Datetime.now().addDays(1), 'Scheduled', true);
    }

    @IsTest
    static void testGetWorkloadAndReassignAsAdmin() {
        User adminUser = TestDataFactory.createUserWithPermissionSet('wladm', 'System Administrator', 'VoltCare_Admin');
        Service_Center__c center = [SELECT Id FROM Service_Center__c LIMIT 1];
        Service_Visit__c visit = [SELECT Id, Technician__c FROM Service_Visit__c LIMIT 1];
        Technician__c targetTech = [SELECT Id, User__c FROM Technician__c WHERE Employee_ID__c = 'EMP-102' LIMIT 1];

        System.runAs(adminUser) {
            Test.startTest();
            List<TechnicianWorkloadController.TechnicianWorkloadWrapper> emptyList =
                TechnicianWorkloadController.getWorkload(null);
            System.assertEquals(0, emptyList.size(), 'Null centerId should return empty list.');

            List<TechnicianWorkloadController.TechnicianWorkloadWrapper> workload =
                TechnicianWorkloadController.getWorkload(center.Id);
            System.assertEquals(3, workload.size(), 'Expected 3 technicians in workload board.');

            TechnicianWorkloadController.reassignVisit(visit.Id, targetTech.Id);
            Test.stopTest();

            Service_Visit__c updated = [SELECT Technician__c, OwnerId FROM Service_Visit__c WHERE Id = :visit.Id];
            System.assertEquals(targetTech.Id, updated.Technician__c, 'Visit should be reassigned to Neha.');
            System.assertEquals(targetTech.User__c, updated.OwnerId, 'OwnerId should update to target technician user.');
        }
    }

    @IsTest
    static void testNegativeReassignAndTechnicianRunAs() {
        User adminUser = TestDataFactory.createUserWithPermissionSet('wladm2', 'System Administrator', 'VoltCare_Admin');
        User techUser = TestDataFactory.createUserWithPermissionSet('wltec', 'Standard User', 'VoltCare_Technician');
        Service_Center__c center = [SELECT Id FROM Service_Center__c LIMIT 1];
        Service_Visit__c visit = [SELECT Id FROM Service_Visit__c LIMIT 1];
        Technician__c onLeaveTech = [SELECT Id FROM Technician__c WHERE Employee_ID__c = 'EMP-103' LIMIT 1];

        Service_Center__c emptyCenter = TestDataFactory.createServiceCenter(
            'Empty Hub',
            'India',
            'Telangana',
            UserInfo.getUserId(),
            true
        );
        Service_Center__c otherCenter = TestDataFactory.createServiceCenter(
            'Other Hub',
            'India',
            'Tamil Nadu',
            UserInfo.getUserId(),
            true
        );
        Technician__c otherCenterTech = TestDataFactory.createTechnician(
            'Cross Center Tech',
            otherCenter.Id,
            'EMP-999',
            'AC',
            'Available',
            null,
            true
        );

        System.runAs(adminUser) {
            System.assertEquals(
                0,
                TechnicianWorkloadController.getWorkload(emptyCenter.Id).size(),
                'Empty center should return 0 technicians.'
            );

            try {
                TechnicianWorkloadController.reassignVisit(null, onLeaveTech.Id);
                System.assert(false, 'Expected exception when visitId is null.');
            } catch (AuraHandledException ex) {
                System.assert(ex.getMessage().contains('required'), 'Unexpected message: ' + ex.getMessage());
            }

            try {
                TechnicianWorkloadController.reassignVisit(visit.Id, onLeaveTech.Id);
                System.assert(false, 'Expected exception when target technician is On Leave.');
            } catch (AuraHandledException ex) {
                System.assert(ex.getMessage().contains('Available'), 'Unexpected status message: ' + ex.getMessage());
            }

            try {
                TechnicianWorkloadController.reassignVisit(visit.Id, otherCenterTech.Id);
                System.assert(false, 'Expected VR_03 error wrapped in AuraHandledException.');
            } catch (AuraHandledException ex) {
                System.assert(ex.getMessage().contains('Case Service Center'), 'Unexpected VR_03 message: ' + ex.getMessage());
            }

            try {
                TechnicianWorkloadController.reassignVisit(center.Id, otherCenterTech.Id);
                System.assert(false, 'Expected visit not found exception.');
            } catch (AuraHandledException ex) {
                System.assert(ex.getMessage().contains('not found'), 'Unexpected missing visit message: ' + ex.getMessage());
            }

            try {
                TechnicianWorkloadController.reassignVisit(visit.Id, center.Id);
                System.assert(false, 'Expected technician not found exception.');
            } catch (AuraHandledException ex) {
                System.assert(ex.getMessage().contains('not found'), 'Unexpected missing tech message: ' + ex.getMessage());
            }
        }

        System.runAs(techUser) {
            List<TechnicianWorkloadController.TechnicianWorkloadWrapper> workload =
                TechnicianWorkloadController.getWorkload(center.Id);
            System.assertEquals(3, workload.size(), 'Technician should have read access to workload board.');
        }
    }
}
