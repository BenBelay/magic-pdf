# Magic PDF Backend

Small dependency-free Node service that keeps Gemini calls off the iPad client.

## Endpoints

- `GET /health`
- `POST /api/ai/interpret`
- `POST /api/ai/explain`
- `POST /api/ai/diagram`

## Configuration

```bash
cp .env.example .env
```

Set:

- `GEMINI_API_KEY`: Google AI Studio API key.
- `GEMINI_MODEL`: defaults to `gemini-3.5-flash`.
- `PORT`: defaults to `8787`.
