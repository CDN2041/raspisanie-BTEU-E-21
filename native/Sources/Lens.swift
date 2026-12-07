import SwiftUI

// Переключатель с линзой жидкого стекла, как панель вкладок в iOS 26 и Telegram.
// Два слоя: снизу подписи, сверху линза. Пока палец держит, подписи не меняются вовсе,
// а линза едет над ними и искривляет то, что под ней (шейдер Shaders/glass.metal):
// в центре увеличивает, у кромки преломляет и чуть расслаивает цвета. Отпустил, и линза садится на выбранное место.
struct Lens<Item: View>: View {
  let count: Int
  let index: Int
  var height: CGFloat = 40
  var radius: CGFloat = 20
  var fill: (Int) -> Color = { _ in C.fg }
  var disabled: (Int) -> Bool = { _ in false }
  let onPick: (Int) -> Void
  @ViewBuilder let item: (Int, Bool) -> Item // номер, выделен ли

  @State private var finger: CGFloat? = Shot.screen == "lens" ? 150 : nil // для скриншота: линза как под пальцем
  @State private var settled: Int? = nil // куда отпустили: плашка стоит там, пока выбор не дойдёт до родителя
  @State private var hover: Int? = nil   // только для отклика пальцу, на подписи не влияет
  @State private var stretch: CGFloat = 0 // растяжение линзы по скорости пальца
  @State private var w: CGFloat = 1

  func row(_ sel: @escaping (Int) -> Bool) -> some View {
    let cw = w / CGFloat(max(1, count))
    return HStack(spacing: 0) {
      ForEach(0..<count, id: \.self) { i in
        item(i, sel(i))
          .frame(width: cw, height: height)
          .opacity(disabled(i) ? 0.3 : 1)
      }
    }
  }

  var body: some View {
    let cw = w / CGFloat(max(1, count))
    let held = finger != nil
    let at = settled ?? index
    let x = finger.map { min(max($0 - cw / 2, 0), w - cw) } ?? CGFloat(at) * cw
    let cx = x + cw / 2
    // Нажатая линза больше ячейки и чуть вытягивается по ходу движения, как капля
    // Форма как в Telegram: вытянутая по горизонтали капсула, чуть выше полоски и заметно шире ячейки
    // Размер нажатой линзы один на все переключатели: от высоты 48, как у полоски дней
    let base = max(height, 48)
    let lh = held ? base * (1.38 - stretch * 0.5) : height
    let lw = held ? max(cw * 1.6, lh * 1.65) * (1 + stretch) : cw
    let pad = (base * 1.38 - height) / 2 + 4 // запас сверху и снизу, чтобы линза могла выходить за полоску
    ZStack(alignment: .topLeading) {
      // Плашка выбора в покое. Пока держишь, её роль играет линза
      RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill(at))
        .frame(width: cw, height: height)
        .offset(x: x, y: pad)
        .opacity(held ? 0 : 1)

      // Нижний слой: подписи. Пока держишь, они не меняются, их только искривляет линза.
      // Та часть, что под линзой, светится как выбранная: плавно, ровно по краю стекла, как в Telegram
      ZStack(alignment: .topLeading) {
        row { i in !held && i == at }
          .mask(alignment: .topLeading) {
            // Под линзой обычные подписи прячем, там видна их «выбранная» версия
            ZStack(alignment: .topLeading) {
              Rectangle()
              if held {
                RoundedRectangle(cornerRadius: (held ? lh / 2 : radius), style: .continuous)
                  .frame(width: lw, height: lh)
                  .offset(x: cx - lw / 2, y: (height - lh) / 2)
                  .blendMode(.destinationOut)
              }
            }
            .compositingGroup()
          }
        if held {
          row { _ in true }
            .mask(alignment: .topLeading) {
              RoundedRectangle(cornerRadius: (held ? lh / 2 : radius), style: .continuous)
                .frame(width: lw, height: lh)
                .offset(x: cx - lw / 2, y: (height - lh) / 2)
            }
        }
      }
      .padding(.vertical, pad)
      .liquidLens(center: CGPoint(x: cx, y: pad + height / 2), size: CGSize(width: lw, height: lh),
                  radius: (held ? lh / 2 : radius), on: held)

      // Верхний слой: само стекло. Кромка с бликом, тень, лёгкая подсветка
      GlassRim(radius: (held ? lh / 2 : radius))
        .frame(width: lw, height: lh)
        .offset(x: cx - lw / 2, y: pad + (height - lh) / 2)
        .opacity(held ? 1 : 0)
        .allowsHitTesting(false)
    }
    .frame(height: height + pad * 2)
    .padding(.vertical, -pad)
    .background(alignment: .topLeading) { LensWarmup() }
    .frame(maxWidth: .infinity)
    .background(GeometryReader { g in Color.clear.onAppear { w = g.size.width }.onChange(of: g.size.width) { w = $0 } })
    .contentShape(Rectangle())
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { v in
          let i = max(0, min(count - 1, Int(v.location.x / max(1, cw))))
          if finger == nil {
            Haptic.soft()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.6)) { finger = v.location.x }
          } else {
            withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.82)) { finger = v.location.x }
          }
          let vx = abs(v.predictedEndLocation.x - v.location.x)
          withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.7)) { stretch = min(vx / 900, 0.16) }
          if i != hover { if hover != nil { Haptic.pick() }; hover = i }
        }
        .onEnded { v in
          var i = max(0, min(count - 1, Int(v.location.x / max(1, cw))))
          if disabled(i) { i = index }
          withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) { finger = nil; hover = nil; stretch = 0; settled = i }
          if i != index { onPick(i) }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { settled = nil } // на случай, если выбор не приняли
        }
    )
    .animation(.spring(response: 0.42, dampingFraction: 0.8), value: index)
    .onChange(of: index) { i in if settled == i { settled = nil } }
  }
}

