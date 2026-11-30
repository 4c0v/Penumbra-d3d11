static const float TARGET_GRAY  = 0.20;
static const float MIN_EXPOSURE = 0.85;
static const float MAX_EXPOSURE = 1.40;
static const float STRENGTH     = 0.70;
static const float SPEED_UP     = 0.9;
static const float SPEED_DOWN   = 2.2;
cbuffer E : register(b0) { float4 gE; };
Texture2D gSrc  : register(t0);
Texture2D gPrev : register(t1);
SamplerState gSmp : register(s0);
struct VSOut { float4 pos : SV_Position; float2 uv : TEXCOORD0; };
float PSLuma(VSOut i) : SV_Target
{
	float3 c = 0;
	c += gSrc.SampleLevel(gSmp, i.uv + float2(-0.001, -0.001), 0).rgb;
	c += gSrc.SampleLevel(gSmp, i.uv + float2( 0.001, -0.001), 0).rgb;
	c += gSrc.SampleLevel(gSmp, i.uv + float2(-0.001,  0.001), 0).rgb;
	c += gSrc.SampleLevel(gSmp, i.uv + float2( 0.001,  0.001), 0).rgb;
	c *= 0.25;
	float l = dot(max(c, 0.0), float3(0.299, 0.587, 0.114));
	return log2(clamp(l, 0.002, 8.0));
}
float PSAdapt(VSOut i) : SV_Target
{
	float avgLog = gSrc.SampleLevel(gSmp, float2(0.5, 0.5), 8).x;
	float avg = exp2(avgLog);
	float target = clamp(TARGET_GRAY / avg, MIN_EXPOSURE, MAX_EXPOSURE);
	target = lerp(1.0, target, STRENGTH);
	float prev = gPrev.Load(int3(0, 0, 0)).x;
	if(prev <= 0.0) prev = 1.0;
	float rate = (target > prev) ? SPEED_UP : SPEED_DOWN;
	return lerp(prev, target, 1.0 - exp(-gE.x * rate));
}
