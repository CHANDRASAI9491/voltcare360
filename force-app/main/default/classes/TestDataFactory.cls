/**
 * Shared test data factory producing VoltCare 360 records that satisfy all validation rules by default.
 */
@IsTest
public class TestDataFactory {
    private static Integer uniqueCounter = 1;

    private static String nextToken() {
        uniqueCounter++;
        return String.valueOf(DateTime.now().getTime()) + String.valueOf(uniqueCounter);
    }

    /**
     * Creates and inserts a User with the specified Profile and Permission Set inside System.runAs
     * to prevent MIXED_DML_OPERATION errors in tests that also create non-setup records.
     *
     * @param aliasPrefix Prefix for user alias/username.
     * @param profileName Standard Salesforce Profile name.
     * @param permissionSetName Optional PermissionSet API name to assign.
     * @return Inserted User record.
     */
    public static User createUserWithPermissionSet(
        String aliasPrefix,
        String profileName,
        String permissionSetName
    ) {
        User createdUser;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Profile prof = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1];
            String token = nextToken();
            String safeAlias = (aliasPrefix + token).left(8);
            createdUser = new User(
                FirstName = aliasPrefix,
                LastName = 'Tester' + uniqueCounter,
                Email = aliasPrefix.toLowerCase() + token + '@voltcare.example.com',
                Username = aliasPrefix.toLowerCase() + token + '@voltcare.example.com',
                Alias = safeAlias,
                TimeZoneSidKey = 'Asia/Kolkata',
                LocaleSidKey = 'en_IN',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                ProfileId = prof.Id
            );
            insert createdUser;

            if (String.isNotBlank(permissionSetName)) {
                PermissionSet ps = [
                    SELECT Id
                    FROM PermissionSet
                    WHERE Name = :permissionSetName
                    LIMIT 1
                ];
                insert new PermissionSetAssignment(
                    AssigneeId = createdUser.Id,
                    PermissionSetId = ps.Id
                );
            }
        }
        return createdUser;
    }

    /**
     * Builds a Service_Center__c record.
     */
    public static Service_Center__c createServiceCenter(
        String name,
        String country,
        String state,
        Id managerId,
        Boolean doInsert
    ) {
        Service_Center__c sc = new Service_Center__c(
            Name = name,
            Country__c = country,
            State__c = state,
            Phone__c = '9876543210',
            Manager__c = managerId,
            Active__c = true
        );
        if (doInsert) {
            insert sc;
        }
        return sc;
    }

    /**
     * Builds a Technician__c record linked to a Service_Center__c.
     */
    public static Technician__c createTechnician(
        String name,
        Id centerId,
        String employeeId,
        String skills,
        String status,
        Id userId,
        Boolean doInsert
    ) {
        Technician__c tech = new Technician__c(
            Name = name,
            Service_Center__c = centerId,
            Employee_ID__c = employeeId,
            Phone__c = '9876543211',
            Email__c = (String.isNotBlank(employeeId) ? employeeId.toLowerCase() : 'tech' + nextToken()) +
                '@voltcare.example.com',
            Skills__c = skills,
            Status__c = status,
            User__c = userId
        );
        if (doInsert) {
            insert tech;
        }
        return tech;
    }

    /**
     * Builds an Account record.
     */
    public static Account createAccount(String name, Boolean amcActive, Boolean doInsert) {
        Account acc = new Account(
            Name = name,
            AMC_Active__c = amcActive
        );
        if (doInsert) {
            insert acc;
        }
        return acc;
    }

    /**
     * Builds a Contact record satisfying VR_04_Contact_Mobile_Format.
     */
    public static Contact createContact(
        String lastName,
        Id accountId,
        String country,
        String mobile,
        Boolean doInsert
    ) {
        Contact con = new Contact(
            LastName = lastName,
            AccountId = accountId,
            MailingCountry = country,
            MobilePhone = mobile
        );
        if (doInsert) {
            insert con;
        }
        return con;
    }

    /**
     * Builds an Asset record.
     */
    public static Asset createAsset(
        String name,
        Id accountId,
        String category,
        Date warrantyEndDate,
        Boolean doInsert
    ) {
        Asset ast = new Asset(
            Name = name,
            AccountId = accountId,
            Product_Category__c = category,
            Purchase_Date__c = Date.today().addYears(-1),
            Warranty_End_Date__c = warrantyEndDate
        );
        if (doInsert) {
            insert ast;
        }
        return ast;
    }

    /**
     * Builds a Case record linked to Account, Contact, Asset, and Service_Center__c.
     */
    public static Case createCase(
        Id accountId,
        Id contactId,
        Id assetId,
        Id centerId,
        String category,
        Boolean doInsert
    ) {
        Case c = new Case(
            Subject = 'Service Request - ' + category,
            Status = 'New',
            Origin = 'Phone',
            AccountId = accountId,
            ContactId = contactId,
            AssetId = assetId,
            Service_Center__c = centerId,
            Product_Category__c = category,
            Preferred_Visit_Date__c = Date.today().addDays(1)
        );
        if (doInsert) {
            insert c;
        }
        return c;
    }

    /**
     * Builds a Spare_Part__c record.
     */
    public static Spare_Part__c createSparePart(
        String name,
        String partCode,
        String category,
        Decimal unitPrice,
        Decimal stockQty,
        Boolean doInsert
    ) {
        Spare_Part__c part = new Spare_Part__c(
            Name = name,
            Part_Code__c = partCode,
            Category__c = category,
            Unit_Price__c = unitPrice,
            Stock_Quantity__c = stockQty,
            Reorder_Level__c = 5
        );
        if (doInsert) {
            insert part;
        }
        return part;
    }

    /**
     * Builds a Service_Visit__c record with a future scheduled date satisfying VR_02_Future_Scheduled_Date.
     */
    public static Service_Visit__c createServiceVisit(
        Id caseId,
        Id techId,
        Datetime scheduledDt,
        String status,
        Boolean doInsert
    ) {
        Service_Visit__c visit = new Service_Visit__c(
            Case__c = caseId,
            Technician__c = techId,
            Scheduled_Date_Time__c = scheduledDt != null ? scheduledDt : Datetime.now().addDays(1),
            Status__c = String.isNotBlank(status) ? status : 'Scheduled'
        );
        if (doInsert) {
            insert visit;
        }
        return visit;
    }

    /**
     * Builds a Part_Usage__c record.
     */
    public static Part_Usage__c createPartUsage(
        Id visitId,
        Id partId,
        Decimal qty,
        Decimal unitPriceAtUse,
        Boolean doInsert
    ) {
        Part_Usage__c pu = new Part_Usage__c(
            Service_Visit__c = visitId,
            Spare_Part__c = partId,
            Quantity__c = qty,
            Unit_Price_at_Use__c = unitPriceAtUse
        );
        if (doInsert) {
            insert pu;
        }
        return pu;
    }
}
