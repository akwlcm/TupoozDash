// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI
import UIKit

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

struct WhatsNewOverlayView: View {
    @Environment(\.openURL) private var openURL

    let release: WhatsNewRelease
    let selectedTheme: DashboardTheme
    let onSelectTheme: (DashboardTheme) -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()
                .onTapGesture {
                    onDismiss()
                }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow

                    if !release.authorWorks.isEmpty {
                        communityThanksCard
                    }

                    if !release.features.isEmpty {
                        featuresSection
                    }

                    bugfixStrip

                    Button(action: onDismiss) {
                        Text("我知道了")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(DS.accent)
                            .foregroundStyle(DS.onAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(DS.border, lineWidth: 1)
                )
                .padding(.horizontal, 20)
                .padding(.vertical, 36)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DS.accent.opacity(0.16))
                    .frame(width: 40, height: 40)
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DS.accentText)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(release.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(release.versionBadge)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(DS.accentText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(DS.accent.opacity(0.14))
                        .clipShape(Capsule())
                        .fixedSize()
                }
                Text(release.subtitle)
                    .font(.footnote)
                    .foregroundStyle(DS.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DS.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(DS.surfaceHigh)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    private var communityThanksCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "heart.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.purple)
                Text("特别感谢 · 社区作者")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.purple)
            }

            ForEach(release.authorWorks) { item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(item.author)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.textPrimary)

                        if let urlString = item.sanitizedAuthorURL, let url = URL(string: urlString) {
                            Button {
                                openURL(url)
                            } label: {
                                HStack(spacing: 3) {
                                    Text("GitHub")
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DS.purple)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(DS.purple.opacity(0.14))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                    }

                    Text(item.thanks)
                        .font(.footnote)
                        .foregroundStyle(DS.textPrimary.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 8) {
                        ForEach(item.works) { work in
                            workRow(work)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.purple.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                .stroke(DS.purple.opacity(0.32), lineWidth: 1)
        )
    }

    private func workRow(_ work: WhatsNewWorkItem) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(DS.purple)
                .frame(width: 6, height: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(work.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.textPrimary)
                Text(work.summary)
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if let theme = work.theme {
                if theme == selectedTheme {
                    Text("使用中")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DS.green)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(DS.green.opacity(0.14))
                        .clipShape(Capsule())
                } else {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onSelectTheme(theme)
                    } label: {
                        Text("用这套")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.accentText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(DS.accent.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous)
                .stroke(DS.border, lineWidth: 1)
        )
    }

    private var featuresSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("新功能")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.textPrimary)

            VStack(alignment: .leading, spacing: 11) {
                ForEach(release.features) { feature in
                    let style = featureIconStyle(feature.icon)
                    HStack(alignment: .top, spacing: 11) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(style.tint.opacity(0.15))
                                .frame(width: 30, height: 30)
                            Image(systemName: style.symbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(style.tint)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(feature.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DS.textPrimary)
                            Text(feature.summary)
                                .font(.footnote)
                                .foregroundStyle(DS.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private var bugfixStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .font(.caption)
                .foregroundStyle(DS.textTertiary)
            Text(release.bugfixSummary)
                .font(.footnote)
                .foregroundStyle(DS.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.surfaceHigh)
        .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
    }

    private func featureIconStyle(_ icon: WhatsNewFeatureIcon) -> (symbol: String, tint: Color) {
        switch icon {
        case .bolt:
            return ("bolt.fill", DS.purple)
        case .palette:
            return ("paintpalette.fill", DS.accentText)
        case .battery:
            return ("battery.75percent", DS.green)
        case .sun:
            return ("sun.max.fill", DS.amber)
        case .navigation:
            return ("location.north.line.fill", DS.blue)
        case .bluetooth:
            return ("antenna.radiowaves.left.and.right", DS.blue)
        case .cloud:
            return ("cloud.rain.fill", DS.accentText)
        case .sparkles:
            return ("sparkles", DS.purple)
        }
    }
}
#endif
