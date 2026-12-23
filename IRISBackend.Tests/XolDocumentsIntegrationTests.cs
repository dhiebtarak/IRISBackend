using System.Security.Claims;
using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Repositories;
using IRISBackend.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 private sealed class XolDocumentStorage:IDocumentStorageService
 {
  public Task<StoredDocument> SaveAsync(string scope,int ownerId,DocumentUploadRequestDto request,CancellationToken ct=default)=>Task.FromResult(new StoredDocument{OriginalFileName=request.FileName,StoredFileName="slip.pdf",RelativePath=$"{scope}/{ownerId}/slip.pdf",MimeType=request.MimeType,FileExtension=".pdf",FileSize=4});
  public Task DeleteAsync(string? path,CancellationToken ct=default)=>Task.CompletedTask;
  public Task<Stream?> OpenReadAsync(string path,CancellationToken ct=default)=>Task.FromResult<Stream?>(new MemoryStream([1,2,3,4]));
 }
 private DocumentAttachmentService XolDocuments(string id="back-user",bool back=false)=>new(new DocumentAttachmentRepository(_db),new ContractRepository(_db,NullLogger<ContractRepository>.Instance),new ContractPlacementRepository(_db),_db,new XolDocumentStorage(),new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity(new[]{new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,id),new System.Security.Claims.Claim(ModuleAccessCatalog.ClaimType,back?ModuleAccessCatalog.BackOffice:ModuleAccessCatalog.Contracts)},"test"))}},NullLogger<DocumentAttachmentService>.Instance);
 [Fact]
 public async Task XolDocumentsStayScopedAndBackOfficeCanReadPanelAttachments()
 {
  var created=await Xol().SaveAsync(null,await XolRequest(),default);Assert.True(created.Succeeded,created.Error?.Message);var id=created.Value!.ContractId;
  var panel=new ContractPanel{IdContract=id,IdCounterparty=_panels[0].IdCounterparty,Status="Draft"};_db.ContractPanels.Add(panel);await _db.SaveChangesAsync();
  var service=XolDocuments();var request=new DocumentUploadRequestDto{FileName="slip.pdf",MimeType="application/pdf",ContentBase64="AQIDBA=="};
  var uploaded=await service.UploadContractDocumentAsync(id,request);Assert.True(uploaded.Succeeded,uploaded.Error?.Message);
  var attached=await service.UploadPanelDocumentAsync(id,panel.IdPanel,request);Assert.True(attached.Succeeded,attached.Error?.Message);
  Assert.Single((await service.ListContractDocumentsAsync(id)).Value!);Assert.Single((await service.ListPanelDocumentsAsync(id,panel.IdPanel)).Value!);
  var back=XolDocuments("finance-user",true);Assert.Single((await back.ListPanelDocumentsAsync(id,panel.IdPanel)).Value!);Assert.True((await back.DownloadAsync(attached.Value!.IdDocument)).Succeeded);
  Assert.Equal(403,(await back.UploadPanelDocumentAsync(id,panel.IdPanel,request)).StatusCode);Assert.Equal(403,(await back.ArchiveAsync(attached.Value.IdDocument)).StatusCode);
  Assert.Equal(404,(await service.ListPanelDocumentsAsync(id,_panels[0].IdPanel)).StatusCode);Assert.Equal(404,(await XolDocuments("finance-user").DownloadAsync(attached.Value.IdDocument)).StatusCode);
  _db.ChangeTracker.Clear(); // A new HTTP request has a fresh DbContext.
  Assert.True((await service.ArchiveAsync(attached.Value.IdDocument)).Succeeded);Assert.Empty((await service.ListPanelDocumentsAsync(id,panel.IdPanel)).Value!);Assert.Single((await service.ListContractDocumentsAsync(id)).Value!);
 }
}

