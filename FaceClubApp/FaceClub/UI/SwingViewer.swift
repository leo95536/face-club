import SwiftUI

/// 스윙 하나를 3D 잔상으로: 위에 몇 번째·시각·임팩트·예측, ◀ ▶로 앞뒤 스윙 (일지에서 점을 눌렀을 때)
struct SwingViewer: View {
    @Environment(AppModel.self) private var m
    let list: [PSwing]
    @Binding var index: Int
    var height: CGFloat = 330
    /// 한 화면 시안 — 비교용, 결정 후 하나로
    private var compact: Bool {
        #if DEBUG
        UserDefaults.standard.string(forKey: "debug.sheet3d") == "compact"
        #else
        false
        #endif
    }

    var body: some View {
        if list.isEmpty {
            Text("스윙이 없어요").foregroundStyle(C.gray).frame(maxWidth: .infinity, minHeight: height)
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        let store = m.store
        let i = max(0, min(list.count - 1, index))
        let s = list[i]
        let k = FaceClass(s.imp)
        let masked = store.masked(s)
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { index = i - 1 } label: { Image(systemName: "chevron.left").roundIcon() }.disabled(i == 0).opacity(i == 0 ? 0.3 : 1)
                Spacer()
                VStack(spacing: 2) {
                    Text("\(i + 1) / \(list.count) · \(Fmt.hm(s.t))").font(.caption).foregroundStyle(C.gray).monospacedDigit()
                    if masked {
                        Label("숨긴 결과", systemImage: "eye.slash").font(.headline).foregroundStyle(C.gray)
                    } else {
                        HStack(spacing: 6) {
                            Text(Fmt.deg(s.imp)).font(.num(22, .bold)).foregroundStyle(k.color).fixedSize()
                            Text(k.name).font(.headline).foregroundStyle(k.color).fixedSize()
                            if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
                                Image(systemName: p == k ? "checkmark.circle.fill" : "xmark.circle").font(.caption).foregroundStyle(p == k ? C.green : C.gray)
                            }
                            if s.star { Image(systemName: "star.fill").font(.caption).foregroundStyle(C.gold) }
                            if compact {
                                let isBase = store.data.set.base == s.id
                                Button { store.setBase(s.id) } label: {
                                    Image(systemName: isBase ? "pin.fill" : "pin").font(.subheadline).foregroundStyle(isBase ? C.gold : C.gray)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(isBase ? "기준 스윙 해제" : "기준 스윙으로")
                            }
                        }
                    }
                }
                Spacer()
                Button { index = i + 1 } label: { Image(systemName: "chevron.right").roundIcon() }.disabled(i >= list.count - 1).opacity(i >= list.count - 1 ? 0.3 : 1)
            }
            // 스윙 메모: 여기서 언제든 적고 고침 (레오 11/30 A). 넘길 때마다 그 스윙 것으로
            if !compact { ExpMemoField(swingId: s.id, initial: store.swing(s.id)?.memo ?? s.memo).id(s.id) }
            if !masked && !compact {   // 기준 스윙 고르기 (일지의 "모든 스윙"을 없애며 여기로, 11/30)
                let isBase = store.data.set.base == s.id
                HStack {
                    Button { store.setBase(s.id) } label: {
                        Label(isBase ? "기준 스윙 해제" : "기준 스윙으로", systemImage: isBase ? "pin.slash" : "pin")
                    }
                    .buttonStyle(PillButtonStyle())
                    Spacer()
                }
            }
            if masked {
                Text("연습을 마치면 볼 수 있어요").font(.subheadline).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, minHeight: height).background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            } else if let f = store.film(of: s) {
                GhostPanel(film: f, id: s.id, height: compact ? 300 : height, compact: compact)
            } else {
                Text("3D 기록이 없는 스윙이에요").font(.subheadline).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, minHeight: height).background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            }
            if compact { ExpMemoField(swingId: s.id, initial: store.swing(s.id)?.memo ?? s.memo).id(s.id) }
        }
    }
}
