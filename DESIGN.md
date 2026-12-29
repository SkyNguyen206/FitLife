---
name: FitLife
description: A shared forest-and-warm-neutral visual system for fitness, wellness, and operations.
colors:
  primary: "#153B35"
  forest-deep: "#102F2A"
  forest-soft: "#2B5649"
  neutral-bg: "#F7F5EF"
  surface: "#FFFEFB"
  surface-soft: "#EEEAE0"
  ink: "#1B2924"
  muted: "#536158"
  line: "#DCD8CC"
  gold: "#C5A46D"
  sage: "#DDE7DD"
  beige: "#E7E0D2"
  good: "#285C43"
  warn: "#805B20"
  danger: "#8A3E3A"
typography:
  display:
    fontFamily: "Be Vietnam Pro, Inter, sans-serif"
    fontSize: "clamp(27px, 2.3vw, 34px)"
    fontWeight: 600
    lineHeight: 1.2
    letterSpacing: "-0.035em"
  headline:
    fontFamily: "Georgia, Times New Roman, serif"
    fontSize: "clamp(42px, 5.5vw, 70px)"
    fontWeight: 400
    lineHeight: 1.04
    letterSpacing: "-0.055em"
  title:
    fontFamily: "Be Vietnam Pro, Inter, sans-serif"
    fontSize: "19px"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "-0.02em"
  body:
    fontFamily: "Inter, Be Vietnam Pro, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.55
  label:
    fontFamily: "Inter, Be Vietnam Pro, sans-serif"
    fontSize: "15px"
    fontWeight: 600
    lineHeight: 1.4
rounded:
  sm: "8px"
  md: "11px"
  lg: "14px"
  pill: "999px"
spacing:
  xs: "8px"
  sm: "12px"
  md: "16px"
  lg: "22px"
  xl: "34px"
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.surface}"
    rounded: "9px"
    padding: "9px 15px"
    height: "40px"
  button-accent:
    backgroundColor: "#D6BD8E"
    textColor: "#23342D"
    rounded: "9px"
    padding: "9px 15px"
    height: "40px"
  card-work:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    rounded: "14px"
    padding: "22px"
  chip-neutral:
    backgroundColor: "#F2F0E8"
    textColor: "{colors.primary}"
    rounded: "999px"
    padding: "5px 9px"
---

# Design System: FitLife

## Overview
**Creative North Star: "Garden Paths"**

FitLife’s shared visual identity uses garden wayfinding to connect fitness, wellness, member services, and staff work. Forest green establishes the brand and keeps operational navigation grounded. Warm white and quiet botanical neutrals give longer pages room to breathe, while restrained gold marks selected routes and small moments of emphasis.

The public site carries the calmest expression through a photo-led hero, editorial serif headlines, and flat service color fields. The dashboard favors compact, repeatable controls and data surfaces; the member portal borrows the public site’s serif voice and botanical shapes. Across all three, the route motif supports familiar navigation rather than replacing it.

**Key Characteristics:**
- Deep forest identity against warm, low-glare backgrounds.
- Gold used for active states, fine rules, and small accents.
- Botanical color zones and simple circular route ornaments.
- Be Vietnam Pro and Inter for clear interface text, with Georgia serif display moments on public and member pages.
- Content and navigation text use a 15px minimum in the final stylesheets.

## Colors
The palette pairs forest green and warm white with champagne gold, sage, and beige; semantic colors are limited to operational status.

