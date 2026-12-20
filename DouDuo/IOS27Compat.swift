// SDK 26 编译兼容层。
// 源码里引用了 iOS 27.1 才有的 SwiftUI API，但相关分支都包在 #available(iOS 27.1, *) 里，
// 在 iOS 17 设备上永远不会执行；这里只提供同名占位，让 Xcode 26 能编译通过。
import SwiftUI

enum DYCompatReservedKind { case division, occlusion }

enum DYCompatLayoutDirectionBehavior { case fixed }

struct DYCompatReservedRegion {
    let frame: CGRect
    let isActive: Bool
}

extension GeometryProxy {
    func reservedRegions(kind: DYCompatReservedKind) -> [DYCompatReservedRegion] { [] }
    func reservedRegions(kind: DYCompatReservedKind,
                         layoutDirectionBehavior: DYCompatLayoutDirectionBehavior) -> [DYCompatReservedRegion] { [] }
}

extension EnvironmentValues {
    var toolbarVerticalEdge: HorizontalEdge? {
        get { nil }
        set { _ = newValue }
    }
}