// Кромка стекла: светлый блик сверху слева, тонкий радужный отлив, тень под линзой
struct GlassRim: View {
  let radius: CGFloat
  var body: some View {
    let s = RoundedRectangle(cornerRadius: radius, style: .continuous)
    s.fill(Color.white.opacity(0.07))
      .overlay(s.strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.12), .white.opacity(0.05), .white.opacity(0.45)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2))
      .overlay(s.inset(by: 1.2).strokeBorder(AngularGradient(colors: [.clear, .cyan.opacity(0.35), .clear, .pink.opacity(0.3), .clear, .yellow.opacity(0.25), .clear],
                                                             center: .center), lineWidth: 1))
      .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
  }
}

private let hasGlassShader = Bundle.main.url(forResource: "default", withExtension: "metallib") != nil

// Параметры линзы анимируются вместе с кромкой: шейдер получает те же промежуточные значения, что и рамка
struct LensFX: ViewModifier, Animatable {
  var cx: CGFloat, cy: CGFloat, lw: CGFloat, lh: CGFloat, radius: CGFloat, on: CGFloat
  var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
    get { AnimatablePair(AnimatablePair(cx, lw), AnimatablePair(lh, on)) }
    set { cx = newValue.first.first; lw = newValue.first.second; lh = newValue.second.first; on = newValue.second.second }
  }
  func body(content: Content) -> some View {
    if #available(iOS 17.0, *), hasGlassShader {
      content.layerEffect(
        Shader(function: ShaderFunction(library: .default, name: "liquidLens"), arguments: [
          .float2(cx, cy), .float2(lw / 2, lh / 2), .float(min(radius, lh / 2)),
          .float(min(lw, lh) * 0.32),     // ширина выпуклого бортика у кромки
          .float(min(lw, lh) * 0.30),     // толщина стекла
          .float(1.0),                    // сила преломления
          .float(0.04),                   // разница преломляемости цветов
          .float(on),
        ]),
        // Запас выборки постоянный и шейдер не выключается: раньше слой с подписями
        // пересобирался с другим запасом на каждом кадре и при нажатии, и подписи прыгали
        maxSampleOffset: CGSize(width: 48, height: 48))
    } else { content }
  }
}

extension View {
  // Искривление того, что под линзой. Без шейдера в сборке или на iOS старше 17 картинка просто не искривляется.
  func liquidLens(center: CGPoint, size: CGSize, radius: CGFloat, on: Bool) -> some View {
    modifier(LensFX(cx: center.x, cy: center.y, lw: size.width, lh: size.height, radius: radius, on: on ? 1 : 0))
  }
}

// Шейдер собирается при первом использовании, и раньше первый захват линзы подвисал.
// Крошечный невидимый кусочек с включённым шейдером заранее прогревает его, когда переключатель появляется на экране.
struct LensWarmup: View {
  var body: some View {
    Color.white.opacity(0.01)
      .frame(width: 4, height: 4)
      .modifier(LensFX(cx: 2, cy: 2, lw: 4, lh: 4, radius: 1, on: 1))
      .opacity(0.02)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}
