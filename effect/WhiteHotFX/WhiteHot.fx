// White Hot for Carrier Command 2. Stock ReShade FX, COLOR input only.
// The CC2 host supplies the matching shader mod. Each client owns its state.
uniform bool AltDown < source = "key"; keycode = 18; >;
uniform bool AltPress < source = "key"; keycode = 18; mode = "press"; >;
uniform bool TabDown < source = "key"; keycode = 9; >;
uniform bool EnterDown < source = "key"; keycode = 13; >;
uniform bool CtrlDown < source = "key"; keycode = 17; >;
uniform bool ShiftDown < source = "key"; keycode = 16; >;
uniform bool F4Down < source = "key"; keycode = 115; >;
uniform uint Frame < source = "framecount"; >;
uniform float Elapsed < source = "frametime"; >;

texture2D Scene : COLOR;
sampler2D Pixels { Texture = Scene; MinFilter = POINT; MagFilter = POINT; MipFilter = POINT; };
texture2D NewState { Width = 1; Height = 1; Format = RGBA8; };
texture2D OldState { Width = 1; Height = 1; Format = RGBA8; };
sampler2D NewData { Texture = NewState; };
sampler2D OldData { Texture = OldState; };

void ScreenVS(uint id : SV_VertexID, out float4 pos : SV_Position, out float2 uv : TEXCOORD)
{
    uv = float2((id == 2) ? 2.0 : 0.0, (id == 1) ? 2.0 : 0.0);
    pos = float4(uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
}
float4 ReadSwitch(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    float4 state = tex2D(OldData, float2(0.5, 0.5));
    if (Frame < 2 || abs(state.a - 0.6) > 0.001) state = 0.0;
    bool wasDown = state.b > 0.5;
    bool armed = state.g > 0.5;
    bool active = state.r > 0.5;
    if (!wasDown && (AltDown || AltPress)) armed = true;
    if (TabDown || EnterDown || CtrlDown || ShiftDown || F4Down || Elapsed > 350.0)
        armed = false;
    if (armed && !AltDown) active = !active;
    return float4(active ? 1.0 : 0.0, armed && AltDown ? 1.0 : 0.0, AltDown ? 1.0 : 0.0, 0.6);
}
float4 Remember(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    return tex2D(NewData, float2(0.5, 0.5));
}
bool Marked(float3 color, int x)
{
    int lane = x & 3;
    int3 code = lane == 0 ? int3(1,3,2) : lane == 1 ? int3(2,1,3) :
                lane == 2 ? int3(3,2,1) : int3(1,2,3);
    return all((int3(color * 255.0 + 0.5) & 3) == code);
}
// Four 5x7 glyphs, least significant bit at the top.
bool Badge(float2 pos)
{
    float unit = max(1.0, floor(BUFFER_HEIGHT / 480.0 + 0.5));
    int2 cell = int2(floor(pos / unit)) - int2(14, 14);
    if (any(cell < 0) || cell.x >= 23 || cell.y >= 7) return false;
    const int glyphs[24] = {
        63,64,56,64,63,0, 127,8,8,8,127,0,
        62,65,65,65,62,0, 1,1,127,1,1,0
    };
    return ((glyphs[cell.x] >> cell.y) & 1) != 0;
}
float4 Image(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    float4 c = tex2D(Pixels, uv);
    if (tex2D(NewData, float2(0.5,0.5)).r < 0.5) return c;
    int x = int(uv.x * BUFFER_WIDTH);
    float2 stepUV = float2(BUFFER_RCP_WIDTH, BUFFER_RCP_HEIGHT);
    float3 l = tex2D(Pixels, uv - float2(stepUV.x, 0)).rgb;
    float3 r = tex2D(Pixels, uv + float2(stepUV.x, 0)).rgb;
    float3 u = tex2D(Pixels, uv - float2(0, stepUV.y)).rgb;
    float3 d = tex2D(Pixels, uv + float2(0, stepUV.y)).rgb;
    int allies = (Marked(l,x-1) ? 1 : 0) + (Marked(r,x+1) ? 1 : 0)
               + (Marked(u,x) ? 1 : 0) + (Marked(d,x) ? 1 : 0);
    bool warm = (Marked(c.rgb,x) && allies >= 2) || allies == 4;
    const float3 weights = float3(0.2126,0.7152,0.0722);
    float y = dot(c.rgb, weights);
    float edge = y - dot((l+r+u+d)*0.25,weights);
    float gray = 0.066 + 0.424 * pow(saturate(y), 0.65) + clamp(0.6*edge,-0.09,0.09);
    // Keep intense point lights, sky highlights and existing cockpit text readable.
    gray += 0.24 * smoothstep(0.80, 1.0, y);
    if (warm) gray = clamp(0.858 + 0.135 * sqrt(saturate(y)) + 0.14*edge, 0.82, 1.0);
    float3 result = gray.xxx;
    float hi = max(max(c.r,c.g),c.b);
    float low = min(min(c.r,c.g),c.b);
    if (!warm && hi-low > 0.24 && hi > 0.55) result = lerp(result,c.rgb,0.88);
    if (Badge(uv * float2(BUFFER_WIDTH,BUFFER_HEIGHT))) result = float3(0.45,1.0,0.82);
    return float4(result,c.a);
}
technique WhiteHot < ui_label = "White Hot | Alt"; ui_tooltip = "Tap Alt to switch. Leave this technique enabled."; >
{
    pass Toggle { VertexShader = ScreenVS; PixelShader = ReadSwitch; RenderTarget = NewState; }
    pass Save { VertexShader = ScreenVS; PixelShader = Remember; RenderTarget = OldState; }
    pass View { VertexShader = ScreenVS; PixelShader = Image; }
}
