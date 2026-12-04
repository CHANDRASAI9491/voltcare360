String ts = String.valueOf(System.currentTimeMillis());
Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];

User techUser = new User(
    FirstName = 'VoltCare',
    LastName = 'Technician',
    Alias = 'vtec' + ts.right(4),
    Email = 'tech.' + ts + '@voltcare.test',
    Username = 'tech.' + ts + '@voltcare.test',
    ProfileId = standardProfile.Id,
    IsActive = true,
    TimeZoneSidKey = 'Asia/Kolkata',
    LocaleSidKey = 'en_IN',
    EmailEncodingKey = 'UTF-8',
    LanguageLocaleKey = 'en_US'
);
insert techUser;

PermissionSet techPermSet = [
    SELECT Id
    FROM PermissionSet
    WHERE Name = 'VoltCare_Technician'
    LIMIT 1
];
insert new PermissionSetAssignment(
    AssigneeId = techUser.Id,
    PermissionSetId = techPermSet.Id
);

System.debug('CREATED TECH USER: ' + techUser.Username + ' (Id: ' + techUser.Id + ')');