### Primary
- **Forest** (#153B35): Persistent brand color for the dashboard rail, public membership section, member sidebar, and key headings.
- **Deep Forest** (#102F2A): Stronger heading and code-surface color in the dashboard.
- **Forest Soft** (#2B5649): Dashboard active navigation fill.
- **Champagne Gold** (#C5A46D): Active route details, focus outlines, fine rules, and small branded marks.

### Neutral
- **Warm White** (#F7F5EF): Main canvas on public and member pages and the dashboard work area.
- **Soft White** (#FFFEFB): Raised work cards and public branch cards.
- **Soft Surface** (#EEEAE0): Secondary dashboard surfaces and hover fields.
- **Ink** (#1B2924): Main dashboard text.
- **Muted Text** (#536158): Supporting copy on light surfaces.
- **Divider** (#DCD8CC): Borders and table or section divisions.
- **Sage** (#DDE7DD): Botanical selected states and soft card fills.
- **Beige** (#E7E0D2): Warm service and detail surfaces.
- **Good** (#285C43): Positive operational status.
- **Warning** (#805B20): Warning status.
- **Danger** (#8A3E3A): Error and destructive status.

**The Route Accent Rule.** Forest carries the main structure; gold identifies a selected route or adds a small point of emphasis. Keep broad backgrounds in the warm and botanical neutrals.

## Typography
**Display / Body / Label-Mono Fonts:** Be Vietnam Pro with Inter for interface copy; Inter is the dashboard body lead and Be Vietnam Pro is the public and member body lead. Georgia with Times New Roman fallback supplies the editorial serif voice on public and member display text. No distinct label-mono role is established.

### Hierarchy
- **Display** (600, clamp(27px, 2.3vw, 34px), 1.2 line-height, -0.035em): Dashboard page titles and compact interface headings.
- **Headline** (400, clamp(42px, 5.5vw, 70px), 1.04 line-height, -0.055em): Large public section headlines; the hero scales from 52px to 92px.
- **Title** (600, 19px, 1.3 line-height, -0.02em): Dashboard card and section headings.
- **Body** (400, 15px, 1.55 line-height): Default readable content text across surfaces.
- **Label** (600, 15px, 1.4 line-height): Navigation, controls, and compact content labels.

Dashboard text uses a sans-first hierarchy. The public and member pages add italic Georgia headings for a quieter, editorial contrast. Final stylesheet overrides set content and navigation copy to at least 15px; preserve that floor when changing responsive styles.

## Layout
The dashboard uses a persistent 264px operations rail beside a fluid work area, with a 1520px maximum content width and responsive padding from 22px to 48px. Its navigation groups, tabs, filters, and tables keep existing staff tasks visible and scannable.

The public site uses a sticky header, a photo-led hero, and centered section wrappers capped at 1280px. Service, package, and branch areas use three-column desktop grids that reduce to two columns and then one at the existing 800px and 520px breakpoints. The member portal pairs a 310px context rail with flexible content, then becomes a stacked mobile layout at 650px; its cards reduce from three columns to two and then one below 390px.

Observed spacing is based on compact 8px steps and common 12px, 16px, 22px, and 34px intervals. Surface padding and gaps vary with the task: denser dashboard controls sit beside more spacious marketing and member sections.

## Elevation & Depth
The system is primarily flat, with borders and tonal fields defining surfaces. The dashboard primary button gains a restrained hover shadow (`0 3px 8px rgba(21,59,53,.14)`); status dots use a small soft ring. The public and member layouts rely on color planes, hairline borders, and occasional overlap rather than stacked card shadows.

## Shapes
Dashboard cards use softly rounded corners from 8px to 14px; chips and status dots are fully rounded. Public service and package cards are mostly square edged, while the brand mark and route ornaments use circles. Fine borders and top rules carry more weight than decorative outlines.

## Components
**Buttons** — Compact, rounded dashboard controls use forest for primary actions, champagne for accent actions, and outlined or tinted treatments for secondary, warning, and danger variants. The common dashboard button is at least 40px tall with 9px 15px padding; hover changes the fill and border, active removes the hover shadow, and disabled reduces opacity. Keyboard focus uses a visible gold outline.

**Chips** — Small pill-shaped labels pair a subtle warm background and border with forest text. Good and bad states switch to pale green and pale red surfaces with matching semantic text.

**Cards** — Dashboard work cards use a soft-white fill, 1px divider, 14px radius, and 22px padding. Public service cards use flat botanical color blocks; package cards use a fine light border on forest. Member cards use white surfaces, thin borders, and restrained gold symbols.

**Inputs** — Dashboard labels stack above 42px minimum-height fields with a light neutral border, soft-white fill, and 8px corners. Focus increases the green border and retains the shared visible focus treatment.

**Navigation** — The dashboard rail is forest with light labels and a forest-soft active item. The public header stays warm white with a compact member link; the member page places section links in a forest side panel, changing to a horizontal scroll row on narrow screens.

**Signature Components** — The public hero combines the supplied photograph, a deep green gradient shade, oversized serif-led headline, and direct calls to action. A thin route line with three gold-edged stops recurs as a quiet wayfinding cue. The member portal’s lookup notice uses a muted beige field and gold leading rule to communicate that MaHV lookup is an internal demo without authentication.

## Do's and Don'ts

### Do:
- **Do** use forest green for the shared brand structure and warm white for the main reading canvas.
- **Do** keep gold accents concentrated on active states, focus, and small route details.
- **Do** keep all content and navigation text at least 15px, including at responsive breakpoints.
- **Do** preserve visible keyboard focus and reduced-motion behavior.
- **Do** use the public hero photograph and the existing botanical color fields as established visual elements.

### Don't:
- **Don't** introduce a new dominant accent that competes with forest and champagne gold.
- **Don't** use shadows as the default way to separate cards; the system relies on tone and fine borders.
- **Don't** shrink labels, navigation, or supporting copy below the established 15px floor.
- **Don't** replace standard navigation or controls with decorative route motifs.
