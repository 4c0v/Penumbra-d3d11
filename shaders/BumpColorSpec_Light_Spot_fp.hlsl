#include "d3d11_common.hlsli"
#include "d3d11_ggx.hlsli"
SAMPLER2D(diffuseMap, 0);
SAMPLER2D(normalMap, 1);
SAMPLERCUBE(normalCubeMap, 2);
SAMPLER1D(falloffMap, 3);
SAMPLER2D(spotlightMap, 4);
SAMPLER1D(spotNegRejectMap, 5);
SAMPLER2D(specularMap, 6);
void main(float4 pos : SV_Position,
          float4 lightColor : COLOR0,
          float2 uv : TEXCOORD0,
          float3 lightDir : TEXCOORD1,
          float3 halfVec : TEXCOORD2,
          float3 spotlightUv : TEXCOORD3,
          out float4 oColor : SV_Target0,
          out float oMask : SV_Target1)
{
	float3 diffuse = TEX2D(diffuseMap, uv).xyz;
	float3 bumpVec = (2 * TEX2D(normalMap, uv) - 1).xyz;
	float3 lightVec = normalize(lightDir);
	float3 halfNormal = normalize(halfVec);
	float attenuation = TEX1D(falloffMap, dot(lightDir, lightDir)).x;
	float4 spotColor = TEX2DPROJ(spotlightMap, spotlightUv);
	float rejectNeg = TEX1D(spotNegRejectMap, spotlightUv.z + 0.5).x;
	float specular = saturate(dot(halfNormal, bumpVec));
	specular = GGXSpec(bumpVec, lightVec, halfNormal) * lightColor.w * spotColor.w;
	oColor.xyz = diffuse * saturate(dot(lightVec, bumpVec)) * lightColor.xyz * spotColor.xyz
	             + (specular * TEX2D(specularMap, uv).xyz);
	oColor.xyz *= attenuation * rejectNeg;
	oColor.w = 0;
	oMask = SSRMask(dot(TEX2D(specularMap, uv).xyz, float3(0.3,0.59,0.11)), attenuation * rejectNeg * spotColor.w * 4.0);
}
