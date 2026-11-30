# Luxoriax Auto Group OS

A standalone executive workspace for premium mobility operations, built by AutoMinds Africa. This is not a replacement for the existing company website.

**Live:** https://mdanson27.github.io/luxoriaxautogroup-OS/

## Project structure

- `index.html` — small HTML application shell and module load order
- `src/core/state.js` — record schemas, seed data, helpers and workspace state
- `src/core/records.js` — reusable record forms, validation and transaction workflows
- `src/ui/workspace.js` — departmental navigation, dashboard, views and appearance
- `src/finance/workspace.js` — finance overview, document register and line item editor
- `src/finance/pdf.js` — branded itemized PDF documents, preview and download
- `src/operations/workspace.js` — customer directory, staff, suppliers, compliance and activity
- `src/auth/neon.js` — Neon identity and cloud persistence
- `src/auth/entry.js` — independent sign-in screen, recovery and explicit demo entry
- `src/app.js` — event routing and startup
- `src/styles/` — base, workspace and executive presentation layers

Scripts are separate classic browser modules sharing application state in deterministic load order. No build step is required for GitHub Pages. The previous v0.2 files remain in the repository for historical compatibility and are not loaded by index.html.

## Running

Serve the repository root through an HTTP static server, or use GitHub Pages. Select the explicitly labelled demo to test fictional records. The cloud workspace uses Neon Auth and the Neon Data API; the server-side RLS policy requires the verified super-admin account. Never put real client information in the public demo.

## Current release and limitations

Version 0.3: executive UI, separate sign-in, organized departments, operational records, itemized quotes and invoices, booking conflict checks, financial overview, document register and browser PDF generation.

The live database currently persists a single revision-checked workspace JSON record with RLS; normalized tables, staff account permissions, database-level booking constraints, immutable audit, proforma/credit notes/contracts and external integrations remain future work. Staff directory records do not grant system access. Financial documents remain marked as demonstration documents until verified company details are configured. Google sign-in, recovery and PDF rendering require end-to-end browser verification. External auth SDK and PDF library require network access.

## Release checks

The application entry references separate source files. Combined JavaScript parses successfully and a simulated DOM smoke test validates startup, dashboard, financial overview, document register, item total calculation and overlapping booking rejection. This is not a substitute for real browser testing.
