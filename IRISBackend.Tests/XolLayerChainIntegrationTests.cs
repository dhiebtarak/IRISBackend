using IRISBackend.DTOs;
using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 [Fact]public async Task XolLayerRetentionFollowsPreviousCapacityAcrossEditsAndRemoval()
 {
  var service=Xol();var input=await XolRequest();input.Layers.Add(new(){Cover=3000000,Retention=0});input.Layers.Add(new(){Cover=2000000,Retention=0});
  var created=await service.SaveAsync(null,input,default);Assert.True(created.Succeeded,created.Error?.Message);var c=created.Value!;
  Assert.Equal(5000000m,c.Layers[1].Details.Retention);Assert.Equal(8000000m,c.Layers[1].Capacity);Assert.Equal(8000000m,c.Layers[2].Details.Retention);Assert.Equal(10000000m,c.Layers[2].Capacity);
  var change=c.Details;change.Layers[0].Cover=5000000;var edited=await service.SaveAsync(c.ContractId,change,default);Assert.True(edited.Succeeded,edited.Error?.Message);
  Assert.Equal(6000000m,edited.Value!.Layers[1].Details.Retention);Assert.Equal(9000000m,edited.Value.Layers[2].Details.Retention);
  var remove=edited.Value.Details;remove.Layers.RemoveAt(1);var removed=await service.SaveAsync(c.ContractId,remove,default);Assert.True(removed.Succeeded,removed.Error?.Message);
  Assert.Equal(6000000m,removed.Value!.Layers[1].Details.Retention);Assert.Equal(8000000m,removed.Value.Layers[1].Capacity);
  var reordered=removed.Value.Details;reordered.Layers.Reverse();var stable=await service.SaveAsync(c.ContractId,reordered,default);Assert.True(stable.Succeeded,stable.Error?.Message);Assert.Equal(6000000m,stable.Value!.Layers[1].Details.Retention);
 }
}
