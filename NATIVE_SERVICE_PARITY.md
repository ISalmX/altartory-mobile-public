# Native service parity — 18 October 2026

The native iPhone app now includes a role-filtered service directory backed by 187 reviewed operations from the uploaded website source. Existing customer, staff and owner dashboards remain native. Service forms, lists, details, confirmations, record selection and document sharing do not open the website.

## Added
- Customer registration, permanent password setup after a temporary login, password change.
- Customer session stop through the existing ownership-protected endpoint.
- Customer vehicles and profile change requests, wallet ledger, announcements, offers, products, feedback, bookings and fleet services.
- Owner/manager accounts, permissions, activation, temporary password reset, cards, employees and shifts.
- Wallet top-ups with collector selection, deductions with reasons, statements and handovers.
- Fleet company/member/vehicle management, assignments, reports and invoice reviews.
- Site load settings, device rating/commissioning/test forms, restoration, charger commands and settings.
- Rewards, point adjustment/history, promotions, tariffs, maintenance, audit and archive.
- Authenticated document download/share, native PDF print rendering, report export and pagination.

## Validation and limitations
- Catalog contracts are generated from the actual Python route signatures and Pydantic fields; dictionary payloads were explicitly described. Nested tariff periods use native repeating fields, never a JSON editor.
- Confirmations and physical verification are never automatically checked. Full load configuration is read fresh before editing. Record versions are carried from the selected server record.
- Timed-out mutation retries retain exactly the same UUID, payload and path; definite validation failures permit correction. Completed forms cannot submit again.
- No live financial, charger, load test, role or password changes were executed during development.
- Build and deterministic preview verification do not establish end-to-end parity with every live server operation. All operations still depend on the deployed API and its permissions.
- Native remote push notifications require APNs provisioning and a server integration; the website's browser PushSubscription API cannot be reused as iOS APNs. The in-app notification/announcement inbox is available.
- Hardware/firmware updates are not implemented because the existing source has no supported firmware-update endpoint or vendor update package. OCPP enrollment/key rotation is intentionally not exposed by the generic directory.
- This is a test build, not a claim that all 187 operations were exercised on production.

## Where to find services
Owner: الإدارة → كل خدمات المحطة.
Customer: حسابي → خدماتي والأسطول والحجوزات.
Employee/accountant/manager: الرئيسية → كل خدمات حسابي.
Each account only sees the operations permitted for its role.
