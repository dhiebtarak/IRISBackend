namespace IRISBackend.Models;
public partial class ContractTreatyProp
{
 public decimal? LimitOfLiability {get;set;}
 public string ShareBasis {get;set;}="Signed";
 public string PremiumBase {get;set;}="Premium";
 public string? ClaimReserveBase {get;set;}
 public string? LossRatioBase {get;set;}
 public int? DeficitYears {get;set;}
 public bool DeficitUnlimited {get;set;}
 public long Version {get;set;}
 public DateTime? CreatedAt {get;set;} public string? CreatedBy {get;set;}
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public PropFrequency? Frequency {get;set;}
 public ICollection<PropStatement> Statements {get;set;}=new List<PropStatement>();
 public ICollection<PropReserveConfig> Reserves {get;set;}=new List<PropReserveConfig>();
 public ICollection<PropDeficit> Deficits {get;set;}=new List<PropDeficit>();
}
public partial class ContractTreatyPropSurplu {public decimal? LimitCapacity {get;set;} public decimal? CoInsurancePct {get;set;}}
public sealed class PropFrequency
{
 public int PropId {get;set;} public string Frequency {get;set;}="Quarterly";
 public string StatementDelayUnit {get;set;}="Months"; public int StatementDelay {get;set;}
 public string SettlementDelayUnit {get;set;}="Months"; public int SettlementDelay {get;set;}
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public ContractTreatyProp Terms {get;set;}=null!;
}
public sealed class PropReserveConfig
{
 public int PropId {get;set;} public string Kind {get;set;}="Premium";
 public decimal? RatePct {get;set;} public string ReleaseTiming {get;set;}="NextStatement";
 public decimal? InterestPct {get;set;} public decimal? TaxPct {get;set;}
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public ContractTreatyProp Terms {get;set;}=null!;
}
public sealed class PropStatement
{
 public int Id {get;set;} public int PropId {get;set;} public int Number {get;set;}
 public DateOnly PeriodStart {get;set;} public DateOnly PeriodEnd {get;set;}
 public DateOnly ExpectedStatementDate {get;set;} public DateOnly ExpectedSettlementDate {get;set;}
 public DateOnly? ReceivingDate {get;set;} public DateOnly? DraftReceivingDate {get;set;} public DateOnly? SettledDate {get;set;}
 public string Status {get;set;}="NotReceived";
 public bool IsAt100Percent {get;set;}=true; public string AppliedShareBasis {get;set;}="Signed";
 public decimal? AppliedSharePct {get;set;} public decimal TotalCredit {get;set;} public decimal TotalDebit {get;set;}
 public decimal Balance {get;set;} public decimal? ShareAmount {get;set;} public decimal? AmountAt100Percent {get;set;}
 public string? CalculationInputs {get;set;} public string? CalculationBreakdown {get;set;}
 public DateTime? LastReminderAt {get;set;} public int ReminderIntervalDays {get;set;}=15;
 public string? PremiumReference {get;set;} public DateOnly? ClosingIssueDate {get;set;}
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public ContractTreatyProp Terms {get;set;}=null!;
 public ICollection<PropStatementEntry> Entries {get;set;}=new List<PropStatementEntry>();
 public ICollection<PropRetainedReserve> Retentions {get;set;}=new List<PropRetainedReserve>();
 public ICollection<PropReserveRelease> Releases {get;set;}=new List<PropReserveRelease>();
 public ICollection<RemittanceRef> ReinsurerClosings {get;set;}=new List<RemittanceRef>();
}
public sealed class PropStatementEntry
{
 public int StatementId {get;set;} public string Code {get;set;}=""; public decimal Amount {get;set;}
 public bool IsManualOverride {get;set;} public string ValueSource {get;set;}="Manual";
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public PropStatement Statement {get;set;}=null!;
}
public sealed class PropRetainedReserve
{
 public int Id {get;set;} public int StatementId {get;set;} public string Kind {get;set;}="";
 public decimal? BaseAmount {get;set;} public decimal? CalculatedAmount {get;set;} public string ValueSource {get;set;}="Calculated"; public decimal RatePct {get;set;} public decimal OriginalAmount {get;set;}
 public decimal ReleasedAmount {get;set;} public bool IsAt100Percent {get;set;}
 public string ReleaseTiming {get;set;}="NextStatement"; public int? DueStatementNumber {get;set;} public DateOnly? DuePeriodStart {get;set;}
 public DateOnly? RetainedOn {get;set;} public decimal? InterestPct {get;set;} public decimal? TaxPct {get;set;}
 public string Status {get;set;}="Available";
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public PropStatement Statement {get;set;}=null!;
 public ICollection<PropReserveRelease> Releases {get;set;}=new List<PropReserveRelease>();
}
public sealed class PropReserveRelease
{
 public int Id {get;set;} public int StatementId {get;set;} public int RetentionId {get;set;}
 public decimal Amount {get;set;} public decimal InterestAmount {get;set;} public decimal TaxAmount {get;set;}
 public string ValueSource {get;set;}="Calculated";
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public PropStatement Statement {get;set;}=null!; public PropRetainedReserve Retention {get;set;}=null!;
}
public sealed class PropDeficit
{
 public int Id {get;set;} public int PropId {get;set;} public int OriginStatementId {get;set;}
 public DateOnly OriginPeriodStart {get;set;} public DateOnly OriginPeriodEnd {get;set;} public DateOnly? ExpiresOn {get;set;}
 public decimal OriginalAmount {get;set;} public decimal RemainingAmount {get;set;} public decimal ConsumedAmount {get;set;}
 public bool IsAt100Percent {get;set;} public string Status {get;set;}="Available";
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public DateTime? UpdatedAt {get;set;} public string? UpdatedBy {get;set;}
 public ContractTreatyProp Terms {get;set;}=null!; public PropStatement OriginStatement {get;set;}=null!;
 public ICollection<PropDeficitUse> Uses {get;set;}=new List<PropDeficitUse>();
}
public sealed class PropDeficitUse
{
 public int Id {get;set;} public int DeficitId {get;set;} public int StatementId {get;set;} public decimal Amount {get;set;}
 public DateTime CreatedAt {get;set;} public string CreatedBy {get;set;}="";
 public PropDeficit Deficit {get;set;}=null!; public PropStatement Statement {get;set;}=null!;
}
public partial class RemittanceRef
{
 public int? ProportionalStatementId {get;set;} public PropStatement? ProportionalStatement {get;set;}
 public decimal? ProportionalBrokeragePct {get;set;}
 public decimal? ProportionalBrokerageAmount {get;set;} public decimal? ProportionalOtherDeductions {get;set;}
 public bool ProportionalValidated {get;set;}
}
