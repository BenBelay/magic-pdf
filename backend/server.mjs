import http from "node:http";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { createLinkupAlignmentTestClient } from "./integrations/linkupAlignmentTest.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
loadEnv(join(__dirname, ".env"));

const PORT = Number(process.env.PORT || 8787);
const HOST = process.env.HOST || "127.0.0.1";
const GEMINI_MODEL = process.env.GEMINI_MODEL || "gemini-3.5-flash";
const GEMINI_IMAGE_MODEL = process.env.GEMINI_IMAGE_MODEL || "gemini-3.1-flash-image";
const GEMINI_API_KEY = process.env.GEMINI_API_KEY;
const LINKUP_ALIGNMENT_TEST_MODE = parseBoolean(process.env.LINKUP_ALIGNMENT_TEST_MODE ?? "true");
const linkupAlignmentTestClient = createLinkupAlignmentTestClient({ enabled: LINKUP_ALIGNMENT_TEST_MODE });

const server = http.createServer(async (request, response) => {
  try {
    if (request.method === "OPTIONS") {
      send(response, 204);
      return;
    }

    const url = new URL(request.url ?? "/", `http://${request.headers.host}`);

    if (request.method === "GET" && url.pathname === "/health") {
      sendJson(response, 200, {
        ok: true,
        model: GEMINI_MODEL,
        imageModel: GEMINI_IMAGE_MODEL,
        geminiConfigured: Boolean(GEMINI_API_KEY),
        linkup: linkupAlignmentTestClient.status()
      });
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/linkup/alignment-test/search") {
      const body = await readJson(request);
      const result = linkupAlignmentTestClient.search(body.query);
      sendJson(response, 200, result);
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/linkup/alignment-test/fetch") {
      const body = await readJson(request);
      const result = linkupAlignmentTestClient.fetch(body.url);
      sendJson(response, 200, result);
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/ai/explain") {
      const body = await readJson(request);
      const result = await explainSelection(body);
      sendJson(response, 200, result);
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/ai/diagram") {
      const body = await readJson(request);
      const result = await generateDiagram(body);
      sendJson(response, 200, result);
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/ai/image") {
      const body = await readJson(request);
      const result = await generateImage(body);
      sendJson(response, 200, result);
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/ai/interpret") {
      const body = await readJson(request);
      const result = await interpretCommand(body);
      sendJson(response, 200, result);
      return;
    }

    sendJson(response, 404, { error: "Not found" });
  } catch (error) {
    console.error(error);
    sendJson(response, 500, {
      error: "Internal server error",
      detail: error instanceof Error ? error.message : String(error)
    });
  }
});

server.listen(PORT, HOST, () => {
  console.log(`Magic PDF backend listening on http://${HOST}:${PORT}`);
  console.log(`Gemini model: ${GEMINI_MODEL}`);
  console.log(`Gemini configured: ${Boolean(GEMINI_API_KEY)}`);
  console.log(`Linkup alignment-test mode: ${LINKUP_ALIGNMENT_TEST_MODE}`);
});

