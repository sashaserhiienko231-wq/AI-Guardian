# Design system

Every screen of the application is made of the parts described here. A screen imports only
`lib/app/design_system.dart`; the parts themselves are in `lib/design`.

## Rules

- **Truth first.** A colour, a number, or a state on the screen comes from a real check. What
  is not known is called unknown. Nothing is filled with sample data.
- **One loud thing per screen.** One main button, one large result. Everything else is quiet.
- **Colour means something.** Blue can be used, teal is confirmed, blue-grey is unknown, amber
  is a warning, red is a threat. A state always has an icon and a word besides its colour.
- **Depth from surfaces, not from glow.** The dark theme builds depth from lighter surfaces, the
  light one from white surfaces with soft shadows. There are no gradients.
- **Related facts share a card.** Several figures are cells of one card with hairlines, not a
  row of equal cards.

## Values (`tokens.dart`, `theme.dart`, `motion.dart`)

| Colour | Dark | Light | Used for |
| --- | --- | --- | --- |
| `canvas` | `#070B15` | `#ECF0F7` | Sidebar and title bar |
| `background` | `#0A0F1B` | `#F6F8FC` | Pages |
| `surface` | `#101727` | `#FFFFFF` | Cards |
| `raised` | `#182136` | `#EFF3F9` | Fields, chosen and hovered items |
| `overlay` | `#141C2F` | `#FFFFFF` | Menus and dialogs |
| `outline`, `outlineStrong` | `#1F2A42`, `#3A4A69` | `#DFE6F0`, `#A9B7CC` | Hairlines, edges of controls |
| `text`, `muted`, `faint` | `#EAF0FA`, `#A6B3CB`, `#8493B0` | `#0F1828`, `#465369`, `#5F6D85` | Text, explanations, captions |
| `primary` | `#2E6BEA` | `#1F5EDC` | Main buttons, with white text |
| `accent` | `#82AEFF` | `#1B56CB` | Links, active icons, focus |
| `success` | `#36D1BD` | `#066B61` | Confirmed |
| `neutral` | `#97A8C8` | `#51607B` | Unknown, switched off |
| `warning` | `#F0B550` | `#8A5000` | Doubtful |
| `danger` | `#F47C86` | `#B3253A` | Threat |

The themes are chosen separately; the light one is not an inversion of the dark one. A part of
the interface never names a colour itself: it takes `context.palette` or a `Tone`.

- **Text:** Inter for reading, Inter Display from 18 px, JetBrains Mono for addresses, paths,
  and codes (`.mono`). Figures that change use digits of equal width (`.digits`). The smallest
  text has 12 px.
- **Distances:** 4, 8, 12, 16, 20, 28 (`GuardianSpace`). **Corners:** 6, 9, 14
  (`GuardianRadius`).
- **Controls:** 38 px high with a pointer, 48 px on a touch screen (`GuardianTheme`).
- **Movement:** 130 ms for a reaction, 220 ms for a change, 650 ms for a figure that grows.
  `Motion.of` returns zero when the person or the system asks for less movement.
- **Layout:** below 820 px the navigation is at the bottom, from 1100 px the sidebar shows its
  texts (`GuardianBreak`).

## Systems

The design is the same everywhere. These parts follow the system:

| System | What differs |
| --- | --- |
| Android, iPhone | Navigation at the bottom, large controls, the camera opens at once. The back gesture of Android and the swipe from the left edge of an iPhone lead to the overview |
| iPad, Chromebook | The sidebar appears as soon as the window is wide enough, with large controls on a touch screen |
| Windows, Linux | Title bar in the colour of the theme, compact controls for a pointer, Ctrl with a digit opens a page |
| macOS | The same with Command. The menu bar of the system opens every page and edits text: `lib/app/mac_menu.dart` |
| Browser | Layout by the width of the window, controls by the kind of device; text fields and links behave as on every page |

