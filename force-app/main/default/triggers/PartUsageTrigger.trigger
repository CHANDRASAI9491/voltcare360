trigger PartUsageTrigger on Part_Usage__c (
    before insert,
    before update,
    after insert,
    after update,
    after delete,
    after undelete
) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            PartUsageTriggerHandler.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            PartUsageTriggerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
        }
    } else if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            PartUsageTriggerHandler.handleAfterInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            PartUsageTriggerHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            PartUsageTriggerHandler.handleAfterDelete(Trigger.old);
        } else if (Trigger.isUndelete) {
            PartUsageTriggerHandler.handleAfterUndelete(Trigger.new);
        }
    }
}