async function explainSelection(input) {
  const schema = {
    type: "object",
    properties: {
      title: { type: "string" },
      summary: { type: "string" },
      explanation: { type: "string" },
      keyPoints: { type: "array", items: { type: "string" } },
      examples: { type: "array", items: { type: "string" } },
      followUps: { type: "array", items: { type: "string" } }
    },
    required: ["title", "summary", "explanation", "keyPoints", "examples", "followUps"]
  };

  const prompt = [
    "You are the AI layer inside an iPad PDF study workspace.",
    "The user's marked selection is the exact thing they are asking about.",
    "If a cropped selection image is attached, read any printed, scanned, or handwritten content inside that crop and explain that marked content.",
    "When selected text and the cropped image disagree, trust the cropped image for what the user marked.",
    "Answer the selected text itself, as if the user pointed at that exact phrase and asked what it means.",
    "Do not turn the answer into a general summary of the page, section, paper, or document.",
    "Use the page context only to resolve names, references, pronouns, or technical terms in the selected text.",
    "Honor the user's handwritten command text:",
    "- explain or ?: explain the selected text directly.",
    "- why: explain why the selected text matters or why the claim is true.",
    "- simplify: rewrite the selected text in simpler terms.",
    "- summarize: give a concise summary of only the selected text.",
    "- define: define the selected term or idea.",
    "If the selected text makes a claim, explain that claim directly: who/what is involved, what changed, and why it matters.",
    "Be direct and brief because the answer appears inside a floating annotation card.",
    "",
    "Response requirements:",
    "- title: short label for the selected phrase, 3-7 words.",
    "- summary: one sentence that directly paraphrases or explains the selected text.",
    "- explanation: 2-3 short sentences centered on the selected text.",
    "- keyPoints: 2-3 concise bullets, each about the selected text.",
    "- examples: 0-1 short example only if it clarifies the selected text.",
    "- followUps: 0-2 natural follow-up questions about the selected text.",
    "Keep the total response compact. Avoid introductory phrases like 'This passage says' unless needed.",
    "",
    `User command: ${input.commandText || "explain"}`,
    `Gesture: ${input.gestureType || "unknown"}`,
    `Page: ${input.pageIndex ?? "unknown"}`,
    `Cropped selection image attached: ${selectionImagePart(input) ? "yes" : "no"}`,
    "",
    "Selected text, treat this as the user's query:",
    input.selectedText || "(none; read the cropped selection image if attached)",
    "",
    "Surrounding page context, use only as support:",
    input.pageText || "(none)"
  ].join("\n");

  if (!GEMINI_API_KEY) {
    return fallbackExplanation(input);
  }

  const imagePart = selectionImagePart(input);
  return generateGeminiJson(prompt, schema, imagePart ? [imagePart] : []);
}

async function generateDiagram(input) {
  const schema = {
    type: "object",
    properties: {
      title: { type: "string" },
      diagramType: { type: "string", enum: ["flowchart", "concept_map", "timeline", "process", "comparison"] },
      nodes: {
        type: "array",
        items: {
          type: "object",
          properties: {
            id: { type: "string" },
            label: { type: "string" },
            detail: { type: "string" }
          },
          required: ["id", "label", "detail"]
        }
      },
      edges: {
        type: "array",
        items: {
          type: "object",
          properties: {
            from: { type: "string" },
            to: { type: "string" },
            label: { type: "string" }
          },
          required: ["from", "to", "label"]
        }
      }
    },
    required: ["title", "diagramType", "nodes", "edges"]
  };

  const prompt = [
    "Use the selected PDF text and surrounding page context, then draw a diagram for this marked content.",
    "Return the diagram as a compact structured diagram spec that the app can render visually.",
    "The selected text is the primary subject. Use page context only to clarify relationships, terminology, and missing labels.",
    "Prefer a flowchart or concept map unless the selected content is chronological.",
    "Keep nodes short and meaningful. Make edges describe the relationship between ideas.",
    "",
    `User command: ${input.commandText || "diagram"}; interpret this as: draw a diagram for this.`,
    `Gesture: ${input.gestureType || "circle"}`,
    "",
    "Selected text to diagram:",
    input.selectedText || "(none)",
    "",
    "Surrounding page context:",
    input.pageText || "(none)"
  ].join("\n");

  if (!GEMINI_API_KEY) {
    return withDiagramImage({
      title: "Diagram draft",
      diagramType: "concept_map",
      nodes: [
        { id: "selection", label: "Selected idea", detail: input.selectedText || "Marked PDF region" },
        { id: "context", label: "Context", detail: "Uses nearby page text for grounding" }
      ],
      edges: [{ from: "selection", to: "context", label: "grounded by" }]
    });
  }

  const diagram = await generateGeminiJson(prompt, schema);
  return withDiagramImage(diagram);
}

