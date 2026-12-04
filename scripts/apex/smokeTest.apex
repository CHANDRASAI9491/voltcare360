String tag = String.valueOf(System.currentTimeMillis());

// Master data
Service_Center__c center = new Service_Center__c(
    Name = 'Smoke Test Center', Country__c = 'India', State__c = 'Telangana',
    Phone__c = '9876543210', Manager__c = UserInfo.getUserId(), Active__c = true);
insert center;

Technician__c tech = new Technician__c(
    Name = 'Smoke Tech', Service_Center__c = center.Id, Employee_ID__c = 'EMP-' + tag,
    Phone__c = '9876543210', Email__c = 'smoke.tech@example.com',
    Skills__c = 'AC', Status__c = 'Available', User__c = UserInfo.getUserId());
insert tech;

Spare_Part__c part = new Spare_Part__c(
    Name = 'Smoke Compressor', Part_Code__c = 'SMOKE-' + tag, Category__c = 'AC',
    Unit_Price__c = 1000, Stock_Quantity__c = 50, Reorder_Level__c = 5);
insert part;

// Customer side (out of warranty, no AMC, so Standard calculator applies)
Account acc = new Account(Name = 'Smoke Test Account', AMC_Active__c = false);
insert acc;
Contact con = new Contact(LastName = 'SmokeTest', AccountId = acc.Id,
    MobilePhone = '9876543210', MailingCountry = 'India');
insert con;
Asset ast = new Asset(Name = 'Smoke Test AC', AccountId = acc.Id, ContactId = con.Id,
    Product_Category__c = 'AC', Purchase_Date__c = Date.today().addDays(-400),
    Warranty_End_Date__c = Date.today().addDays(-30));
insert ast;
Case cs = new Case(Subject = 'Smoke Test AC not cooling', AccountId = acc.Id, ContactId = con.Id,
    AssetId = ast.Id, Status = 'New', Origin = 'Phone', Service_Center__c = center.Id,
    Product_Category__c = 'AC', Billable__c = true);
insert cs;

// Visit + auto-assignment (works with or without the Flow)
Service_Visit__c visit = new Service_Visit__c(Case__c = cs.Id,
    Scheduled_Date_Time__c = Datetime.now().addDays(1), Status__c = 'Scheduled');
insert visit;
Service_Visit__c v = [SELECT Technician__c FROM Service_Visit__c WHERE Id = :visit.Id];
if (v.Technician__c == null) {
    TechnicianAssignmentService.assign(new List<Id>{ visit.Id });
    v = [SELECT Technician__c FROM Service_Visit__c WHERE Id = :visit.Id];
}
System.assertEquals(tech.Id, v.Technician__c, 'Technician auto-assignment failed');

// Part usage: stock decrement + roll-up
insert new Part_Usage__c(Service_Visit__c = visit.Id, Spare_Part__c = part.Id, Quantity__c = 2);
System.assertEquals(48, [SELECT Stock_Quantity__c FROM Spare_Part__c WHERE Id = :part.Id].Stock_Quantity__c, 'Stock not reduced');
System.assertEquals(2000, [SELECT Parts_Cost__c FROM Service_Visit__c WHERE Id = :visit.Id].Parts_Cost__c, 'Parts cost roll-up wrong');

// Negative: insufficient stock must be blocked
Boolean blocked = false;
try {
    insert new Part_Usage__c(Service_Visit__c = visit.Id, Spare_Part__c = part.Id, Quantity__c = 1000);
} catch (DmlException e) {
    blocked = e.getMessage().contains('Only');
    System.debug('Expected error: ' + e.getDmlMessage(0));
}
System.assert(blocked, 'Insufficient stock was not blocked');

// Complete visit: charge + Case totals
visit.Status__c = 'Completed';
update visit;
visit = [SELECT Service_Charge__c FROM Service_Visit__c WHERE Id = :visit.Id];
Case c2 = [SELECT Total_Visits__c, Total_Service_Charge__c FROM Case WHERE Id = :cs.Id];
System.assert(visit.Service_Charge__c > 0, 'Service charge not calculated');
System.assertEquals(1, c2.Total_Visits__c);
System.assertEquals(visit.Service_Charge__c, c2.Total_Service_Charge__c);

System.debug('SMOKE TEST PASSED. Service charge = ' + visit.Service_Charge__c);
