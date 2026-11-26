pragma ComponentBehavior: Bound

// Bar popout. With barStyle "rings" it shows the hovered provider: every
// usage window it reports, with a live reset countdown, plus pace and credit
// lines when the CLI supplies them. With barStyle "single" (one icon in the
// bar) it lists every visible provider, each window on two lines.
// Installed as modules/bar/popouts/CodexUsagePopout.qml, registered as "codexusage".

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.bar.components

Item {
    id: root

    readonly property bool single: CodexUsageService.barStyle === "single"

    // A definite width has to come from outside the layout: a ColumnLayout
    // recomputes its own implicitWidth from its children, so assigning it
    // here would be overwritten and one long unwrapped line — a provider
    // error — would stretch the popout across the screen. This Item pins
    // the width and the layout inherits it, so children wrap and elide.
    // There is no popout width token; the network popout's is the closest.
    implicitWidth: Tokens.sizes.bar.networkWidth
    implicitHeight: layout.implicitHeight

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top

        spacing: Tokens.spacing.small

        // --- "single": a title row, then one section per provider ---
        RowLayout {
            Layout.fillWidth: true
            visible: root.single
            spacing: Tokens.spacing.small

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("AI usage")
                    font: Tokens.font.title.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: CodexUsageService.loading ? qsTr("Refreshing…") : CodexUsageService.stale ? qsTr("Cached data") : ""
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                icon: "refresh"
                type: IconButton.Tonal
                disabled: CodexUsageService.loading
                onClicked: CodexUsageService.refresh()
            }
        }

        Repeater {
            model: root.single ? CodexUsageService.visibleProviders : []

            ProviderSection {
                required property var modelData
                required property int index

                Layout.fillWidth: true
                provider: modelData
                compact: true
                showDivider: true
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.single && CodexUsageService.visibleProviders.length === 0
            text: CodexUsageService.loading ? qsTr("Fetching usage…") : (CodexUsageService.lastError || qsTr("No provider data"))
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
        }

        // --- "rings": the hovered provider only, as before ---
        ProviderSection {
            Layout.fillWidth: true
            visible: !root.single
            provider: CodexUsageService.focused
            compact: false
            showDivider: false
        }
    }

    component ProviderSection: ColumnLayout {
        id: section

        property var provider: null
        property bool compact: false
        property bool showDivider: false

        readonly property bool failed: (provider?.error ?? null) !== null
        readonly property real percent: {
            const v = provider?.maxPercent;
            return typeof v === "number" ? v : 0;
        }
        readonly property color accent: failed ? Colours.palette.m3outline : section.levelColour(percent)

        // Antigravity reports a 5-hour and a weekly window per model pool
        // (Gemini, Claude/GPT), plus a duplicate "Current session" of the
        // 5-hour one, and pools never used come back with an epoch reset. Show
        // just one 5-hour and one weekly row, each from the busiest pool
        // (preferring a real reset time on a tie). Other providers are untouched.
        function displayWindows(p: var): var {
            const all = p?.windows ?? [];
            if (p?.id !== "antigravity")
                return all;
            const realReset = w => !!w.resetsAt && new Date(w.resetsAt).getTime() > 86400000;
            const pick = (mins, label) => {
                const ws = all.filter(w => w.windowMinutes === mins);
                if (ws.length === 0)
                    return null;
                const best = ws.reduce((a, b) => {
                    const ua = a.usedPercent ?? 0;
                    const ub = b.usedPercent ?? 0;
                    if (ua !== ub)
                        return ub > ua ? b : a;
                    return !realReset(a) && realReset(b) ? b : a;
                });
                return Object.assign({}, best, {
                    label: label
                });
            };
            const merged = [pick(300, qsTr("5-hour")), pick(10080, qsTr("Weekly"))].filter(w => w !== null);
            return merged.length > 0 ? merged : all;
        }

        function levelColour(p: real): color {
            return p >= 90 ? Colours.palette.m3error : p >= 70 ? Colours.palette.m3tertiary : Colours.palette.m3primary;
        }

        // Turns a reset timestamp into "Resets in 51 min". Falls back to the
        // provider's own wording, which for some providers is a whole sentence
        // and is therefore shown unprefixed.
        function resetText(w: var): string {
            if (w?.resetsAt) {
                const ms = new Date(w.resetsAt).getTime() - Time.date.getTime();
                if (!isNaN(ms) && ms > 0) {
                    const mins = Math.round(ms / 60000);
                    if (mins < 60)
                        return qsTr("Resets in %1 min").arg(Math.max(1, mins));
                    const hours = Math.round(mins / 60);
                    if (hours < 24)
                        return qsTr("Resets in %1 h").arg(hours);
                    return qsTr("Resets in %1 d").arg(Math.round(hours / 24));
                }
            }
            const desc = w?.resetDescription ?? "";
            if (!desc)
                return "";
            return desc.length > 24 ? desc : qsTr("Resets %1").arg(desc);
        }

        spacing: section.compact ? Tokens.spacing.extraSmall : Tokens.spacing.small

        StyledRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            Layout.bottomMargin: Tokens.spacing.extraSmall
            visible: section.showDivider
            implicitHeight: 1
            color: Colours.palette.m3outlineVariant
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Loader {
                id: logo

                Layout.alignment: Qt.AlignVCenter
                active: CodexUsageService.useProviderLogos && !section.failed && (section.provider?.id ?? "") !== ""
                asynchronous: true

                sourceComponent: Image {
                    source: CodexUsageService.iconFor(section.provider.id)
                    sourceSize.width: Tokens.font.icon.medium.pointSize * (section.compact ? 1.3 : 1.6)
                    sourceSize.height: Tokens.font.icon.medium.pointSize * (section.compact ? 1.3 : 1.6)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                    visible: status === Image.Ready

                    layer.enabled: true
                    layer.effect: MultiEffect {
                        colorization: 1
                        colorizationColor: section.accent
                        brightness: 1
                    }
                }
            }

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                visible: !logo.active || ((logo.item as Image)?.status ?? Image.Null) !== Image.Ready
                text: section.failed ? "cloud_off" : "smart_toy"
                color: section.accent
                fontStyle: section.compact ? Tokens.font.icon.small : Tokens.font.icon.medium
                fill: 1
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!section.provider)
                            return qsTr("CodexBar");
                        return section.compact ? section.provider.name : qsTr("%1 Usage").arg(section.provider.name);
                    }
                    font: section.compact ? Tokens.font.body.medium : Tokens.font.title.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!section.provider)
                            return CodexUsageService.lastError || qsTr("Waiting for usage data");
                        if (section.failed)
                            return section.provider.error;
                        const plan = section.provider.plan ? section.provider.plan.charAt(0).toUpperCase() + section.provider.plan.slice(1) : qsTr("Account");
                        return section.provider.stale ? qsTr("%1 · cached").arg(plan) : qsTr("%1 · live").arg(plan);
                    }
                    color: section.provider?.stale ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                    maximumLineCount: section.failed ? 4 : 1
                    elide: Text.ElideRight
                }
            }

            // "single": the provider's headline number on the right.
            StyledText {
                Layout.alignment: Qt.AlignVCenter
                visible: section.compact && !section.failed && section.provider !== null
                text: `${Math.round(section.percent)}%`
                color: section.accent
                font: Tokens.font.title.small
            }

            // "rings": refresh lives on the provider header, as before.
            IconButton {
                Layout.alignment: Qt.AlignVCenter
                visible: !section.compact
                icon: "refresh"
                type: IconButton.Tonal
                disabled: CodexUsageService.loading
                onClicked: CodexUsageService.refresh()
            }
        }

        Repeater {
            model: section.displayWindows(section.provider)

            ColumnLayout {
                id: window

                required property var modelData
                readonly property real used: window.modelData.usedPercent ?? 0

                Layout.fillWidth: true
                Layout.topMargin: section.compact ? 0 : Tokens.spacing.extraSmall
                spacing: Tokens.spacing.extraSmall / 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: window.modelData.label
                        font: section.compact ? Tokens.font.body.small : Tokens.font.body.medium
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: {
                            const reset = section.resetText(window.modelData);
                            if (!section.compact)
                                return reset;
                            const pct = `${Math.round(window.used)}%`;
                            return reset ? `${pct} · ${reset}` : pct;
                        }
                        visible: text.length > 0
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                StyledProgressBar {
                    Layout.fillWidth: true
                    implicitHeight: section.compact ? Math.max(2, Math.round(Tokens.padding.small / 2)) : Tokens.padding.small
                    value: window.used / 100
                    fgColour: section.levelColour(window.used)
                }

                StyledText {
                    visible: !section.compact
                    text: qsTr("%1% Used").arg(Math.round(window.used))
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            visible: text.length > 0
            text: section.provider?.pace ?? ""
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        StyledText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: {
                const parts = [];
                if (typeof section.provider?.credits === "number")
                    parts.push(qsTr("Credits: %1").arg(section.provider.credits));
                if (typeof section.provider?.resetCredits === "number")
                    parts.push(qsTr("Reset credits: %1").arg(section.provider.resetCredits));
                return parts.join(" · ");
            }
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }

        StyledText {
            Layout.fillWidth: true
            visible: section.displayWindows(section.provider).length === 0
            text: section.failed ? qsTr("No usage to show") : CodexUsageService.loading ? qsTr("Fetching usage…") : qsTr("No usage windows reported")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
        }
    }
}
