/**
 * Standard out-of-warranty, non-AMC charge calculator: visit fee + parts cost + GST.
 */
public with sharing class StandardChargeCalculator extends ServiceChargeCalculator {
    /**
     * Constructs a StandardChargeCalculator.
     *
     * @param rateConfig Custom metadata rate configuration.
     */
    public StandardChargeCalculator(Service_Rate__mdt rateConfig) {
        super(rateConfig);
    }

    /**
     * Computes visit fee plus parts cost prior to GST and goodwill deductions.
     *
     * @param visit The Service_Visit__c record.
     * @param parentCase The parent Case record.
     * @return Visit fee + parts cost.
     */
    protected override Decimal calculateBase(Service_Visit__c visit, Case parentCase) {
        Decimal visitFee = (rateConfig != null && rateConfig.Visit_Fee__c != null)
            ? rateConfig.Visit_Fee__c
            : 499;
        return visitFee + getPartsCost(visit);
    }
}