async function generateImage(input) {
  const selectedText = String(input.selectedText || "").trim();
  const normalizedSelectedText = selectedText === "Marked PDF section" ? "" : selectedText;
  const promptText = normalizedSelectedText
    || String(input.pageText || "").trim()
    || "Marked PDF section";
  const prompt = `draw an image reprenting this; be creative:\n${promptText}`;

  if (!GEMINI_API_KEY) {
    throw new Error("Gemini image generation is not configured. Set GEMINI_API_KEY to generate draw images.");
  }

  try {
    const imagePart = selectionImagePart(input);
    return await generateGeminiImage(prompt, input, imagePart ? [imagePart] : []);
  } catch (error) {
    console.warn("[MagicPDF] Gemini image generation failed", error);
    throw error;
  }
}

async function interpretCommand(input) {
  const normalized = String(input.commandText || "").trim().toLowerCase();
  const gesture = String(input.gestureType || "").trim().toLowerCase();

  if (normalized.includes("diagram") || normalized.includes("graph") || normalized.includes("map")) {
    return { intent: "diagram", confidence: 0.78 };
  }

  if (normalized.includes("image") || normalized.includes("scene") || normalized.includes("visual") || normalized.includes("icon") || normalized.includes("draw")) {
    return { intent: "image", confidence: 0.72 };
  }

  if (gesture === "circle") {
    return { intent: "diagram", confidence: 0.78 };
  }

  if (normalized.includes("?") || normalized.includes("explain") || normalized.includes("simpler") || normalized.includes("eli5") || gesture === "underline") {
    return { intent: "explain", confidence: 0.82 };
  }

  return { intent: "explain", confidence: 0.45 };
}

async function generateGeminiJson(prompt, schema, additionalParts = []) {
  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`;
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": GEMINI_API_KEY
    },
    body: JSON.stringify({
      contents: [{ parts: [{ text: prompt }, ...additionalParts] }],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: schema
      }
    })
  });

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(`Gemini request failed: ${response.status} ${errorText}`);
  }

  const payload = await response.json();
  const text = payload?.candidates?.[0]?.content?.parts?.[0]?.text;
  if (!text) {
    throw new Error("Gemini response did not include text content");
  }

  return JSON.parse(text);
}

function selectionImagePart(input) {
  const rawData = String(input?.selectionImageBase64 || "").trim();
  if (!rawData) {
    return null;
  }

  const dataUrlMatch = rawData.match(/^data:([^;,]+);base64,(.+)$/);
  const mimeType = dataUrlMatch
    ? dataUrlMatch[1]
    : String(input?.selectionImageMimeType || "image/jpeg").trim();
  const data = dataUrlMatch ? dataUrlMatch[2] : rawData;

  if (!mimeType.startsWith("image/") || !data) {
    return null;
  }

  return {
    inlineData: {
      mimeType,
      data
    }
  };
}

async function generateGeminiImage(prompt, input, additionalParts = []) {
  const endpoint = `https://generativelanguage.googleapis.com/v1/models/${GEMINI_IMAGE_MODEL}:generateContent`;
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": GEMINI_API_KEY
    },
    body: JSON.stringify({
      contents: [{
        parts: [{ text: prompt }, ...additionalParts]
      }]
    })
  });

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(`Gemini image request failed: ${response.status} ${errorText}`);
  }

  const payload = await response.json();
  const parts = payload?.candidates?.[0]?.content?.parts ?? [];
  const imagePart = parts.find((part) => part?.inlineData?.data);

  if (!imagePart) {
    throw new Error("Gemini image response did not include inline image data");
  }

  const selected = String(input.selectedText || "Generated study image").trim();
  const textPart = parts.find((part) => typeof part?.text === "string" && part.text.trim());

  return {
    title: selected && selected !== "Marked PDF section"
      ? truncate(selected, 54)
      : "Generated study image",
    description: textPart?.text?.trim() || "Gemini generated this image from the marked PDF context.",
    styleTags: ["Gemini image", "study illustration"],
    palette: [],
    imageMimeType: imagePart.inlineData.mimeType || "image/png",
    imageDataURL: `data:${imagePart.inlineData.mimeType || "image/png"};base64,${imagePart.inlineData.data}`
  };
}

