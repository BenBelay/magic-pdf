# Magic PDF Backend

Small dependency-free Node service that keeps Gemini calls off the iPad client.

## Endpoints

- `GET /health`
- `POST /api/ai/interpret`
- `POST /api/ai/explain`
- `POST /api/ai/diagram`
- `POST /api/ai/image`
- `POST /api/linkup/alignment-test/search`
- `POST /api/linkup/alignment-test/fetch`

## Configuration

```bash
cp .env.example .env
```

Set:

- `GEMINI_API_KEY`: Google AI Studio API key.
- `GEMINI_MODEL`: defaults to `gemini-3.5-flash`.
- `GEMINI_IMAGE_MODEL`: defaults to `gemini-3.1-flash-image`.
- `LINKUP_ALIGNMENT_TEST_MODE`: defaults to `true`; enables the local Linkup-shaped alignment-test simulation.
- `PORT`: defaults to `8787`.

## Linkup Alignment Test

The Linkup routes are active local test fixtures. They identify themselves as `provider: "linkup"` and `mode: "alignment-test"`, but they do not call the production Linkup API or make network requests.
