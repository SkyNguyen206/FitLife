# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

- Current internal users: FitLife operations staff and branch managers, who use the dashboard to manage day-to-day gym work.
- Intended public users: prospective customers looking for FitLife services and branch information.
- Intended member users: current members who need to review their memberships, loyalty points, invoices, bookings, and profile.
- Operations staff and branch managers are both primary users of the current dashboard. Their permissions and role boundaries have not been planned.

## Product Purpose

FitLife is a multi-branch fitness and wellness business offering Gym, Yoga, PT, and Spa services. Its web product is intended to help prospective customers understand the offering, help members manage their relationship with FitLife, and help staff operate the business across branches. Success means visitors can find accurate service and branch information, members can reach relevant account information, and staff can complete existing operational workflows clearly.

## Capabilities and Constraints

- The existing app is a Vietnamese-language operations dashboard built with vanilla HTML, CSS, and JavaScript, Express, and SQL Server.
- Existing workflows cover employee and branch assignments, PT commissions, member rank and points history, membership validity checks, check-in/out, PT bookings, invoices, revenue reports, occupancy reports, and entity data lists.
- A public website and a member-facing portal are in scope. The portal now has an internal demo lookup by `MaHV`; it is not an authenticated production member account.
- Authentication and role-based permissions are not implemented. The user has explicitly deferred permission planning and authorized a demo lookup by `MaHV` for internal use only. Do not treat this lookup as production authentication or deploy it publicly.
- Preserve existing data and workflows. Do not invent service prices, benefits, branch details, trainer credentials, customer quotes, or other commercial claims.

## Brand Commitments

- Product name: FitLife (the existing app is titled FitLife Hub).
- Brand direction supplied by the user: premium modern fitness and wellness, combining energetic fitness with calm wellness and spa qualities.
- Core palette: deep forest green `#153B35`, warm white `#F7F5EF`, and champagne gold `#C5A46D`, with sage green and soft beige as supporting colors.
- Typography preference: Be Vietnam Pro and Inter.
- The user asked to keep the website, operations dashboard, and member portal within one consistent brand identity.

## Evidence on Hand

- Current app source and product copy: `app/public/` and `app/README.md`.
- SQL-backed operational routes: `app/routes/`.
- The current UI can display branch, staff, member, membership, invoice, commission, check-in, and booking data from SQL Server.
- The repository contains query-plan images under `app/public/plans/`; these are technical diagrams, not marketing photography.
- The user supplied a wide hero photograph, now stored at `app/public/images/fitlife-hero.png`; it is used as the public homepage hero.
- Public package prices and active branch names, addresses, phone numbers, and hours are loaded from the SQL-backed public catalog route. No approved testimonial copy or trainer profiles have been identified; those claims are omitted.
- The member portal uses an internal demo lookup endpoint by `MaHV` for membership, bookings, points, invoices, and profile data. It omits CCCD and displays a clear warning that anyone who knows the ID can read the record; do not use on a public deployment.

## Product Principles

- Keep public, member, and staff experiences consistent in FitLife identity while serving their different tasks.
- Make existing operational actions and their outcomes clear to staff and branch managers.
- Use accurate FitLife and database information; do not present invented marketing proof as fact.
- Keep the experience readable and responsive across desktop, tablet, and mobile.

## Accessibility & Inclusion

- The user requires accessible, readable, responsive experiences across desktop, tablet, and mobile.
- Preserve keyboard access and visible focus, and respect reduced-motion preferences.
