import SwiftUI

/// 스윙 하나를 3D 잔상으로: 위에 몇 번째·시각·임팩트·예측, ◀ ▶로 앞뒤 스윙 (일지에서 점을 눌렀을 때)
struct SwingViewer: View {
    @Environment(AppModel.self) private var m
    let list: [PSwing]
    @Binding var index: Int
    var height: CGFloat = 330

    var body: some View {
        let store = m.store
        let i = max(0, min(list.count - 1, index))
        let s = list[i]
        let k = FaceClass(s.imp)
        let masked = store.masked(s)
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { index = i - 1 } label: { Image(systemName: "chevron.left").font(.title3.bold()).frame(width: 44, height: 44) }
                    .buttonStyle(.bordered).disabled(i == 0)
                Spacer()
                VStack(spacing: 2) {
                    Text("스윙 #\(i + 1) / \(list.count) · \(Fmt.hm(s.t))").font(.caption).foregroundStyle(C.gray)
                    if masked {
                        Text("🙈 숨긴 결과").font(.headline).foregroundStyle(C.gray)
                    } else {
                        HStack(spacing: 6) {
                            Text(Fmt.deg(s.imp)).font(.title3.weight(.black)).foregroundStyle(k.color).fixedSize()
                            Text(k.name).font(.headline).foregroundStyle(k.color).fixedSize()
                            if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
                                Text(p == k ? "예측 ✓" : "예측 \(p.name)").font(.caption.bold()).foregroundStyle(p == k ? C.green : C.gray).fixedSize()
                            }
                            if s.star { Text("★").foregroundStyle(C.gold).fixedSize() }
                        }
                    }
                }
                Spacer()
                Button { index = i + 1 } label: { Image(systemName: "chevron.right").font(.title3.bold()).frame(width: 44, height: 44) }
                    .buttonStyle(.bordered).disabled(i >= list.count - 1)
            }
            if masked {
                Text("이 스윙은 결과를 숨겼어요. 실험을 확인하면 볼 수 있어요.").font(.subheadline).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, minHeight: height).background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            } else if let f = store.film(of: s) {
                GhostPanel(film: f, id: s.id, height: height)
            } else {
                Text("이 스윙은 3D 기록이 없어요 (웹에서 가져왔거나 예전 기록)").font(.subheadline).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, minHeight: height).background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            }
            if !s.memo.isEmpty {
                Text("“\(s.memo)”").font(.footnote).foregroundStyle(Color(hex: 0xAAAABB)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
