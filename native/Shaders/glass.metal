#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Линза жидкого стекла поверх подписей.
// В центре изображение под ней увеличено, к кромке преломление резко растёт: картинка с краёв
// стягивается внутрь и изгибается, а цвета немного расходятся, как в стекле iOS 26.
static float sdRound(float2 v, float2 hs, float r) {
  float2 q = abs(v) - hs + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

[[ stitchable ]] half4 liquidLens(float2 pos, SwiftUI::Layer layer,
                                 float2 center, float2 hs, float radius,
                                 float zoom, float edge, float band, float chroma, float on) {
  half4 orig = layer.sample(pos);
  if (on <= 0.001) return orig;
  float2 v = pos - center;
  float d = sdRound(v, hs, radius);
  if (d > 0.0) return orig;
  // 0 в глубине линзы, 1 у самой кромки
  float t = clamp(1.0 + d / band, 0.0, 1.0);
  float bend = t * t * t * t; // плавно растёт только у самой кромки
  float z = mix(1.0, zoom, on);
  // Чем ближе к кромке, тем дальше от центра берём картинку: края сжимаются и загибаются
  float k = (1.0 + edge * on * bend) / z;
  float2 dir = v * k;
  float c = chroma * on * bend;
  half4 r = layer.sample(center + dir * (1.0 + c));
  half4 g = layer.sample(center + dir);
  half4 b = layer.sample(center + dir * (1.0 - c));
  half4 col = half4(r.r, g.g, b.b, max(max(r.a, g.a), b.a));
  // Лёгкий блик сверху внутри стекла
  float shine = smoothstep(0.0, 1.0, -v.y / max(hs.y, 1.0)) * 0.06 * on;
  col.rgb = col.rgb + half3(shine) * col.a;
  return col;
}
