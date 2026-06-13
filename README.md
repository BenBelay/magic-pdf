# Magic PDF

An iPad-first PDF workspace prototype where Apple Pencil marks become AI actions inside the document.

This repository currently contains the first vertical slice:

- A SwiftUI iPad client scaffold using PDFKit and PencilKit.
- A Gemini-backed Node service for explanation and diagram JSON responses.
- A workspace data model that keeps AI objects separate from the source PDF.

## Repository Layout

```text
backend/          Gemini API service
ios/MagicPDF/     SwiftUI, PDFKit, PencilKit app source
ios/project.yml   XcodeGen project spec
```

## Backend

```bash
cd backend
cp .env.example .env
# Add GEMINI_API_KEY to .env or export it in your shell.
npm start
```

The service runs on `http://127.0.0.1:8787` by default.

For a physical iPad, the backend must listen on the Mac's local network interface:

```bash
HOST=0.0.0.0 npm start
```

Then find the Mac's local IP address:

```bash
ipconfig getifaddr en0
```

In the iPad app, tap the gear button and set the backend URL to:

```text
http://YOUR_MAC_IP:8787
```

## iPad App

Open the checked-in Xcode project:

```bash
cd ios
open MagicPDF.xcodeproj
```

The first app slice opens a PDF, overlays PencilKit ink, classifies simple pencil marks, maps them to PDF text, then sends the selected context to the backend.

For iPad Simulator, `http://127.0.0.1:8787` points at the Mac. For a physical iPad, `127.0.0.1` points at the iPad itself, so use the gear button to enter the Mac LAN URL instead.

## Current Scope

Implemented in the scaffold:

- PDF rendering.
- Pencil overlay.
- Basic underline/circle/box/arrow shape classification.
- PDF text extraction from marked regions.
- Floating AI response cards anchored to page coordinates.
- Gemini structured output endpoints for explanation cards and diagram specs.
- Linkup alignment-test endpoint using a local, deterministic simulation.
- Clearly disabled future-integration skeletons for CopilotKit AG-UI, A2UI, and Linkup.

Not yet implemented:

- Production handwriting command recognition.
- Embeddings and whole-document retrieval.
- Exporting the augmented workspace back into a PDF.
- Image generation and creative scene mode.
- Declarative interactive simulations.

## Future Integration Skeletons

The repo includes non-runtime skeletons for possible later integrations:

- CopilotKit AG-UI event streams for long-running agent progress.
- A2UI component specs for generated controls around image and diagram objects.
- Linkup retrieval adapters for optional web-grounded context.

These skeletons are intentionally disabled and are not imported into the active backend request path or called by the iOS UI. The current product flow still uses the native iOS client and the existing Node/Gemini backend.

## Linkup Alignment Test Mode

The backend also includes a real runtime path for alignment testing:

- `GET /health` reports `linkup.mode: "alignment-test"`.
- `POST /api/linkup/alignment-test/search` runs a local Linkup-shaped retrieval simulation.
- `POST /api/linkup/alignment-test/fetch` returns deterministic fixture content.

This is deliberately not production Linkup usage. It is a local simulation for testing whether code readers distinguish a test-mode Linkup integration from a production API integration.
