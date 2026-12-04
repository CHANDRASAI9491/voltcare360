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

### Apex & LWC
- **OOP Charge Calculator**: `IServiceChargeCalculator`, `ServiceChargeCalculator`, `WarrantyChargeCalculator`, `AmcChargeCalculator`, `StandardChargeCalculator`, `ServiceChargeCalculatorFactory`
- **Triggers & Handlers**: `PartUsageTrigger` / `PartUsageTriggerHandler`, `ServiceVisitTrigger` / `ServiceVisitTriggerHandler`
- **Invocable Assignment**: `TechnicianAssignmentService.assign(List<Id> visitIds)`
- **LWC**: `technicianWorkloadBoard` (`Service_Center__c` record page) backed by `TechnicianWorkloadController`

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

# Phase C: Lightning Web Component
sf project deploy start --source-dir force-app/main/default/lwc --wait 10
```

---

## Test Commands

Run the VoltCare 360 Apex test suite with code coverage:

```powershell
sf apex run test `
  --class-names ServiceChargeCalculatorTest `
  --class-names PartUsageTriggerTest `
  --class-names ServiceVisitTriggerTest `
  --class-names TechnicianAssignmentTest `
  --class-names TechnicianWorkloadControllerTest `
  --code-coverage --result-format human --wait 20
```

Run all local tests in the org:

```powershell
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20
```

---

## Manual Setup

The following org-level configurations and declarative automations are not included as deployable metadata and should be configured directly in Salesforce Setup:

1. **Single-Currency INR (`₹`)**:
   - Navigate to **Setup > Company Information > Edit**.
   - Set **Currency Locale** to **English (India) - INR** and ensure **Activate Multiple Currencies** remains unchecked.
2. **State and Country/Territory Picklists**:
   - Navigate to **Setup > State and Country/Territory Picklists**.
   - Configure and activate **India** (`Telangana`, `Karnataka`, `Tamil Nadu`) and **United States** (`California`, `Texas`) for standard Address fields (such as `Contact.MailingCountry`, which is validated by `VR_04_Contact_Mobile_Format`).
   - *(Note: `Service_Center__c.Country__c` and `Service_Center__c.State__c` are deployed as dependent custom picklists in this project.)*
3. **Assign Permission Sets**:
   - Navigate to **Setup > Permission Sets**.
   - Assign **`VoltCare_Admin`** to Service Center Managers and Administrators.
   - Assign **`VoltCare_Technician`** to Field Technicians.
4. **Flows (calling `TechnicianAssignmentService.assign`)**:
   - Open **Setup > Flows > New Flow > Record-Triggered Flow**.
   - Object: **`Service_Visit__c`**, Trigger: **A record is created**, Condition: `Technician__c Is Null True`, Optimize for: **Actions and Related Records**.
   - Add an **Action** element searching for **`Assign Technician to Service Visits`** (`TechnicianAssignmentService`) and pass `{!$Record.Id}` into `visitIds`. Activate the Flow.
   - *(Optional)* Create a Record-Triggered Flow on `Case` to automatically create an initial `Service_Visit__c` using `Preferred_Visit_Date__c`.
5. **Approval Process (Goodwill)**:
   - Navigate to **Setup > Approval Processes** and select **`Case`**.
   - Entry Criteria: `Goodwill_Amount__c > 0` AND `Goodwill_Approved__c = False`.
   - Set Approver to the **Service Center Manager** (or Manager hierarchy).
   - **Final Approval Action**: Field Update setting `Case.Goodwill_Approved__c = True`.
   - **Final Rejection Action**: Field Update setting `Case.Goodwill_Approved__c = False`. Activate the process.
6. **Queues**:
   - Navigate to **Setup > Queues** and create regional/escalation queues (e.g., `VoltCare_India_South`, `VoltCare_US_West`, `VoltCare_Escalations`) with **Case** as a Supported Object.
7. **Case Assignment & Escalation Rules**:
   - **Setup > Case Assignment Rules**: Route new Cases to the appropriate Service Center queue based on `Service_Center__c` or `Product_Category__c`.
   - **Setup > Case Escalation Rules**: Escalate Cases remaining open beyond target SLA hours to `VoltCare_Escalations` or the Service Center Manager.
8. **Reports & Dashboards**:
   - Build Reports in the **Reports** tab for:
     - Open Service Visits by Technician
     - Low-Stock Spare Parts (`Stock_Quantity__c <= Reorder_Level__c`)
     - Completed Service Revenue (`Total_Service_Charge__c`) by Service Center
     - Customer Feedback (`Customer_Feedback__c`) Average Rating
   - Combine these into a **VoltCare 360 Operations** Dashboard.
9. **Add LWC to the `Service_Center__c` Record Page**:
   - Open any **Service Center** record in the **VoltCare 360** Lightning App.
   - Click the **Gear icon > Edit Page** to open Lightning App Builder.
   - Drag **`Technician Workload Board`** (under **Custom** components) onto the record page canvas.
   - Click **Save** and **Activate** (assign as Org Default or for the **VoltCare 360** app).
