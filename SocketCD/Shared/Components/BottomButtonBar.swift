//
//  BottomButton.swift
//  SocketCD
//
//  Created by Justin Risner on 12/11/26.
//

import SwiftUI

struct BottomButtonBar<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var hasBottomSafeArea = true

    var body: some View {
        VStack(spacing: 10) {
            content()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, hasBottomSafeArea ? 0 : 30)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.safeAreaInsets.bottom > 0
        } action: { hasInset in
            hasBottomSafeArea = hasInset
        }
    }
}

struct BottomButton: View {
    enum Style {
        /// `.glassProminent` on iOS 26+, `.borderedProminent` on earlier iOS versions
        case prominent
        /// `.glass` on iOS 26+, `.bordered` on earlier iOS versions
        case bordered
        /// `.borderless` on all iOS versions
        case borderless
    }

    let title: LocalizedStringKey
    let style: Style
    let role: ButtonRole?
    let action: () -> Void

    init(
        _ title: LocalizedStringKey,
        style: Style = .prominent,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.style = style
        self.role = role
        self.action = action
    }

    var body: some View {
        styledButton
            .controlSize(.large)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var styledButton: some View {
        let button = Button(role: role, action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: 300)
        }

        switch style {
        case .prominent:
            if #available(iOS 26.0, *) {
                button.buttonStyle(.glassProminent)
            } else {
                button.buttonStyle(.borderedProminent)
            }
        case .bordered:
            if #available(iOS 26.0, *) {
                button.buttonStyle(.glass)
            } else {
                button.buttonStyle(.bordered)
            }
        case .borderless:
            button.buttonStyle(.borderless)
        }
    }
}