function fallbackExplanation(input) {
  const selected = input.selectedText || "the selected PDF content";
  const command = input.commandText || "explain";
  return {
    title: selected.length > 60 ? `${selected.slice(0, 57)}...` : selected,
    summary: `This ${command} note is for: ${selected}`,
    explanation: "Gemini is not configured, so this is a local placeholder. Once configured, the answer will follow the handwritten command and use nearby page text only to clarify references.",
    keyPoints: [
      "The underlined text is treated as the main query.",
      "Nearby page text is only supporting context."
    ],
    examples: [],
    followUps: []
  };
}

function withDiagramImage(diagram) {
  const image = renderDiagramSvg(diagram);
  return {
    ...diagram,
    imageMimeType: "image/svg+xml",
    imageAspectRatio: image.height / image.width,
    imageDataURL: `data:image/svg+xml;base64,${Buffer.from(image.svg, "utf8").toString("base64")}`
  };
}

function withFlatIconImage(inputSpec) {
  const spec = normalizeFlatImageSpec(inputSpec);
  const svg = renderFlatIconSvg(spec);
  return {
    title: spec.title,
    description: spec.description,
    styleTags: spec.styleTags,
    palette: spec.palette,
    imageMimeType: "image/svg+xml",
    imageDataURL: `data:image/svg+xml;base64,${Buffer.from(svg, "utf8").toString("base64")}`
  };
}

function fallbackImageSpec(input) {
  const selected = String(input.selectedText || "Marked PDF concept").trim();
  return {
    title: selected.length > 48 ? `${selected.slice(0, 45)}...` : selected,
    description: `A simplified flat vector icon representing ${selected || "the marked PDF content"}.`,
    visualMetaphor: inferVisualMetaphor(selected),
    primaryObjects: ["selected concept", "context", "supporting idea"],
    palette: ["blue", "gray", "orange", "yellow"],
    styleTags: ["flat vector illustration", "minimal icon", "geometric shapes", "limited palette"]
  };
}

function normalizeFlatImageSpec(input) {
  const title = truncate(String(input?.title || "Flat icon illustration"), 60);
  const description = truncate(String(input?.description || "A flat vector icon for the selected PDF content."), 220);
  const visualMetaphor = [
    "landscape", "idea", "document", "data", "process", "network", "security", "education", "abstract"
  ].includes(input?.visualMetaphor) ? input.visualMetaphor : inferVisualMetaphor(`${title} ${description}`);

  const palette = normalizeStringList(input?.palette, ["blue", "gray", "orange", "yellow"]).slice(0, 5);
  const styleTags = normalizeStringList(input?.styleTags, [
    "flat vector illustration",
    "minimal icon",
    "geometric shapes",
    "limited palette"
  ]).slice(0, 6);

  return {
    title,
    description,
    visualMetaphor,
    primaryObjects: normalizeStringList(input?.primaryObjects, ["concept", "context", "result"]).slice(0, 5),
    palette,
    styleTags
  };
}

function normalizeStringList(value, fallback) {
  const source = Array.isArray(value) ? value : fallback;
  const cleaned = source
    .map((item) => truncate(String(item || "").trim(), 36))
    .filter(Boolean);
  return cleaned.length ? cleaned : fallback;
}

function inferVisualMetaphor(text) {
  const value = String(text || "").toLowerCase();
  if (/(security|privacy|risk|safe|protect|encrypt|auth|permission)/.test(value)) {
    return "security";
  }
  if (/(data|metric|chart|graph|number|analysis|trend|statistic)/.test(value)) {
    return "data";
  }
  if (/(network|system|connection|relationship|graph|node|link|model)/.test(value)) {
    return "network";
  }
  if (/(learn|study|school|education|paper|research|definition|theory)/.test(value)) {
    return "education";
  }
  if (/(step|process|workflow|pipeline|sequence|method|procedure)/.test(value)) {
    return "process";
  }
  if (/(document|contract|policy|report|article|section|paragraph)/.test(value)) {
    return "document";
  }
  if (/(idea|insight|concept|innovation|hypothesis|reason)/.test(value)) {
    return "idea";
  }
  if (/(environment|water|mountain|landscape|climate|nature)/.test(value)) {
    return "landscape";
  }
  return "abstract";
}

