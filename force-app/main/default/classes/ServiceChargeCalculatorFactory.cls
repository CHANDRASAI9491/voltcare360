/**
 * Factory selecting the appropriate IServiceChargeCalculator based on warranty and AMC status.
 */
public with sharing class ServiceChargeCalculatorFactory {
    private static final String DEFAULT_RATE_DEVELOPER_NAME = 'Default';

    /**
     * Selects a calculator in priority order: Asset Under_Warranty__c, then Account AMC_Active__c, then Standard.
     *
     * @param c Parent Case (expected to include Asset.Under_Warranty__c when applicable).
     * @param a Parent Account (expected to include AMC_Active__c when applicable).
     * @return Appropriate IServiceChargeCalculator instance.
     */
    public static IServiceChargeCalculator getCalculator(Case c, Account a) {
        Service_Rate__mdt rateConfig = Service_Rate__mdt.getInstance(DEFAULT_RATE_DEVELOPER_NAME);

        if (c != null && c.Asset != null && c.Asset.Under_Warranty__c == true) {
            return new WarrantyChargeCalculator(rateConfig);
        }

        Boolean hasActiveAmc =
            (a != null && a.AMC_Active__c == true) ||
            (c != null && c.Account != null && c.Account.AMC_Active__c == true);
        if (hasActiveAmc) {
            return new AmcChargeCalculator(rateConfig);
        }

        return new StandardChargeCalculator(rateConfig);
    }
}
