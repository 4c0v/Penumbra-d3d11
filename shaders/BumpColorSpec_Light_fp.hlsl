#include "d3d11_common.hlsli"
#include "d3d11_ggx.hlsli"
SAMPLER2D(diffuseMap, 0);
SAMPLER2D(normalMap, 1);
SAMPLERCUBE(normalCubeMap, 2);
SAMPLER1D(falloffMap, 3);
SAMPLER2D(specularMap, 6);
void main(float4 pos : SV_Position,
          float4 lightColor : COLOR0,
          float2 uv : TEXCOORD0,
          float3 lightDir : TEXCOORD1,
          float3 halfVec : TEXCOORD2,
          out float4 oColor : SV_Target0,
          out float oMask : SV_Target1)
{
	float attenuation = TEX1D(falloffMap, dot(lightDir, lightDir)).x;
	float3 bumpVec = (2 * TEX2D(normalMap, uv).xyz) - 1;
	float3 lightNormal = normalize(lightDir);
	float3 halfNormal = normalize(halfVec);
	float specular = saturate(dot(halfNormal, bumpVec));
	specular = GGXSpec(bumpVec, lightNormal, halfNormal) * lightColor.w;
	oColor.xyz = TEX2D(diffuseMap, uv).xyz * lightColor.xyz * saturate(dot(lightNormal, bumpVec))
	             + (specular * TEX2D(specularMap, uv).xyz);
	oColor.xyz *= attenuation;
	oColor.w = 0;
	oMask = SSRMask(dot(TEX2D(specularMap, uv).xyz, float3(0.3,0.59,0.11)), attenuation);
}