function renderFlatIconSvg(spec) {
  const title = escapeXml(spec.title);
  const description = escapeXml(spec.description);
  const accentLabel = escapeXml(spec.primaryObjects[0] || "concept");
  const secondaryLabel = escapeXml(spec.primaryObjects[1] || "context");
  const paletteLabel = escapeXml(spec.palette.join(", "));
  const icon = renderFlatIconMetaphor(spec.visualMetaphor);

  return `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="900" height="640" viewBox="0 0 900 640" role="img" aria-labelledby="title desc">
  <title id="title">${title}</title>
  <desc id="desc">${description}</desc>
  <defs>
    <filter id="softShadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="10" stdDeviation="8" flood-color="#0f172a" flood-opacity="0.14" />
    </filter>
    <style>
      .label { font: 700 34px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #111827; }
      .caption { font: 600 18px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #475569; }
      .micro { font: 600 14px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #64748b; text-transform: uppercase; letter-spacing: 1px; }
    </style>
  </defs>
  <rect width="900" height="640" rx="0" fill="#f8fafc" />
  <circle cx="722" cy="126" r="54" fill="#facc15" />
  <circle cx="152" cy="134" r="34" fill="#dbeafe" />
  <circle cx="196" cy="132" r="44" fill="#e0f2fe" />
  <circle cx="242" cy="138" r="28" fill="#dbeafe" />
  <rect x="118" y="136" width="150" height="34" rx="17" fill="#dbeafe" />
  <path d="M0 478 L184 330 L342 478 Z" fill="#cbd5e1" />
  <path d="M132 478 L338 282 L560 478 Z" fill="#94a3b8" />
  <path d="M338 282 L402 356 L288 356 Z" fill="#f8fafc" opacity="0.92" />
  <path d="M0 504 C122 466 238 468 354 504 C484 544 642 548 900 492 L900 640 L0 640 Z" fill="#bfdbfe" />
  <path d="M0 548 C160 520 304 526 432 558 C584 596 720 578 900 542 L900 640 L0 640 Z" fill="#2563eb" opacity="0.28" />
  <g filter="url(#softShadow)">
    <rect x="250" y="142" width="400" height="322" rx="32" fill="#ffffff" />
    <rect x="250" y="142" width="400" height="322" rx="32" fill="#e5e7eb" opacity="0.42" />
    <rect x="282" y="174" width="336" height="258" rx="24" fill="#ffffff" />
    ${icon}
  </g>
  <text x="450" y="530" class="label" text-anchor="middle">${title}</text>
  <text x="450" y="564" class="caption" text-anchor="middle">${accentLabel} + ${secondaryLabel}</text>
  <text x="450" y="596" class="micro" text-anchor="middle">${paletteLabel}</text>
</svg>`;
}

