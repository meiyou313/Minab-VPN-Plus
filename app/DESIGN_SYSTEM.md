# Minab VPN Plus — Design System

Tokens, theme, and shared components live in `lib/ui/design_system.dart`.
Pages must use them instead of inventing one-off colors, radii, or durations.
The app uses the vendored `package:material_ui/material_ui.dart` fork, never
`package:flutter/material.dart` — the two `ThemeData` types are incompatible.

## Palette

Seed violet **#5B5BD6** in both themes (`ColorScheme.fromSeed`); everything
else derives from it. Status colors, download/upload colors, and the
`Midnight` palette in `widgets.dart` are unchanged — tests depend on them.

| Token | Light | Dark |
| --- | --- | --- |
| Primary | #5B5BD6 | #8B8CFF (lightened) |
| Scaffold | #F4F4F9 | #0D0E14 |
| Surface | #FFFFFF | #17181F |
| Surface container | seed default | #1F2029 |
| On surface | #17181F | #FFFFFF |
| Aurora teal | #00A3A8 | #00C2C7 |

## Gradients (`MinabGradients`)

- `primary()` — violet → teal, left to right; borders and accents.
- `auroraConnected(brightness)` — violet → teal; the connected state.
- `hero(brightness)` — the home-page wash. Light: soft violet/teal tints over
  the scaffold. Dark: deep navy #1A2150 → #070A18 with violet/teal glow stops.

## Typography

Inter for Latin, Vazirmatn for Persian/Arabic (`languageFont()` in
`widgets.dart`); other languages keep platform typography.

| Style | Size / weight | Notes |
| --- | --- | --- |
| Display | 32 / 700, tight (1.1) | Hero numbers |
| Headline | 24 / 700 | Page titles |
| Title | 18 / 600 | Card + section titles |
| Body | 15 / 400 | Default text |
| Label | 13 / 600 | Buttons, captions |

Body and label styles use tabular figures, so numbers never jump as they
change (speeds, data totals).

## Spacing, radii, motion

- Spacing (`MinabSpacing`): xs 4, sm 8, md 12, lg 16, xl 24, xxl 32.
- Radii (`MinabRadii`): card 20, sheet 28 (top), button 16, pill 999.
- Motion (`MinabMotion`): fast 150ms, medium 250ms, slow 400ms;
  `Curves.easeOutCubic` generally, `elasticOut` for press springs.
- Respect `MediaQuery.disableAnimationsOf`: looping and entrance animations
  are skipped when it is true (see `MinabSkeleton`, `MinabStagger`).

## Components

| Component | Use |
| --- | --- |
| `MinabCard` | Content card, radius 20, 1px outlineVariant border at 0.5 alpha, no elevation. `gradientBorder: true` for the violet→teal border; `onTap` for a tappable card with a clipped ink splash. |
| `MinabSectionHeader` | Section heading: icon in a tinted rounded square + title (titleMedium, 600) + optional subtitle and trailing widget. |
| `MinabPrimaryButton` | Filled, radius 16, min height 52, press-scale 0.96. `loading` swaps the icon for a spinner and disables the button. `expanded` stretches full width. |
| `MinabGhostButton` | Outlined, same sizing/press-scale; no loading state. |
| `MinabSkeleton` / `MinabSkeletonRow` | Pulsing placeholder (1.2s loop, `surfaceContainerHighest`); the row is an avatar block + two lines for list loading. |
| `MinabEmptyState` | Centered 64px tinted-circle icon + title + optional subtitle/action. |
| `MinabErrorState` | Same layout with the error color/icon and an optional retry button (`retryLabel` defaults to "Retry"). |
| `MinabStagger` | `widget.staggerIn(index)` — fade + slide up from 15%, 45ms stagger per index, 350ms. No-op when animations are disabled. |
| `MinabPageTransitions` | `fadeSlide(page)` — fade + 24px rise, 300ms easeOutCubic; `fade(page)` — plain fade, 250ms. |

## Theme (`MinabTheme.light/dark(locale)`)

Full `ThemeData`: seeded color scheme with the overrides above, the text
scale, card radius 20, pill-indicator navigation bar, navigation rail with
15.5pt labels (700 selected / 600 unselected), dialogs and bottom sheets at
radius 28 (sheets show a drag handle), switches, segmented buttons,
floating snack bars at radius 16, filled inputs at radius 16, and list
tiles with 16px horizontal padding.

## Do / Don't

- Do use `MinabCard`, `MinabPrimaryButton`, and the spacing/radius tokens.
- Do keep numbers in body/label styles so tabular figures apply.
- Don't hard-code a color, radius, or duration in a page — add a token.
- Don't touch `StatusColors`, `downloadColor`, `uploadColor`, or `Midnight`.
- Don't import `package:flutter/material.dart` anywhere in this app.
- Don't animate when `MediaQuery.disableAnimationsOf(context)` is true.
