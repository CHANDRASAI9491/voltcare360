/**
 * Service charge calculator for Assets covered under active warranty (always zero charge).
 */
public with sharing class WarrantyChargeCalculator extends ServiceChargeCalculator {
    /**
     * Constructs a WarrantyChargeCalculator.
     *
     * @param rateConfig Custom metadata rate configuration.
     */
    public WarrantyChargeCalculator(Service_Rate__mdt rateConfig) {
        super(rateConfig);
    }

    /**
     * Warranty repairs carry zero base charge.
     *
     * @param visit The Service_Visit__c record.
     * @param parentCase The parent Case record.
     * @return 0.
     */
    protected override Decimal calculateBase(Service_Visit__c visit, Case parentCase) {
        return 0;
    }
}
