import SwiftUI
import UIKit

// MARK: - iOS 18 ScrollPhase 回退

enum DDScrollPhase: Equatable {
    case idle
    case interacting
    case decelerating
    case animating
}

@available(iOS 18.0, *)
extension DDScrollPhase {
    init(_ phase: ScrollPhase) {
        switch phase {
        case .idle: self = .idle
        case .interacting: self = .interacting
        case .decelerating: self = .decelerating
        case .animating: self = .animating
        @unknown default: self = .idle
        }
    }
}

extension View {
    @ViewBuilder
    func ddOnScrollPhaseChange(_ action: @escaping (_ oldPhase: DDScrollPhase, _ newPhase: DDScrollPhase) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollPhaseChange { old, new in
                action(DDScrollPhase(old), DDScrollPhase(new))
            }
        } else {
            self.background(DDScrollPhaseProbe(action: action))
        }
    }
}

struct DDScrollPhaseProbe: UIViewRepresentable {
    let action: (DDScrollPhase, DDScrollPhase) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        context.coordinator.action = action
        uiView.coordinator = context.coordinator
        uiView.attach()
    }

    final class Coordinator: NSObject {
        var action: (DDScrollPhase, DDScrollPhase) -> Void
        private var last: DDScrollPhase = .idle

        init(action: @escaping (DDScrollPhase, DDScrollPhase) -> Void) {
            self.action = action
        }

        func emit(_ phase: DDScrollPhase) {
            guard phase != last else { return }
            let old = last
            last = phase
            DispatchQueue.main.async { [weak self] in
                self?.action(old, phase)
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began, .changed:
                emit(.interacting)
            case .ended, .cancelled, .failed:
                emit(.idle)
            default:
                break
            }
        }
    }

    final class ProbeView: UIView {
        weak var coordinator: Coordinator?
        private weak var hooked: UIScrollView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attach()
        }

        func attach() {
            guard let coordinator, hooked == nil else { return }
            if let scrollView = ancestorScrollView() ?? nearestScrollView() {
                hook(scrollView, coordinator)
            }
        }

        private func ancestorScrollView() -> UIScrollView? {
            var node: UIView? = superview
            while let current = node {
                if let scrollView = current as? UIScrollView { return scrollView }
                node = current.superview
            }
            return nil
        }

        private func nearestScrollView() -> UIScrollView? {
            var root: UIView = self
            while let parent = root.superview { root = parent }
            let center = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: root)
            return ProbeView.findScrollView(in: root, point: center)
        }

        private static func findScrollView(in view: UIView, point: CGPoint) -> UIScrollView? {
            for subview in view.subviews.reversed() {
                if let found = findScrollView(in: subview, point: point) { return found }
                if let scrollView = subview as? UIScrollView {
                    let local = scrollView.convert(point, from: view)
                    if scrollView.bounds.contains(local) { return scrollView }
                }
            }
            return nil
        }

        private func hook(_ scrollView: UIScrollView, _ coordinator: Coordinator) {
            guard hooked !== scrollView else { return }
            hooked?.panGestureRecognizer.removeTarget(coordinator, action: #selector(Coordinator.handlePan(_:)))
            scrollView.panGestureRecognizer.addTarget(coordinator, action: #selector(Coordinator.handlePan(_:)))
            hooked = scrollView
        }
    }
}
