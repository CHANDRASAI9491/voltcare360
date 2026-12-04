/**
 * Handler for PartUsageTrigger: validates stock availability, defaults Unit_Price_at_Use__c,
 * and keeps Spare_Part__c.Stock_Quantity__c synchronized in bulk.
 */
public with sharing class PartUsageTriggerHandler {
    private static final String TRIGGER_SETTING_NAME = 'PartUsageTrigger';
    private static Boolean isUpdatingParts = false;

    @TestVisible
    private static Boolean testActiveOverride;

    /**
     * Checks Trigger_Setting__mdt (and @TestVisible override during tests) to determine if active.
     *
     * @return True if trigger execution is enabled.
     */
    private static Boolean isTriggerActive() {
        if (Test.isRunningTest() && testActiveOverride != null) {
            return testActiveOverride;
        }
        Trigger_Setting__mdt setting = Trigger_Setting__mdt.getInstance(TRIGGER_SETTING_NAME);
        return setting == null || setting.Active__c;
    }

    /**
     * Entry point for before insert: defaults unit price and enforces stock availability across batch.
     *
     * @param newList Newly inserted Part_Usage__c records.
     */
    public static void handleBeforeInsert(List<Part_Usage__c> newList) {
        if (!isTriggerActive() || newList == null || newList.isEmpty()) {
            return;
        }

        Set<Id> partIds = new Set<Id>();
        Map<Id, Decimal> requestedByPart = new Map<Id, Decimal>();

        for (Part_Usage__c pu : newList) {
            if (pu.Spare_Part__c == null) {
                continue;
            }
            partIds.add(pu.Spare_Part__c);
            Decimal qty = pu.Quantity__c == null ? 0 : pu.Quantity__c;
            if (qty <= 0) {
                pu.Quantity__c.addError('Quantity must be greater than zero.');
                continue;
            }
            Decimal running = requestedByPart.containsKey(pu.Spare_Part__c)
                ? requestedByPart.get(pu.Spare_Part__c)
                : 0;
            requestedByPart.put(pu.Spare_Part__c, running + qty);
        }

        if (partIds.isEmpty()) {
            return;
        }

        Map<Id, Spare_Part__c> partMap = new Map<Id, Spare_Part__c>(
            [
                SELECT Id, Name, Unit_Price__c, Stock_Quantity__c
                FROM Spare_Part__c
                WHERE Id IN :partIds
            ]
        );

        for (Part_Usage__c pu : newList) {
            Spare_Part__c part = partMap.get(pu.Spare_Part__c);
            if (part == null) {
                continue;
            }
            if (pu.Unit_Price_at_Use__c == null) {
                pu.Unit_Price_at_Use__c = part.Unit_Price__c;
            }
            Decimal availableStock = part.Stock_Quantity__c == null ? 0 : part.Stock_Quantity__c;
            Decimal totalRequested = requestedByPart.containsKey(part.Id)
                ? requestedByPart.get(part.Id)
                : 0;
            if (totalRequested > availableStock) {
                pu.addError(buildInsufficientStockMessage(availableStock, part.Name));
            }
        }
    }

    /**
     * Entry point for before update: validates positive quantity increases against available stock.
     *
     * @param newList Updated Part_Usage__c records.
     * @param oldMap Previous versions keyed by Id.
     */
    public static void handleBeforeUpdate(List<Part_Usage__c> newList, Map<Id, Part_Usage__c> oldMap) {
        if (!isTriggerActive() || newList == null || newList.isEmpty()) {
            return;
        }

        Set<Id> partIds = new Set<Id>();
        Map<Id, Decimal> deltaByPart = new Map<Id, Decimal>();

        for (Part_Usage__c pu : newList) {
            Part_Usage__c oldPu = oldMap.get(pu.Id);
            Decimal newQty = pu.Quantity__c == null ? 0 : pu.Quantity__c;
            Decimal oldQty = (oldPu != null && oldPu.Quantity__c != null) ? oldPu.Quantity__c : 0;

            if (newQty <= 0) {
                pu.Quantity__c.addError('Quantity must be greater than zero.');
                continue;
            }

            Decimal delta = newQty - oldQty;
            if (delta > 0 && pu.Spare_Part__c != null) {
                partIds.add(pu.Spare_Part__c);
                Decimal running = deltaByPart.containsKey(pu.Spare_Part__c)
                    ? deltaByPart.get(pu.Spare_Part__c)
                    : 0;
                deltaByPart.put(pu.Spare_Part__c, running + delta);
            }
        }

        if (partIds.isEmpty()) {
            return;
        }

        Map<Id, Spare_Part__c> partMap = new Map<Id, Spare_Part__c>(
            [
                SELECT Id, Name, Stock_Quantity__c
                FROM Spare_Part__c
                WHERE Id IN :partIds
            ]
        );

        for (Part_Usage__c pu : newList) {
            Part_Usage__c oldPu = oldMap.get(pu.Id);
            Decimal newQty = pu.Quantity__c == null ? 0 : pu.Quantity__c;
            Decimal oldQty = (oldPu != null && oldPu.Quantity__c != null) ? oldPu.Quantity__c : 0;
            if (newQty <= oldQty || pu.Spare_Part__c == null) {
                continue;
            }
            Spare_Part__c part = partMap.get(pu.Spare_Part__c);
            if (part == null) {
                continue;
            }
            Decimal availableStock = part.Stock_Quantity__c == null ? 0 : part.Stock_Quantity__c;
            Decimal totalDelta = deltaByPart.get(part.Id);
            if (totalDelta != null && totalDelta > availableStock) {
                pu.addError(buildInsufficientStockMessage(availableStock, part.Name));
            }
        }
    }

    /**
     * Entry point for after insert: deducts used quantities from Spare_Part__c.Stock_Quantity__c.
     *
     * @param newList Newly inserted Part_Usage__c records.
     */
    public static void handleAfterInsert(List<Part_Usage__c> newList) {
        if (!isTriggerActive() || newList == null || newList.isEmpty()) {
            return;
        }
        applyStockDelta(accumulateUsageQuantities(newList, -1));
    }

    /**
     * Entry point for after update: adjusts Spare_Part__c.Stock_Quantity__c by quantity delta.
     *
     * @param newList Updated Part_Usage__c records.
     * @param oldMap Previous versions keyed by Id.
     */
    public static void handleAfterUpdate(List<Part_Usage__c> newList, Map<Id, Part_Usage__c> oldMap) {
        if (!isTriggerActive() || newList == null || newList.isEmpty()) {
            return;
        }

        Map<Id, Decimal> deltaByPart = new Map<Id, Decimal>();
        for (Part_Usage__c pu : newList) {
            Part_Usage__c oldPu = oldMap.get(pu.Id);
            Decimal newQty = pu.Quantity__c == null ? 0 : pu.Quantity__c;
            Decimal oldQty = (oldPu != null && oldPu.Quantity__c != null) ? oldPu.Quantity__c : 0;

            if (oldPu != null && oldPu.Spare_Part__c != pu.Spare_Part__c) {
                if (oldPu.Spare_Part__c != null && oldQty != 0) {
                    addDelta(deltaByPart, oldPu.Spare_Part__c, oldQty);
                }
                if (pu.Spare_Part__c != null && newQty != 0) {
                    addDelta(deltaByPart, pu.Spare_Part__c, -newQty);
                }
            } else if (pu.Spare_Part__c != null && newQty != oldQty) {
                addDelta(deltaByPart, pu.Spare_Part__c, oldQty - newQty);
            }
        }

        applyStockDelta(deltaByPart);
    }

    /**
     * Entry point for after delete: restores deleted quantities back to Spare_Part__c.Stock_Quantity__c.
     *
     * @param oldList Deleted Part_Usage__c records.
     */
    public static void handleAfterDelete(List<Part_Usage__c> oldList) {
        if (!isTriggerActive() || oldList == null || oldList.isEmpty()) {
            return;
        }
        applyStockDelta(accumulateUsageQuantities(oldList, 1));
    }

    /**
     * Entry point for after undelete: deducts restored quantities from Spare_Part__c.Stock_Quantity__c.
     *
     * @param newList Undeleted Part_Usage__c records.
     */
    public static void handleAfterUndelete(List<Part_Usage__c> newList) {
        if (!isTriggerActive() || newList == null || newList.isEmpty()) {
            return;
        }
        applyStockDelta(accumulateUsageQuantities(newList, -1));
    }

    private static Map<Id, Decimal> accumulateUsageQuantities(List<Part_Usage__c> records, Integer sign) {
        Map<Id, Decimal> deltaByPart = new Map<Id, Decimal>();
        for (Part_Usage__c pu : records) {
            if (pu.Spare_Part__c != null && pu.Quantity__c != null && pu.Quantity__c != 0) {
                addDelta(deltaByPart, pu.Spare_Part__c, pu.Quantity__c * sign);
            }
        }
        return deltaByPart;
    }

    private static void addDelta(Map<Id, Decimal> deltaByPart, Id partId, Decimal delta) {
        Decimal current = deltaByPart.containsKey(partId) ? deltaByPart.get(partId) : 0;
        deltaByPart.put(partId, current + delta);
    }

    private static void applyStockDelta(Map<Id, Decimal> deltaByPart) {
        if (deltaByPart.isEmpty() || isUpdatingParts) {
            return;
        }

        Map<Id, Spare_Part__c> partMap = new Map<Id, Spare_Part__c>(
            [
                SELECT Id, Stock_Quantity__c
                FROM Spare_Part__c
                WHERE Id IN :deltaByPart.keySet()
            ]
        );

        List<Spare_Part__c> partsToUpdate = new List<Spare_Part__c>();
        for (Id partId : deltaByPart.keySet()) {
            Spare_Part__c part = partMap.get(partId);
            Decimal delta = deltaByPart.get(partId);
            if (part != null && delta != null && delta != 0) {
                Decimal currentStock = part.Stock_Quantity__c == null ? 0 : part.Stock_Quantity__c;
                part.Stock_Quantity__c = currentStock + delta;
                partsToUpdate.add(part);
            }
        }

        if (!partsToUpdate.isEmpty()) {
            isUpdatingParts = true;
            try {
                update partsToUpdate;
            } finally {
                isUpdatingParts = false;
            }
        }
    }

    private static String buildInsufficientStockMessage(Decimal availableStock, String partName) {
        Integer displayQty = availableStock == null ? 0 : availableStock.intValue();
        return 'Only ' + displayQty + ' units of ' + partName + ' in stock';
    }
}