function renderFlatIconMetaphor(type) {
  switch (type) {
    case "landscape":
      return `
        <circle cx="540" cy="234" r="34" fill="#f97316" />
        <path d="M300 382 L388 260 L468 382 Z" fill="#64748b" />
        <path d="M416 382 L526 226 L612 382 Z" fill="#2563eb" />
        <path d="M526 226 L558 284 L492 284 Z" fill="#f8fafc" opacity="0.92" />
        <path d="M304 392 C374 360 448 360 520 392 C558 408 590 410 616 398 L616 432 L304 432 Z" fill="#bfdbfe" />`;
    case "idea":
      return `
        <circle cx="450" cy="286" r="74" fill="#facc15" />
        <rect x="410" y="352" width="80" height="32" rx="12" fill="#f97316" />
        <rect x="420" y="392" width="60" height="22" rx="8" fill="#64748b" />
        <path d="M450 198 L450 166 M374 230 L350 206 M526 230 L550 206 M360 306 L324 306 M540 306 L576 306" stroke="#2563eb" stroke-width="14" stroke-linecap="round" />`;
    case "document":
      return `
        <path d="M360 196 H506 L560 250 V416 H360 Z" fill="#ffffff" stroke="#2563eb" stroke-width="14" />
        <path d="M506 196 V250 H560" fill="none" stroke="#94a3b8" stroke-width="14" stroke-linejoin="round" />
        <rect x="392" y="286" width="126" height="14" rx="7" fill="#64748b" />
        <rect x="392" y="322" width="96" height="14" rx="7" fill="#f97316" />
        <rect x="392" y="358" width="138" height="14" rx="7" fill="#facc15" />`;
    case "data":
      return `
        <rect x="344" y="338" width="52" height="78" rx="10" fill="#2563eb" />
        <rect x="424" y="292" width="52" height="124" rx="10" fill="#f97316" />
        <rect x="504" y="236" width="52" height="180" rx="10" fill="#facc15" />
        <path d="M334 246 C388 260 428 236 466 202 C500 172 536 166 582 182" fill="none" stroke="#64748b" stroke-width="14" stroke-linecap="round" />
        <circle cx="582" cy="182" r="18" fill="#2563eb" />`;
    case "process":
      return `
        <circle cx="356" cy="306" r="46" fill="#2563eb" />
        <circle cx="450" cy="306" r="46" fill="#f97316" />
        <circle cx="544" cy="306" r="46" fill="#facc15" />
        <path d="M396 306 H410 M490 306 H504" stroke="#64748b" stroke-width="14" stroke-linecap="round" />
        <path d="M504 270 L544 306 L504 342" fill="none" stroke="#64748b" stroke-width="12" stroke-linecap="round" stroke-linejoin="round" />`;
    case "network":
      return `
        <path d="M372 354 L450 238 L536 356 M372 354 H536" fill="none" stroke="#94a3b8" stroke-width="12" stroke-linecap="round" />
        <circle cx="450" cy="238" r="42" fill="#2563eb" />
        <circle cx="372" cy="354" r="42" fill="#f97316" />
        <circle cx="536" cy="356" r="42" fill="#facc15" />
        <circle cx="450" cy="238" r="16" fill="#ffffff" />
        <circle cx="372" cy="354" r="16" fill="#ffffff" />
        <circle cx="536" cy="356" r="16" fill="#ffffff" />`;
    case "security":
      return `
        <path d="M450 190 L560 236 V312 C560 376 520 414 450 438 C380 414 340 376 340 312 V236 Z" fill="#2563eb" />
        <path d="M450 222 L522 252 V312 C522 356 498 384 450 404 C402 384 378 356 378 312 V252 Z" fill="#bfdbfe" />
        <rect x="408" y="306" width="84" height="66" rx="14" fill="#f97316" />
        <path d="M426 306 V282 C426 252 474 252 474 282 V306" fill="none" stroke="#64748b" stroke-width="14" stroke-linecap="round" />`;
    case "education":
      return `
        <path d="M314 270 L450 202 L586 270 L450 338 Z" fill="#2563eb" />
        <path d="M364 318 V378 C408 416 492 416 536 378 V318 L450 360 Z" fill="#facc15" />
        <path d="M586 270 V354" stroke="#64748b" stroke-width="12" stroke-linecap="round" />
        <circle cx="586" cy="372" r="16" fill="#f97316" />
        <rect x="382" y="388" width="136" height="22" rx="11" fill="#94a3b8" />`;
    default:
      return `
        <circle cx="390" cy="284" r="72" fill="#2563eb" />
        <rect x="450" y="224" width="112" height="112" rx="28" fill="#f97316" />
        <path d="M340 388 H560 L508 314 H392 Z" fill="#facc15" />
        <circle cx="506" cy="278" r="34" fill="#ffffff" opacity="0.8" />
        <rect x="372" y="252" width="96" height="18" rx="9" fill="#bfdbfe" />`;
  }
}

