/**
 * Abstract base calculator implementing common GST and approved-goodwill deductions.
 */
public abstract with sharing class ServiceChargeCalculator implements IServiceChargeCalculator {
    protected Service_Rate__mdt rateConfig;

    /**
     * Initializes the calculator with configured Service_Rate__mdt values.
     *
     * @param rateConfig Custom metadata record holding Visit Fee, GST %, and AMC Discount %.
     */
    protected ServiceChargeCalculator(Service_Rate__mdt rateConfig) {
        this.rateConfig = rateConfig;
    }

    /**
     * Computes the pre-tax base amount for a Service Visit.
     *
     * @param visit The Service_Visit__c record.
     * @param parentCase The parent Case record.
     * @return Base charge before GST and goodwill deductions.
     */
    protected abstract Decimal calculateBase(Service_Visit__c visit, Case parentCase);

    /**
     * Template calculation method: base -> GST -> approved goodwill deduction (floored at 0).
     *
     * @param visit The Service_Visit__c record.
     * @param parentCase The parent Case record.
     * @return Final service charge rounded to 2 decimal places.
     */
    public virtual Decimal calculate(Service_Visit__c visit, Case parentCase) {
        Decimal baseAmount = calculateBase(visit, parentCase);
        if (baseAmount == null || baseAmount <= 0) {
            return 0.00;
        }
        Decimal withGst = applyGst(baseAmount);
        Decimal afterGoodwill = deductApprovedGoodwill(withGst, parentCase);
        return afterGoodwill.setScale(2, RoundingMode.HALF_UP);
    }

    /**
     * Applies configured GST percentage to the given amount.
     *
     * @param amount Pre-tax amount.
     * @return Tax-inclusive amount.
     */
    protected Decimal applyGst(Decimal amount) {
        Decimal gstPct = (rateConfig != null && rateConfig.GST_Percentage__c != null)
            ? rateConfig.GST_Percentage__c
            : 18;
        return amount + (amount * gstPct / 100);
    }

    /**
     * Deducts approved goodwill amount from total and floors the result at 0.
     *
     * @param total Tax-inclusive total before goodwill.
     * @param parentCase Parent Case carrying Goodwill_Approved__c and Goodwill_Amount__c.
     * @return Net charge floored at 0.
     */
    protected Decimal deductApprovedGoodwill(Decimal total, Case parentCase) {
        Decimal result = total == null ? 0 : total;
        if (
            parentCase != null &&
            parentCase.Goodwill_Approved__c == true &&
            parentCase.Goodwill_Amount__c != null &&
            parentCase.Goodwill_Amount__c > 0
        ) {
            result -= parentCase.Goodwill_Amount__c;
        }
        return result < 0 ? 0 : result;
    }

    /**
     * Returns non-null Parts_Cost__c from the Service Visit.
     *
     * @param visit The Service_Visit__c record.
     * @return Parts cost or 0 if null.
     */
    protected Decimal getPartsCost(Service_Visit__c visit) {
        return (visit != null && visit.Parts_Cost__c != null) ? visit.Parts_Cost__c : 0;
    }
}
