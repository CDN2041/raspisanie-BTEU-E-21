#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Линза жидкого стекла по физике преломления, как у Apple:
// стекло плоское в середине и выпуклое у краёв (полоса «бортика»). Сквозь плоскую середину
// всё видно без искажений. На бортике поверхность наклонена, луч преломляется по закону Снеллиуса,
// и под кромкой видно то, что лежит глубже внутри линзы: края растягиваются и загибаются.
// Профиль бортика: выпуклый сквиркл h(x) = (1 - (1 - x)^4)^(1/4), x от 0 у кромки до 1 у плоской части.

static float sdRound(float2 v, float2 hs, float r) {
  float2 q = abs(v) - hs + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
static float profile(float x) { return pow(1.0 - pow(1.0 - x, 4.0), 0.25); }

// Смещение точки взгляда внутрь линзы на расстоянии dist от кромки
static float shift(float dist, float bezel, float thick, float ior) {
  if (dist >= bezel) return 0.0;
  float x = clamp(dist / bezel, 0.0005, 1.0);
  float e = 0.001;
  float slope = (profile(min(x + e, 1.0)) - profile(max(x - e, 0.0))) / (2.0 * e) * thick / bezel;
  float t1 = atan(slope);                 // угол падения: вертикальный луч к наклонной поверхности
  float t2 = asin(sin(t1) / ior);         // угол после преломления
  return thick * tan(t1 - t2);            // насколько луч уходит вбок, пока проходит толщу стекла
}

[[ stitchable ]] half4 liquidLens(float2 pos, SwiftUI::Layer layer,
                                 float2 center, float2 hs, float radius,
                                 float bezel, float thick, float strength, float chroma, float on) {
  half4 orig = layer.sample(pos);
  if (on <= 0.001) return orig;
  float2 v = pos - center;
  float d = sdRound(v, hs, radius);
  if (d > 0.0) return orig;
  float dist = -d;
  if (dist >= bezel) return orig; // плоская середина: ничего не меняется
  // Направление наружу, к ближайшей кромке
  float e = 0.5;
  float2 n = normalize(float2(sdRound(v + float2(e, 0), hs, radius) - sdRound(v - float2(e, 0), hs, radius),
                              sdRound(v + float2(0, e), hs, radius) - sdRound(v - float2(0, e), hs, radius)) + 1e-5);
  float k = strength * on;
  // У каждого цвета чуть своя преломляемость: по краю цвета немного расходятся
  float sr = shift(dist, bezel, thick, 1.5 - chroma) * k;
  float sg = shift(dist, bezel, thick, 1.5) * k;
  float sb = shift(dist, bezel, thick, 1.5 + chroma) * k;
  half4 r = layer.sample(pos - n * sr);
  half4 g = layer.sample(pos - n * sg);
  half4 b = layer.sample(pos - n * sb);
  return half4(r.r, g.g, b.b, max(max(r.a, g.a), b.a));
}