function renderDiagramSvg(diagram) {
  const nodes = normalizeDiagramNodes(diagram.nodes);
  const edges = normalizeDiagramEdges(diagram.edges, nodes);
  const layout = layoutDiagram(nodes, diagram.diagramType);
  const width = 900;
  const height = layout.height;
  const nodeWidth = 240;
  const nodeHeight = 92;
  const title = escapeXml(diagram.title || "Diagram");
  const typeLabel = escapeXml(labelForDiagramType(diagram.diagramType));
  const nodeById = new Map(layout.nodes.map((node) => [node.id, node]));

  const edgeSvg = edges.map((edge, index) => {
    const from = nodeById.get(edge.from);
    const to = nodeById.get(edge.to);
    if (!from || !to) {
      return "";
    }

    const start = edgePoint(from, to, nodeWidth, nodeHeight, "start");
    const end = edgePoint(to, from, nodeWidth, nodeHeight, "end");
    const midX = (start.x + end.x) / 2;
    const midY = (start.y + end.y) / 2;
    const curve = Math.abs(start.x - end.x) > 20
      ? `C ${midX} ${start.y}, ${midX} ${end.y}, ${end.x} ${end.y}`
      : `L ${end.x} ${end.y}`;
    const label = truncate(edge.label || "", 32);
    const labelDy = index % 2 === 0 ? -10 : 18;

    return `
      <path d="M ${start.x} ${start.y} ${curve}" fill="none" stroke="#4b5563" stroke-width="3" marker-end="url(#arrow)" />
      ${label ? `<text x="${midX}" y="${midY + labelDy}" class="edge-label">${escapeXml(label)}</text>` : ""}
    `;
  }).join("\n");

  const nodeSvg = layout.nodes.map((node, index) => {
    const hue = ["#e0f2fe", "#dcfce7", "#fef3c7", "#ede9fe", "#fee2e2", "#e5e7eb"][index % 6];
    return `
      <g transform="translate(${node.x}, ${node.y})">
        <rect width="${nodeWidth}" height="${nodeHeight}" rx="14" fill="${hue}" stroke="#111827" stroke-width="2" />
        ${textLines(node.label, 22).map((line, lineIndex) =>
          `<text x="18" y="${30 + lineIndex * 20}" class="node-title">${escapeXml(line)}</text>`
        ).join("\n")}
        ${textLines(node.detail, 34).slice(0, 2).map((line, lineIndex) =>
          `<text x="18" y="${62 + lineIndex * 16}" class="node-detail">${escapeXml(line)}</text>`
        ).join("\n")}
      </g>
    `;
  }).join("\n");

  const svg = `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" role="img" aria-label="${title}">
  <defs>
    <marker id="arrow" markerWidth="12" markerHeight="12" refX="10" refY="6" orient="auto" markerUnits="strokeWidth">
      <path d="M 0 0 L 12 6 L 0 12 z" fill="#4b5563" />
    </marker>
    <style>
      .title { font: 700 32px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #111827; }
      .type { font: 600 16px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #4b5563; text-transform: uppercase; letter-spacing: 1px; }
      .node-title { font: 700 17px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #111827; }
      .node-detail { font: 500 13px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #374151; }
      .edge-label { font: 600 13px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; fill: #374151; text-anchor: middle; paint-order: stroke; stroke: #ffffff; stroke-width: 5px; stroke-linejoin: round; }
    </style>
  </defs>
  <rect width="100%" height="100%" fill="#ffffff" />
  <text x="42" y="52" class="title">${title}</text>
  <text x="42" y="80" class="type">${typeLabel}</text>
  ${edgeSvg}
  ${nodeSvg}
</svg>`;

  return { svg, width, height };
}

function normalizeDiagramNodes(nodes) {
  const source = Array.isArray(nodes) && nodes.length > 0 ? nodes : [
    { id: "selection", label: "Selected idea", detail: "Marked PDF content" }
  ];

  return source.slice(0, 8).map((node, index) => ({
    id: String(node.id || `node-${index + 1}`),
    label: String(node.label || `Step ${index + 1}`),
    detail: String(node.detail || "")
  }));
}

function normalizeDiagramEdges(edges, nodes) {
  const ids = new Set(nodes.map((node) => node.id));
  const source = Array.isArray(edges) ? edges : [];
  const valid = source
    .filter((edge) => ids.has(String(edge.from)) && ids.has(String(edge.to)))
    .slice(0, 12)
    .map((edge) => ({
      from: String(edge.from),
      to: String(edge.to),
      label: String(edge.label || "")
    }));

  if (valid.length > 0 || nodes.length < 2) {
    return valid;
  }

  return nodes.slice(1).map((node, index) => ({
    from: nodes[index].id,
    to: node.id,
    label: "leads to"
  }));
}