Lengths of an animation come from `Motion`. `AnimatedSize` takes `Motion.ofSize`: Flutter breaks its
layout when it gets no time at all, which happens to everybody who switched animations off.

## Parts

| File | Parts |
| --- | --- |
| `controls.dart` | `PrimaryButton`, `SecondaryButton`, `AppIconButton`, `AppTextField`, `SearchField`, `AppDropdown`, `AppSegments`, `AppSwitchRow`, `BusyIndicator` |
| `surfaces.dart` | `SecurityCard`, `InsetPanel`, `IconTile`, `SectionHeader`, `MetricCard`, `CellGrid`, `CardGrid`, `SplitLayout`, `Disclosure`, `FactRow` |
| `feedback.dart` | `StatusBadge`, `NotificationCard`, `EmptyState`, `ErrorState`, `LoadingState`, `ProgressSteps`, `ConfirmDialog`, `confirmAction`, `showGuardianPanel`, `showNotice` |
| `data.dart` | `AppDataTable`, `ThreatIndicator`, `RiskScoreIndicator`, `ScoreRing`, `SettingsSection`, `SettingsRow` |
| `charts.dart` | `ChartCard`, `ColumnChart`, `TrendChart`, `BarList`, `LegendItem` |
| `page.dart`, `navigation.dart` | `PageScaffold`, `PageHeading`, `NavigationItem`, `CountBadge` |
| `shield.dart` | `ShieldEmblem` with six states, `BrandMark` |
| `motion.dart` | `Reveal`, `SwitchReveal`, `PressScale`, `AnimatedCount`, `AnimatedBar` |

A page is a `PageScaffold` with a title, one sentence, and its actions. Its title is the same as
in the navigation (`lib/app/destinations.dart`). A page shows one of four states: content,
`LoadingState` in the shape of the content, `EmptyState` with the next step, or `ErrorState`
with the reason and a way to repeat. Something that cannot be undone goes through
`confirmAction`, where Enter chooses the harmless answer.

Charts have one axis, thin marks, a legend from two series on, and the values as text for screen
readers. The colours of a series do not change with a filter.

## Accessibility

Tests keep these rules:

- every text colour has a contrast of at least 4.5 : 1 on every surface, also on its own tint
  (`interface_test.dart`)
- every control has a name and at least 48 px on a phone or 24 px with a pointer, on every page
  and in every state (`screens_test.dart`)
- all pages can be opened with the keyboard alone; Ctrl with a digit opens them directly
- no text is cut off and no word is torn apart, also on a 360 px wide phone with a text size of
  130 % (`screens_test.dart`); a button grows with its text, a badge wraps
- the layouts fit windows from 900 px to 2560 px (`widget_test.dart`)

To look at every page and state in both themes, save them as pictures:

```powershell
flutter test test/screens_test.dart --dart-define=PICTURES=<folder>
```

## Adding an icon

1. Choose an icon at [lucide.dev](https://lucide.dev/icons) and find its number in
   `font/codepoints.json` of the `lucide-static` package.
2. Add one line to `lib/design/icons.dart`.

`assets/fonts/Lucide.ttf` is `font/lucide.ttf` of `lucide-static` 1.96.0 without changes. If an
icon stays empty, it is newer than this file: replace the file. The Android release holds only
the icons that are used; on the desktop systems Flutter keeps the whole file of 1 MB.

## Origin

| Part | Source | Licence |
| --- | --- | --- |
| Inter, Inter Display | [google/fonts](https://github.com/google/fonts/tree/main/ofl/inter) | SIL Open Font License 1.1 |
| JetBrains Mono | [google/fonts](https://github.com/google/fonts/tree/main/ofl/jetbrainsmono) | SIL Open Font License 1.1 |
| Lucide | [lucide.dev](https://lucide.dev) | ISC, partly MIT |

The text fonts are cut to Latin, Cyrillic, and punctuation. The licences are in `assets/fonts`
and in the application under Settings, About, Licences.
