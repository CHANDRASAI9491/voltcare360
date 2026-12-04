/**
 * Contract for calculating the final service charge of a completed Service Visit.
 */
public interface IServiceChargeCalculator {
    /**
     * Calculates the final billable service charge in INR.
     *
     * @param visit The Service_Visit__c record being completed.
     * @param parentCase The parent Case record with warranty and goodwill details.
     * @return Calculated service charge floored at 0.
     */
    Decimal calculate(Service_Visit__c visit, Case parentCase);
}