function layoutDiagram(nodes, diagramType) {
  if (diagramType === "timeline" || diagramType === "process" || diagramType === "flowchart") {
    const top = 125;
    const gap = 132;
    return {
      height: Math.max(330, top + nodes.length * gap),
      nodes: nodes.map((node, index) => ({
        ...node,
        x: 330,
        y: top + index * gap
      }))
    };
  }

  const columns = Math.min(3, Math.max(1, Math.ceil(Math.sqrt(nodes.length))));
  const rows = Math.ceil(nodes.length / columns);
  const startX = columns === 1 ? 330 : columns === 2 ? 190 : 70;
  const gapX = columns === 1 ? 0 : 295;
  const gapY = 145;
  const top = 130;

  return {
    height: Math.max(360, top + rows * gapY + 35),
    nodes: nodes.map((node, index) => ({
      ...node,
      x: startX + (index % columns) * gapX,
      y: top + Math.floor(index / columns) * gapY
    }))
  };
}

function edgePoint(from, to, width, height, mode) {
  const fromCenter = { x: from.x + width / 2, y: from.y + height / 2 };
  const toCenter = { x: to.x + width / 2, y: to.y + height / 2 };
  const dx = toCenter.x - fromCenter.x;
  const dy = toCenter.y - fromCenter.y;

  if (Math.abs(dx) > Math.abs(dy)) {
    return {
      x: fromCenter.x + (dx > 0 ? width / 2 : -width / 2),
      y: fromCenter.y
    };
  }

  return {
    x: fromCenter.x,
    y: fromCenter.y + (dy > 0 ? height / 2 : -height / 2)
  };
}

function labelForDiagramType(type) {
  return String(type || "concept_map").replace(/_/g, " ");
}

function textLines(text, maxLength) {
  const words = String(text || "").trim().split(/\s+/).filter(Boolean);
  const lines = [];
  let current = "";

  for (const word of words) {
    const next = current ? `${current} ${word}` : word;
    if (next.length > maxLength && current) {
      lines.push(current);
      current = word;
    } else {
      current = next;
    }
  }

  if (current) {
    lines.push(current);
  }

  return lines.length ? lines.map((line) => truncate(line, maxLength + 3)) : [""];
}

function truncate(text, maxLength) {
  const value = String(text || "");
  return value.length > maxLength ? `${value.slice(0, Math.max(0, maxLength - 1))}…` : value;
}

function escapeXml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll("\"", "&quot;");
}

function parseBoolean(value) {
  const normalized = String(value || "").trim().toLowerCase();
  if (["1", "true", "yes", "on", "enabled"].includes(normalized)) {
    return true;
  }

  if (["0", "false", "no", "off", "disabled"].includes(normalized)) {
    return false;
  }

  return false;
}

async function readJson(request) {
  const chunks = [];
  for await (const chunk of request) {
    chunks.push(chunk);
  }
  const raw = Buffer.concat(chunks).toString("utf8");
  return raw ? JSON.parse(raw) : {};
}

function sendJson(response, status, body) {
  send(response, status, JSON.stringify(body), "application/json; charset=utf-8");
}

function send(response, status, body = "", contentType = "text/plain; charset=utf-8") {
  response.writeHead(status, {
    "Content-Type": contentType,
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type"
  });
  response.end(body);
}

function loadEnv(path) {
  if (!existsSync(path)) {
    return;
  }

  const content = readFileSync(path, "utf8");
  for (const line of content.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) {
      continue;
    }

    const equals = trimmed.indexOf("=");
    if (equals === -1) {
      continue;
    }

    const key = trimmed.slice(0, equals).trim();
    const value = trimmed.slice(equals + 1).trim().replace(/^["']|["']$/g, "");
    if (!Object.hasOwn(process.env, key)) {
      process.env[key] = value;
    }
  }
}
