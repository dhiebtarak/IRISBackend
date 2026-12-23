using IRISBackend.DTOs;
using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Services;
public sealed class XolWorkflowException(string message,int status=409):Exception(message) {public int Status {get;}=status;}
public sealed partial class XolContractService
{
 private async Task<ServiceResult<XolContractResponse>> MutateXol(int id,long version,bool frontOnly,Func<Contract,UserProfileResponseDto,Task> action,CancellationToken ct)
 {
  var user=await Reader(false);if(!user.Succeeded)return Fail<XolContractResponse>(user.Error!.Message,user.StatusCode);
  if(frontOnly&&!FrontOfficerAccessRules.IsFrontOfficer(user.Value!))return Fail<XolContractResponse>("Only Front Officers can manage placement.",403);
  await using var tx=await repository.BeginTransactionAsync(ct);
  try
  {
   var c=await repository.GetXolContractAsync(id,ct);if(c is null)return Fail<XolContractResponse>("Contract not found.",404);
   var access=Access(c,user.Value!,false);if(access!=200)return Fail<XolContractResponse>("Contract access or type is invalid.",access);
   if(c.Status is "Cancelled" or "Expired")throw new XolWorkflowException("This contract is not active.");
   if(c.XolTerms!.Version!=version)throw new XolWorkflowException("Contract changed. Reload before retrying.");
   if(frontOnly&&c.IdUser!=user.Value!.Id)return Fail<XolContractResponse>("Only the owning Front Officer may change placement.",403);
   await action(c,user.Value!);c.XolTerms.Version++;c.XolTerms.UpdatedAt=DateTime.UtcNow;c.XolTerms.UpdatedBy=user.Value!.Id;c.UpdatedAt=DateTime.UtcNow;c.UpdatedBy=user.Value.Id;
   await repository.SaveChangesAsync(ct);await tx.CommitAsync(ct);return await GetAsync(id,ct);
  }
  catch(XolWorkflowException e){return Fail<XolContractResponse>(e.Message,e.Status);}
  catch(DbUpdateConcurrencyException){return Fail<XolContractResponse>("Concurrent update. Reload before retrying.",409);}
 }
 public Task<ServiceResult<XolContractResponse>> ActivateLayerAsync(int id,int layerId,long version,CancellationToken ct)=>MutateXol(id,version,false,(c,u)=>
 {
  if(db is null)throw new InvalidOperationException("Database context is required for activation audit.");
  if(c.Status!="Bound")throw new XolWorkflowException("Only Bound contracts support layer activation.");
  var layers=c.ContractTreatyNonprops.Where(l=>l.IsActive).OrderBy(l=>l.LayerNumber).ToArray();
  var current=Array.FindIndex(layers,l=>l.IdContractNonprop==c.XolTerms!.ActiveLayerId);if(current<0)current=0;
  if(current+1>=layers.Length||layers[current+1].IdContractNonprop!=layerId)throw new XolWorkflowException("Only the next layer may be activated.");
  db.Set<XolLayerActivation>().Add(new(){IdContract=id,LayerId=layerId,PreviousLayerId=layers[current].IdContractNonprop,ActivatedAt=DateTime.UtcNow,ActivatedBy=u.Id});
  c.XolTerms!.ActiveLayerId=layerId;return Task.CompletedTask;
 },ct);
 public Task<ServiceResult<XolContractResponse>> ReadyAsync(int id,long version,CancellationToken ct)=>MutateXol(id,version,true,async(c,u)=>
 {
  if(c.Status!="Draft")throw new XolWorkflowException("Only a Draft can move to Ready for Placement.");
  var request=Response(c,u).Details;request.SaveDraft=false;var valid=await validator.ValidateAsync(request,ct);
  if(!valid.IsValid)throw new XolWorkflowException(string.Join("; ",valid.Errors.Select(e=>e.ErrorMessage)),400);
  if(string.IsNullOrWhiteSpace(c.Umr))throw new XolWorkflowException("Create the contract and its UMR before placement.",400);
  var layers=c.ContractTreatyNonprops.Where(l=>l.IsActive).ToArray();
  if(layers.Any(l=>!l.Mdp.HasValue))throw new XolWorkflowException("Enter MDP for every layer before placement.",400);
  RefreshPlacementAmounts(c);
  c.Status="ReadyForPlacement";
 },ct);
 private static void RefreshPlacementAmounts(Contract c)
 {
  var layers=c.ContractTreatyNonprops.Where(l=>l.IsActive).ToArray();
  c.CedentCommission=0;
  if(c.SignedSharePctCedent is null or <=0 || layers.Any(l=>!l.Mdp.HasValue))
  {
   if(c.ContractPanels.Any())throw new XolWorkflowException("A positive signed share and layer MDP are required while reinsurer placements exist.",400);
   c.GrossPremium=null;c.NetPremiumCedent=null;return;
  }
  var precision=Math.Clamp(c.IdCurrencyNavigation?.DecimalPlaces??2,0,4);
  var gross=XolCalculations.Share(layers.Sum(l=>l.Mdp??0),c.SignedSharePctCedent,precision)!.Value;
  if(gross>99999999999999m)throw new XolWorkflowException("Contract MDP share exceeds supported financial storage.",400);
  c.GrossPremium=gross;c.NetPremiumCedent=gross;
  var errors=new PremiumCalculationService().RecalculatePanels(c,precision);
  if(errors.Count>0)throw new XolWorkflowException(string.Join("; ",errors),400);
 }
 public Task<ServiceResult<XolContractResponse>> UpdateParticipationAsync(int id,XolParticipationRequest request,CancellationToken ct)=>MutateXol(id,request.Version,true,(c,u)=>
 {
  if(c.Status is not ("ReadyForPlacement" or "PlacementInProgress"))throw new XolWorkflowException("Participation can be updated during placement, before binding.");
  if(new[]{request.WrittenSharePct,request.SignedSharePct}.Any(value=>value.HasValue&&(value<0||value>100||decimal.Round(value.Value,8)!=value)))
   throw new XolWorkflowException("Shares must be between zero and100 with at most eight decimal places.",400);
  if(request.WrittenSharePct.HasValue&&request.SignedSharePct.HasValue&&request.SignedSharePct>request.WrittenSharePct)
   throw new XolWorkflowException("Signed share cannot exceed written share.",400);
  c.WrittenSharePctCedent=request.WrittenSharePct;c.SignedSharePctCedent=request.SignedSharePct;
  RefreshPlacementAmounts(c);return Task.CompletedTask;
 },ct);

}
