# VoltCare 360 — Salesforce Service, Technician Workload & Spare Parts Management

VoltCare 360 is a Salesforce DX project (`sourceApiVersion` `62.0`) implementing regional service centers, technician skill and workload management, spare parts inventory tracking, automated OOP service charge calculation, and a Lightning Web Component workload board.

---

## Project Architecture

### Data Model
- **Standard Object Extensions**:
  - `Account`: `AMC_Active__c`
  - `Asset`: `Purchase_Date__c`, `Warranty_End_Date__c`, `Product_Category__c`, `Under_Warranty__c` (Formula)
  - `Case`: `Service_Center__c`, `Product_Category__c`, `Resolution_Notes__c`, `Billable__c`, `Preferred_Visit_Date__c`, `Goodwill_Amount__c`, `Goodwill_Approved__c`, `Total_Visits__c`, `Total_Service_Charge__c`, `Case_Age_Days__c` (Formula)
- **Custom Objects**:
  - `Service_Center__c` (with dependent `Country__c` -> `State__c` picklists and `Technician_Count__c` roll-up)
  - `Technician__c` (Master-Detail to `Service_Center__c`, `Skills__c` using `Product_Category` Global Value Set)
  - `Spare_Part__c` (`Part_Code__c` External ID, stock & reorder tracking)
  - `Service_Visit__c` (`SV-{00000}`, Restrict lookup to `Case`, Available-only lookup filter on `Technician__c`, `Parts_Cost__c` roll-up)
  - `Part_Usage__c` (`PU-{00000}`, junction Master-Detail between `Service_Visit__c` and `Spare_Part__c`)
  - `Customer_Feedback__c` (`CF-{00000}`, post-service ratings linked to `Case`)
- **Custom Metadata & Security**:
  - `Service_Rate__mdt` (`Default`: Visit Fee `499`, GST `18%`, AMC Discount `20%`)
  - `Trigger_Setting__mdt` (`PartUsageTrigger`, `ServiceVisitTrigger`, both active)
  - Custom Permission `Bypass_Validation`
  - Permission Sets: `VoltCare_Admin` (includes `Bypass_Validation`), `VoltCare_Technician` (no `Bypass_Validation`)
  - Validation Rules: `VR_01_Resolution_Notes_Required`, `VR_02_Future_Scheduled_Date`, `VR_03_Technician_Center_Match`, `VR_04_Contact_Mobile_Format`, `VR_05_Goodwill_Validation`
  - Lightning App & Tabs: `VoltCare_360` app and tabs for `Service_Center__c`, `Technician__c`, `Service_Visit__c`, `Spare_Part__c`

### Apex, Automation & LWC
- **OOP Charge Calculator**: `IServiceChargeCalculator`, `ServiceChargeCalculator`, `WarrantyChargeCalculator`, `AmcChargeCalculator`, `StandardChargeCalculator`, `ServiceChargeCalculatorFactory`
- **Triggers & Handlers**: `PartUsageTrigger` / `PartUsageTriggerHandler`, `ServiceVisitTrigger` / `ServiceVisitTriggerHandler`
- **Invocable Assignment & Flow**: `TechnicianAssignmentService.assign(List<Id> visitIds)` invoked automatically on `Service_Visit__c` create via active Flow `Assign_Technician_On_Visit_Create` (with non-failing fault path)
- **LWC & Record Page**: `technicianWorkloadBoard` placed on `Service_Center_Record_Page` (set as org default for `Service_Center__c`) backed by `TechnicianWorkloadController`
- **Tests**: `TestDataFactory`, `ServiceChargeCalculatorTest`, `PartUsageTriggerTest`, `ServiceVisitTriggerTest`, `TechnicianAssignmentTest`, `TechnicianWorkloadControllerTest`, `VoltCarePermissionsTest`, and LWC Jest tests (`technicianWorkloadBoard.test.js`)

---

## Deployment Commands

Authenticate your target org (if not already connected):

```powershell
sf org login web --alias VoltCareDev --set-default --browser chrome
```

Deploy all metadata (or deploy phase by phase):

```powershell
# Full project deploy
sf project deploy start --source-dir force-app/main/default --wait 10
```

Phased deployment commands:

