trigger ServiceVisitTrigger on Service_Visit__c (
    before update,
    after insert,
    after update,
    after delete,
    after undelete
) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        ServiceVisitTriggerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isAfter) {
        ServiceVisitTriggerHandler.handleAfterChange(Trigger.new, Trigger.old, Trigger.oldMap);
    }
}
