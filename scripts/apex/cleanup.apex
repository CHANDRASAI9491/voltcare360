delete [SELECT Id FROM Service_Visit__c WHERE Case__r.Subject = 'Smoke Test AC not cooling'];
delete [SELECT Id FROM Case WHERE Subject = 'Smoke Test AC not cooling'];
delete [SELECT Id FROM Asset WHERE Name = 'Smoke Test AC'];
delete [SELECT Id FROM Contact WHERE LastName = 'SmokeTest'];
delete [SELECT Id FROM Account WHERE Name = 'Smoke Test Account'];
delete [SELECT Id FROM Service_Center__c WHERE Name = 'Smoke Test Center'];
delete [SELECT Id FROM Spare_Part__c WHERE Part_Code__c LIKE 'SMOKE-%'];
