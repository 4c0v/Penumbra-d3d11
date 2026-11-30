static const float BLEND_STATIC  = 0.10;
static const float BLEND_MOVING  = 0.40;
static const float CLIP_GAMMA    = 1.10;
static const float VEL_SCALE     = 0.04;
cbuffer C : register(b0)
{
	row_major float4x4 gReproj;
	float4 gP;
	float4 gJ;
};
Texture2D<float4> gCur  : register(t0);
Texture2D<float4> gHist : register(t1);
#ifdef MSAA
Texture2DMS<float> gDepth : register(t2);
#else
Texture2D<float> gDepth : register(t2);
#endif
SamplerState gSmp : register(s0);
struct VSOut { float4 pos : SV_Position; float2 uv : TEXCOORD0; };
float Luma(float3 c) { return dot(c, float3(0.299, 0.587, 0.114)); }
float3 Tm(float3 c)  { return c / (1.0 + Luma(c)); }
float3 Itm(float3 c) { return c / max(1.0 - Luma(c), 0.02); }
float3 LoadCur(int2 p, int2 size)
{
	p = clamp(p, int2(0, 0), size - 1);
	return max(gCur.Load(int3(p, 0)).rgb, 0.0);
}
float LoadDepth(int2 p, int2 size)
{
	p = clamp(p, int2(0, 0), size - 1);
#ifdef MSAA
	return gDepth.Load(p, 0);
#else
	return gDepth.Load(int3(p, 0));
#endif
}
float3 SampleHistory(float2 uv, float2 size)
{
	float2 pos = uv * size;
	float2 c = floor(pos - 0.5) + 0.5;
	float2 f = pos - c;
	float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
	float2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
	float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
	float2 w3 = f * f * (-0.5 + 0.5 * f);
	float2 w12 = w1 + w2;
	float2 t12 = w2 / w12;
	float2 inv = 1.0 / size;
	float2 p0  = (c - 1.0) * inv;
	float2 p3  = (c + 2.0) * inv;
	float2 p12 = (c + t12) * inv;
	float3 r = 0;
	r += gHist.SampleLevel(gSmp, float2(p12.x, p0.y), 0).rgb  * (w12.x * w0.y);
	r += gHist.SampleLevel(gSmp, float2(p0.x, p12.y), 0).rgb  * (w0.x * w12.y);
	r += gHist.SampleLevel(gSmp, float2(p12.x, p12.y), 0).rgb * (w12.x * w12.y);
	r += gHist.SampleLevel(gSmp, float2(p3.x, p12.y), 0).rgb  * (w3.x * w12.y);
	r += gHist.SampleLevel(gSmp, float2(p12.x, p3.y), 0).rgb  * (w12.x * w3.y);
	float wsum = (w12.x * w0.y) + (w0.x * w12.y) + (w12.x * w12.y) + (w3.x * w12.y) + (w12.x * w3.y);
	return max(r / wsum, 0.0);
}
float4 PSTaa(VSOut i) : SV_Target
{
	uint uw, uh;
	gCur.GetDimensions(uw, uh);
	int2 size = int2(uw, uh);
	int2 p = int2(i.pos.xy);
	float3 cur = LoadCur(p, size);
	if(gP.z < 0.5) return float4(cur, 1);
	float dz = 1.0; int2 bp = p;
	[unroll] for(int y = -1; y <= 1; ++y)
	[unroll] for(int x = -1; x <= 1; ++x)
	{
		float d = LoadDepth(p + int2(x, y), size);
		if(d < dz) { dz = d; bp = p + int2(x, y); }
	}
	float2 uv = (float2(bp) + 0.5) / float2(size);
	float4 ndc = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, dz, 1.0);
	float4 pc = mul(gReproj, ndc);
	if(pc.w <= 0.0001) return float4(cur, 1);
	float2 pn = pc.xy / pc.w;
	float2 huv = float2(pn.x * 0.5 + 0.5, 0.5 - pn.y * 0.5);
	if(huv.x < 0.0 || huv.x > 1.0 || huv.y < 0.0 || huv.y > 1.0) return float4(cur, 1);
	float2 uvP = (float2(p) + 0.5) / float2(size);
	huv = uvP + (huv - uv);
	float3 hist = SampleHistory(huv, float2(size));
	float3 m1 = 0, m2 = 0, cmin = 1e9, cmax = -1e9;
	[unroll] for(int ny = -1; ny <= 1; ++ny)
	[unroll] for(int nx = -1; nx <= 1; ++nx)
	{
		float3 s = Tm(LoadCur(p + int2(nx, ny), size));
		m1 += s; m2 += s * s;
		cmin = min(cmin, s); cmax = max(cmax, s);
	}
	m1 /= 9.0; m2 /= 9.0;
	float3 sigma = sqrt(max(m2 - m1 * m1, 0.0));
	float3 bmin = max(m1 - CLIP_GAMMA * sigma, cmin);
	float3 bmax = min(m1 + CLIP_GAMMA * sigma, cmax);
	float3 h = Tm(hist);
	float3 centre = 0.5 * (bmin + bmax);
	float3 ext = max(0.5 * (bmax - bmin), 1e-4);
	float3 v = h - centre;
	float3 a = abs(v / ext);
	float mx = max(a.x, max(a.y, a.z));
	float3 hc = (mx > 1.0) ? centre + v / mx : h;
	float2 vel = (huv - uvP) * float2(size);
	float k = saturate(length(vel) * VEL_SCALE);
	float clipAmount = saturate((mx - 1.0) * 0.5);
	float w = lerp(BLEND_STATIC, BLEND_MOVING, max(k, clipAmount));
	float3 res = lerp(hc, Tm(cur), w);
	return float4(max(Itm(res), 0.0), 1);
}
