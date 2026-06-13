// Future integration skeletons only.
//
// These adapters are intentionally not imported by server.mjs and do not make
// network calls. They document the intended boundaries for CopilotKit AG-UI,
// A2UI, and Linkup without implying the current runtime uses those services.

export const FUTURE_INTEGRATION_STATUS = Object.freeze({
  copilotKitAgUi: "planned",
  a2ui: "planned",
  linkup: "planned",
  runtimeEnabled: false
});

export class CopilotKitAgUiEventStreamSkeleton {
  constructor({ runId = "pending-run", userId = "local-user" } = {}) {
    this.runId = runId;
    this.userId = userId;
  }

  runStarted({ commandText, selectedText }) {
    return this.event("run_started", {
      commandText,
      selectedTextLength: String(selectedText || "").length
    });
  }

  toolCallStarted({ toolName, input }) {
    return this.event("tool_call_started", {
      toolName,
      inputPreview: JSON.stringify(input || {}).slice(0, 240)
    });
  }

  runFinished({ objectKind, title }) {
    return this.event("run_finished", {
      objectKind,
      title
    });
  }

  event(type, payload = {}) {
    return {
      type,
      runId: this.runId,
      userId: this.userId,
      timestamp: new Date().toISOString(),
      payload
    };
  }
}

export class A2UIComponentSkeleton {
  static imageControls({ palette = ["blue", "gray", "orange", "yellow"], aspectRatio = "4:3" } = {}) {
    return {
      kind: "a2ui.component",
      name: "FlatImageControls",
      version: "0.0-skeleton",
      enabled: false,
      props: {
        palette,
        aspectRatio,
        controls: [
          { type: "segmented", id: "style", options: ["flat", "icon", "infographic"] },
          { type: "select", id: "palette", options: palette },
          { type: "button", id: "regenerate", label: "Regenerate" }
        ]
      }
    };
  }

  static diagramControls({ diagramTypes = ["flowchart", "concept_map", "timeline"] } = {}) {
    return {
      kind: "a2ui.component",
      name: "DiagramControls",
      version: "0.0-skeleton",
      enabled: false,
      props: {
        controls: [
          { type: "select", id: "diagramType", options: diagramTypes },
          { type: "button", id: "simplify", label: "Simplify" }
        ]
      }
    };
  }
}

export class LinkupRetrievalSkeleton {
  constructor({ apiKey = undefined } = {}) {
    this.apiKey = apiKey;
  }

  async search(_query) {
    return {
      enabled: false,
      provider: "linkup",
      results: [],
      note: "Skeleton only. Linkup retrieval is not active in this backend."
    };
  }

  async fetch(_url) {
    return {
      enabled: false,
      provider: "linkup",
      content: "",
      note: "Skeleton only. Linkup fetch is not active in this backend."
    };
  }
}