```powershell
# Phase A: Schema, Custom Metadata, Validation Rules, Tabs, App, Permission Sets
sf project deploy start `
  --source-dir force-app/main/default/globalValueSets `
  --source-dir force-app/main/default/objects `
  --source-dir force-app/main/default/customMetadata `
  --source-dir force-app/main/default/customPermissions `
  --source-dir force-app/main/default/tabs `
  --source-dir force-app/main/default/applications `
  --source-dir force-app/main/default/permissionsets `
  --wait 10

# Phase B: Apex Classes & Triggers
sf project deploy start `
  --source-dir force-app/main/default/classes `
  --source-dir force-app/main/default/triggers `
  --source-dir force-app/main/default/permissionsets `
  --wait 10

# Phase C: Lightning Web Component, Flow, Record Page & Layouts
sf project deploy start `
  --source-dir force-app/main/default/lwc `
  --source-dir force-app/main/default/flows `
  --source-dir force-app/main/default/flexipages `
  --source-dir force-app/main/default/layouts `
  --source-dir force-app/main/default/objects/Service_Center__c/Service_Center__c.object-meta.xml `
  --wait 10
```

Deploy only page layouts (`Case`, `Asset`, `Account` `"VoltCare"` sections + all 6 custom object layouts):

```powershell
sf project deploy start --source-dir force-app/main/default/layouts --wait 10
```

---

## Verification

### Automated Flow & Record Page Status (Deployed)
- **Auto-Assignment Flow (`Assign_Technician_On_Visit_Create`):** Deployed as `Active` (`RecordAfterSave` on `Service_Visit__c` create where `Technician__c` is null and `Status__c = 'Scheduled'`). Verified via Anonymous Apex with throwaway `FlowTest` records confirming `Technician__c` is populated automatically on insert without failing saves on fault.
- **Lightning Record Page (`Service_Center_Record_Page`):** Deployed with `technicianWorkloadBoard` and activated as the org default `View` override on `Service_Center__c`.

### Smoke Test (`scripts/apex/smokeTest.apex`)
Run the end-to-end Anonymous Apex smoke test (requires `VoltCare_Admin` assigned to the executing user):

```powershell
sf apex run --file scripts/apex/smokeTest.apex --target-org VoltCareDev
```

Expected debug line in output:

```text
SMOKE TEST PASSED. Service charge = 2948.82
```

To delete the smoke test records afterwards:

```powershell
sf apex run --file scripts/apex/cleanup.apex --target-org VoltCareDev
```

### Technician User Provisioning (`scripts/apex/createTechUser.apex`)
Assign `VoltCare_Admin` to the deploying admin user (`sf org assign permset --name VoltCare_Admin --target-org VoltCareDev`), and create a non-admin `Standard User` technician assigned only `VoltCare_Technician` (requires an available `Salesforce` license in the org):

```powershell
sf apex run --file scripts/apex/createTechUser.apex --target-org VoltCareDev
```

*(Note: Developer Edition orgs include 2 `Salesforce` licenses. In `VoltCareDev`, `78945@alts.com` holds `VoltCare_Admin` and `ck3022593@gmail.com` is the active `Standard User` with `VoltCare_Technician` assigned and no `VoltCare_Admin`.)*

### Apex Tests & Code Coverage
Run the VoltCare 360 Apex test suite with code coverage:

```powershell
sf apex run test `
  --class-names ServiceChargeCalculatorTest `
  --class-names PartUsageTriggerTest `
  --class-names ServiceVisitTriggerTest `
  --class-names TechnicianAssignmentTest `
  --class-names TechnicianWorkloadControllerTest `
  --class-names VoltCarePermissionsTest `
  --code-coverage --result-format human --wait 20
```

Run all local tests in the org:

```powershell
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20
```

### LWC Unit Tests & ESLint
Install Node dev dependencies once (`node_modules` is excluded via `.gitignore`):

```powershell
npm install
```

Run ESLint (`@salesforce/eslint-config-lwc`) and LWC Jest tests:

```powershell
npm run lint
npm run test:unit
```

---

## Manual Setup

Only the following two org-level settings remain manual because Salesforce Metadata API (`CurrencySettings` and `AddressSettings`) cannot deploy single-currency corporate locale (`INR`) or run the initial State/Country Picklist data-scan activation wizard:

1. **Single-Currency INR (`₹`)**:
   - Navigate to **Setup > Company Information > Edit**.
   - Set **Currency Locale** to **English (India) - INR** and ensure **Activate Multiple Currencies** remains unchecked (`CurrencySettings` only controls Multi-Currency enablement).
2. **State and Country/Territory Picklists**:
   - Navigate to **Setup > State and Country/Territory Picklists**.
   - Run the scan/conversion wizard, configure **India** (`Telangana`, `Karnataka`, `Tamil Nadu`) and **United States** (`California`, `Texas`), and enable the picklists for standard Address fields (such as `Contact.MailingCountry`, validated by `VR_04_Contact_Mobile_Format`).
   - *(Note: `Service_Center__c.Country__c` and `Service_Center__c.State__c` are already deployed as dependent custom picklists in this project.)*
