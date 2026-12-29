using AutoMapper;using IRISBackend.DTOs;using IRISBackend.Models;
namespace IRISBackend.Mappings;
public sealed class ProportionalMappingProfile:Profile { public ProportionalMappingProfile(){CreateMap<PropReserveConfig,PropReserveRequest>();CreateMap<PropFrequency,PropFrequencyRequest>();}}
