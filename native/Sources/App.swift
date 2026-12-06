import SwiftUI
import UIKit

struct NoteRef: Identifiable {
  let key: String, title: String, label: String, day: Date
  var id: String { key }
}

@MainActor
final class Nav: ObservableObject {
  @Published var path: [String] = []
  @Published var settings = false
  @Published var calendar = false
  @Published var editor = false
  @Published var note: NoteRef? = nil
  @Published var nki = false
  @Published var sel: Date = day0(Shot.now ?? Date())

  func openNote(_ d: Date, _ l: Lesson) {
    Haptic.tap()
    note = NoteRef(key: noteKey(d, l), title: l.s, label: l.kind != nil ? (KINDS[l.kind!] ?? "") + " в " + l.time : "\(l.p) пара", day: d)
  }
}

@main
struct ParyApp: App {
  @StateObject private var store = Store()
  @StateObject private var nav = Nav()
  init() { Fonts.load(); Live.register() }
  var body: some Scene {
    WindowGroup {
      RootView().environmentObject(store).environmentObject(nav)
    }
  }
}

struct RootView: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Nav
  @Environment(\.scenePhase) private var phase

  var body: some View {
    NavigationStack(path: $nav.path) {
      Group {
        if Shot.screen == "widgets" { WidgetGallery() }
        else if Shot.screen == "live" { LiveGallery() }
        else if store.sched == nil { MessageView() }
        else if store.ui == "old" { FullView(root: true) }
        else { HomeView() }
      }
      .navigationDestination(for: String.self) { _ in FullView(root: false) }
    }
    .tint(C.fg)
    .preferredColorScheme(store.colorScheme)
    .sheet(isPresented: $nav.settings) {
      SettingsSheet().environmentObject(store).environmentObject(nav).preferredColorScheme(store.colorScheme).id(store.theme)
    }
    .sheet(item: $nav.note) { r in
      NoteSheet(ref: r).environmentObject(store).environmentObject(nav).preferredColorScheme(store.colorScheme).id(store.theme)
    }
    .sheet(isPresented: $nav.nki) {
      NkiSheet().environmentObject(store).environmentObject(nav).preferredColorScheme(store.colorScheme).id(store.theme)
    }
    .sheet(isPresented: $nav.calendar) {
      CalendarSheet().environmentObject(store).environmentObject(nav).preferredColorScheme(store.colorScheme).id(store.theme)
    }
    .fullScreenCover(isPresented: $nav.editor, onDismiss: { Task { await store.fetch(force: true) } }) {
      EditorRoot().environmentObject(store).environmentObject(nav).preferredColorScheme(store.colorScheme)
    }
    .task {
      shotSetup()
      store.migrate()
      await store.fetch(force: true)
      await Live.sync(store.sched)
    }
    .onChange(of: store.rev) { _ in Task { await Live.sync(store.sched) } }
    .onOpenURL { _ in nav.path = []; nav.note = nil; nav.settings = false; nav.calendar = false }
    .onChange(of: phase) { p in
      if p == .active { store.touch(); Task { await store.fetch(); await Live.sync(store.sched) } }
      if p == .background { Task { await Live.sync(store.sched) } }
    }
  }

  private func shotSetup() {
    guard let s = Shot.screen, let sc = store.sched else { return }
    nav.sel = sc.clamp(store.now)
    switch s {
    case "full", "lens": nav.path = ["full"]
    case "cal": nav.path = ["full"]; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { nav.calendar = true }
    case "settings": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { nav.settings = true }
    case "editor", "editor-gen", "editor-sess", "savetest": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { nav.editor = true }
    case "note":
      let d = day0(store.now)
      if let l = sc.lessonsFor(d).first(where: { canNote($0) }) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { nav.openNote(d, l) }
      }
    default: break
    }
  }
}

struct MessageView: View {
  @EnvironmentObject var store: Store
  var body: some View {
    VStack(spacing: 16) {
      Spacer()
      VStack(spacing: 4) {
        switch store.status {
        case .error(let t, let x):
          Text(t).font(.d(18, 500)).foregroundColor(C.fg)
          Text(x).font(.b(15)).foregroundColor(C.muted).multilineTextAlignment(.center)
        default:
          ProgressView().padding(.bottom, 8)
          Text("Получаем расписание").font(.b(15)).foregroundColor(C.muted)
        }
      }
      .frame(maxWidth: .infinity).padding(.vertical, 40).padding(.horizontal, 12).card()
      if case .error = store.status {
        Button { Haptic.tap(); Task { await store.fetch(force: true) } } label: {
          Text("Повторить").font(.b(15, 600)).frame(maxWidth: .infinity).padding(14).card(14)
        }.buttonStyle(Press())
      }
      Spacer()
    }
    .padding(16).frame(maxWidth: 560).frame(maxWidth: .infinity).background(C.bg.ignoresSafeArea())
    .toolbar(.hidden, for: .navigationBar)
  }
}

// Свайп назад от края экрана работает и со скрытой системной шапкой
extension UINavigationController: UIGestureRecognizerDelegate {
  override open func viewDidLoad() {
    super.viewDidLoad()
    interactivePopGestureRecognizer?.delegate = self
  }
  public func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}

// Панель навигации спрятана, а с ней iOS отключает свайп от левого края.
// Возвращаем его: свайп работает, когда есть куда вернуться.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
  override open func viewDidLoad() {
    super.viewDidLoad()
    interactivePopGestureRecognizer?.delegate = self
  }
  public func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
    viewControllers.count > 1
  }
  public func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
    g == interactivePopGestureRecognizer
  }
}

// Свайп от левого края закрывает полноэкранный экран (редактор)
struct EdgeBack: ViewModifier {
  let action: () -> Void
  func body(content: Content) -> some View {
    content.overlay(alignment: .leading) {
      Color.clear.frame(width: 22).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 12).onEnded { v in
          if v.translation.width > 70 && abs(v.translation.height) < 80 { Haptic.tap(); action() }
        })
    }
  }
}
extension View { func edgeBack(_ a: @escaping () -> Void) -> some View { modifier(EdgeBack(action: a)) } }
