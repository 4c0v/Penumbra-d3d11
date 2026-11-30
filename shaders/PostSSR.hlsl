cbuffer C : register(b0)
{
	float4 gProj;
	float4 gParams;
	float4 gScreen;
};
#ifdef MSAA
Texture2DMS<float>  gDepth : register(t0);
Texture2DMS<float>  gMask  : register(t1);
Texture2DMS<float4> gScene : register(t2);
#else
Texture2D<float>  gDepth : register(t0);
Texture2D<float>  gMask  : register(t1);
Texture2D<float4> gScene : register(t2);
#endif
struct VSOut { float4 pos : SV_Position; };
VSOut VSMain(uint id : SV_VertexID)
{
	VSOut o;
	float2 t = float2((id << 1) & 2, id & 2);
	o.pos = float4(t * float2(2, -2) + float2(-1, 1), 0, 1);
	return o;
}
int2 Clamp(int2 p) { return clamp(p, int2(0, 0), int2(gScreen.xy) - 1); }
float Depth(int2 p)
{
	p = Clamp(p);
#ifdef MSAA
	return gDepth.Load(p, 0);
#else
	return gDepth.Load(int3(p, 0));
#endif
}
float Mask(int2 p)
{
#ifdef MSAA
	return gMask.Load(p, 0);
#else
	return gMask.Load(int3(p, 0));
#endif
}
float3 Scene(int2 p)
{
	p = Clamp(p);
#ifdef MSAA
	return gScene.Load(p, 0).xyz;
#else
	return gScene.Load(int3(p, 0)).xyz;
#endif
}
float EyeZ(float d) { return -gProj.w / ((d * 2.0 - 1.0) + gProj.z); }
float3 ViewPos(int2 p, float d)
{
	float z = EyeZ(d);
	float2 ndc = float2((p.x + 0.5) * gScreen.z * 2.0 - 1.0, 1.0 - (p.y + 0.5) * gScreen.w * 2.0);
	return float3(ndc.x * (-z) / gProj.x, ndc.y * (-z) / gProj.y, z);
}
float2 ToScreen(float3 P)
{
	float2 ndc = float2(P.x * gProj.x, P.y * gProj.y) / (-P.z);
	return float2((ndc.x * 0.5 + 0.5) * gScreen.x, (0.5 - ndc.y * 0.5) * gScreen.y);
}
static const int kBayer[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
float4 PSMain(VSOut i) : SV_Target
{
	int2 p = int2(i.pos.xy);
	float m = Mask(p);
	if(m < 0.03) return 0;
	float d = Depth(p);
	if(d >= 0.99999) return 0;
	float3 Pc = ViewPos(p, d);
	float3 Pr = ViewPos(p + int2( 1, 0), Depth(p + int2( 1, 0)));
	float3 Pl = ViewPos(p + int2(-1, 0), Depth(p + int2(-1, 0)));
	float3 Pu = ViewPos(p + int2(0, -1), Depth(p + int2(0, -1)));
	float3 Pd = ViewPos(p + int2(0,  1), Depth(p + int2(0,  1)));
	float3 dx = (abs(Pr.z - Pc.z) < abs(Pl.z - Pc.z)) ? (Pr - Pc) : (Pc - Pl);
	float3 dy = (abs(Pd.z - Pc.z) < abs(Pu.z - Pc.z)) ? (Pd - Pc) : (Pc - Pu);
	float edge = max(max(abs(Pr.z - Pc.z), abs(Pl.z - Pc.z)), max(abs(Pu.z - Pc.z), abs(Pd.z - Pc.z)));
	if(edge > 0.08 * (-Pc.z) + 0.05) return 0;
	float3 N = normalize(cross(dx, dy));
	if(dot(N, Pc) > 0.0) N = -N;
	float3 V = normalize(Pc);
	float3 R = reflect(V, N);
	if(R.z > 0.0) return 0;
	float NV = saturate(dot(N, -V));
	float fres = 0.04 + 0.96 * pow(1.0 - NV, 5.0);
	float maxDist = gParams.y;
	float3 P0 = Pc + N * (0.01 + 0.004 * (-Pc.z));
	float3 P1 = P0 + R * maxDist;
	if(P1.z > -0.1) P1 = P0 + R * ((-0.1 - P0.z) / R.z);
	float2 s0 = ToScreen(P0), s1 = ToScreen(P1);
	float k0 = 1.0 / (-P0.z), k1 = 1.0 / (-P1.z);
	float len = length(s1 - s0);
	if(len < 2.0) return 0;
	const int STEPS = 48;
	float jitter = (kBayer[(p.x & 3) + (p.y & 3) * 4] + 0.5) / 16.0;
	float prevT = 0.0, hitT = -1.0;
	[loop]
	for(int s = 0; s < STEPS; ++s)
	{
		float t = (s + jitter) / STEPS;
		t = t * t;
		float2 sp = lerp(s0, s1, t);
		if(sp.x < 0 || sp.y < 0 || sp.x >= gScreen.x || sp.y >= gScreen.y) break;
		float rayZ = -1.0 / lerp(k0, k1, t);
		float sceneZ = EyeZ(Depth(int2(sp)));
		float diff = sceneZ - rayZ;
		float thick = gParams.z + 0.04 * (-rayZ) + 0.03 * maxDist * (t - prevT) * 8.0;
		if(diff > 0.0 && diff < thick) { hitT = t; break; }
		prevT = t;
	}
	if(hitT < 0.0) return 0;
	float lo = prevT, hi = hitT;
	[unroll]
	for(int r = 0; r < 5; ++r)
	{
		float mid = 0.5 * (lo + hi);
		float2 sp = lerp(s0, s1, mid);
		float rayZ = -1.0 / lerp(k0, k1, mid);
		if(EyeZ(Depth(int2(sp))) - rayZ > 0.0) hi = mid; else lo = mid;
	}
	float2 hp = lerp(s0, s1, hi);
	int2 hpi = int2(hp);
	float3 col = min(Scene(hpi), 3.0);
	float2 uv = hp * gScreen.zw;
	float2 e = min(uv, 1.0 - uv);
	float edgeFade = saturate(min(e.x, e.y) * 8.0);
	float distFade = 1.0 - saturate(hitT * (len / max(len, 1.0)));
	distFade = distFade * distFade;
	float rayLen = length((P1 - P0) * hi);
	distFade = saturate(1.0 - rayLen / maxDist);
	distFade = sqrt(distFade);
	float w = m * (0.08 + 0.92 * fres) * gParams.x * edgeFade * distFade;
	return float4(col * w, 0);
}
