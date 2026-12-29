using AutoMapper;
using IRISBackend.DTOs;
using IRISBackend.Models;
namespace IRISBackend.Mappings;

public sealed class XolMappingProfile : Profile
{
    public XolMappingProfile() { CreateMap<CoverageItem, XolCoverageDto>().ConstructUsing(x => new XolCoverageDto(x.IdCoverageItem, x.CoverageCode, x.CoverageName, x.CoverageLevel)); }
}
