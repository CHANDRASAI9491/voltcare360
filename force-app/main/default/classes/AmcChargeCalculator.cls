/**
 * Annual Maintenance Contract (AMC) charge calculator: discounted parts cost + GST, no visit fee.
 */
public with sharing class AmcChargeCalculator extends ServiceChargeCalculator {
    /**
     * Constructs an AmcChargeCalculator.
     *
     * @param rateConfig Custom metadata rate configuration.
     */
    public AmcChargeCalculator(Service_Rate__mdt rateConfig) {
        super(rateConfig);
    }

    /**
     * Computes discounted parts cost with zero visit fee.
     *
     * @param visit The Service_Visit__c record.
     * @param parentCase The parent Case record.
     * @return Parts cost after AMC discount.
     */
    protected override Decimal calculateBase(Service_Visit__c visit, Case parentCase) {
        Decimal partsCost = getPartsCost(visit);
        Decimal discountPct = (rateConfig != null && rateConfig.AMC_Discount_Percentage__c != null)
            ? rateConfig.AMC_Discount_Percentage__c
            : 20;
        return partsCost * (1 - (discountPct / 100));
    }
}
