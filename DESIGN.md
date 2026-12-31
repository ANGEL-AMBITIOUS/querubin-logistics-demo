---
name: Querubín Logistics · Leave and payroll
description: Compact working surfaces for Vacaciones and Nómina.
colors:
  background: '#f3f6f9'
  surface: '#ffffff'
  secondary: '#edf2f7'
  ink: '#1b2b40'
  muted: '#4b6076'
  border: '#d6dfe9'
  primary: '#b43d08'
  selected: '#fff0e6'
  success: '#086344'
  warning: '#844700'
  danger: '#ab2939'
  dark-background: '#212f42'
  dark-surface: '#2c3e54'
  dark-secondary: '#364b64'
  dark-ink: '#f4f8ff'
  dark-muted: '#cedaea'
  dark-border: '#49627d'
  dark-primary: '#ffad75'
typography:
  body:
    fontFamily: 'Inter Variable, sans-serif'
    fontSize: '0.875rem'
    fontWeight: 450
    lineHeight: 1.4
spacing:
  sm: '8px'
  md: '12px'
  lg: '16px'
rounded:
  sm: '6px'
  md: '10px'
---
# Design System: Leave and payroll

## Overview
An operational register, not a gallery. Begin with the vacation queue or the pay period, then open the relevant record in place. Preserve the mark and existing appearance choice.

## Colors
Of the three UI UX Pro Max options (density 9, variance 3, motion 2), adapt the logistics palette: blue-gray neutrals and one burnt-orange accent. Reject the near-black finance and smart-home palettes. Orange is for brand, selection, focus and action; areas are plain text. Use green for confirmed, amber for review, red for blocked or rejected, always with a label. Dark mode uses layers of slate, not a black canvas.

## Typography
Use local Inter, tabular amounts and right-aligned numeric headings. Separate names, values and supporting text by weight rather than many sizes. Sentence case. No promotional type.

## Layout
One centered 1280px shell. Vacaciones: balance, request action, status filters and the queue. Nómina: choose the period and inspect its statement. RH selects a person within each flow, not in a separate screen. Never require horizontal scrolling to read the available balance or request state.

## Elevation & Depth
Use rules and surface tone, not shadows or nested tiles. A single header row on desktop; separate navigation row on touch phones.

## Components
Use a 36–40px desktop row where the data fits. Allow two lines on mobile and 44px touch targets. Keep the record identity visible when disclosing details. Distinguish payroll projections from paid amounts.

## Do's and Don'ts
Keep role-specific controls and recovery actions. Do not repeat the same balance or status in competing panels. Preserve system appearance, focus, reduced motion and keyboard access. No new visual rules for sign-in.
