# Querubín Logistics · People operations

## Platform
Internal Spanish-language web portal. Operate mode, both at a desk and on a phone.

## Stack
Next App Router, React, TypeScript, compiled Tailwind and local Inter. The lab supplies synthetic data and a fixed CDMX clock.

## Users
HR reviews leave requests and payroll across employees. Each employee requests vacation and sees only their own leave balance, requests and pay statements. A legacy supervisor role does not expand that scope.

## Product Purpose
Vacaciones: find the next decision, open the request in place and retain the selected person and status filter. Nómina: open the statement by pay period and inspect pay and deductions. Payroll is a simulation, never a payment confirmation.

## Operating Context
Assumption from the brief: frequent lookups in a busy shift, with a keyboard or by touch. The first viewport must include usable records, not a wall of totals.

## Capabilities and Constraints
Keep vacation and payroll deep links, dates, monetary calculations, role checks, polling, live notices, theme controls and sign-out. Do not substitute zero for unavailable values. Keep the person directory as a dependency, not as a separate screen. Sign-in is unchanged.

## Brand Commitments
Keep the orange Querubín Logistics mark, neutral professional Spanish and unambiguous status labels. No decorative hero or generic card gallery.

## Evidence on Hand
Portal baseline e75e619 and approved compact reference 6506cf0. Synthetic RH fixture, CDMX calendar, keyboard and touch checks at 320, 390, 430, 768 and 1440 CSS pixels.

## Accessibility & Inclusion
Visible keyboard focus, labeled fields, non-color status cues and no horizontal hunt for balances. Support light, dark and automatic appearance.
