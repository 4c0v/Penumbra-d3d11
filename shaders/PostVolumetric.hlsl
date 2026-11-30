cbuffer C : register(b0)
{
	float4 gProj;
	float4 gScreen;
	float4 gParams;
	float4 gLight[12];
};
#ifdef MSAA
Texture2DMS<float> gDepth : register(t0);
#else
Texture2D<float> gDepth : register(t0);
#endif
struct VSOut { float4 pos : SV_Position; };
VSOut VSMain(uint id : SV_VertexID)
{
	VSOut o;
	float2 t = float2((id << 1) & 2, id & 2);
	o.pos = float4(t * float2(2, -2) + float2(-1, 1), 0, 1);
	return o;
}
float EyeZ(float d) { return -gProj.w / ((d * 2.0 - 1.0) + gProj.z); }
float4 PSMain(VSOut i) : SV_Target
{
	int2 p = int2(i.pos.xy);
#ifdef MSAA
	float d = gDepth.Load(p, 0);
#else
	float d = gDepth.Load(int3(p, 0));
#endif
	float2 ndc = float2((p.x + 0.5) * gScreen.z * 2.0 - 1.0, 1.0 - (p.y + 0.5) * gScreen.w * 2.0);
	float3 rd = float3(ndc.x / gProj.x, ndc.y / gProj.y, -1.0);
	float rl = length(rd);
	float3 vdir = rd / rl;
	const float kMax = 18.0;
	float sEnd = (d >= 0.99999) ? kMax : min(-EyeZ(d), kMax);
	if(sEnd < 0.2) return 0;
	const int STEPS = 20;
	float ign = frac(52.9829189 * frac(dot(float2(p) + gParams.y * 5.588238, float2(0.06711056, 0.00583715))));
	float ds = sEnd / STEPS;
	int count = (int)gParams.w;
	float3 sum = 0;
	const float g = 0.3;
	[loop]
	for(int s = 0; s < STEPS; ++s)
	{
		float z = (s + ign) * ds;
		float3 P = rd * z;
		float stepLen = ds * rl;
		[loop]
		for(int l = 0; l < count; ++l)
		{
			float4 A = gLight[l * 3 + 0];
			float4 B = gLight[l * 3 + 1];
			float3 L = P - A.xyz;
			float dist = length(L);
			if(dist >= A.w || dist < 0.001) continue;
			float3 ld = L / dist;
			float cone = smoothstep(B.w, lerp(B.w, 1.0, 0.8), dot(ld, B.xyz));
			cone *= cone;
			if(cone <= 0.0) continue;
			float att = 1.0 - dist / A.w;
			att *= att;
			float nearFade = saturate((dist - 0.2) / 0.8);
			float cs = dot(ld, -vdir);
			float phase = (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * cs, 1.5) * 0.5;
			sum += gLight[l * 3 + 2].rgb * (cone * att * nearFade * phase * stepLen);
		}
	}
	float sigma = 0.035 * gParams.z * gParams.x;
	float3 v = sum * sigma;
	v = v / (1.0 + v * 3.0);
	return float4(v, 0);
}
