const DEFAULT_CORPUS = Object.freeze([
  {
    title: "Magic PDF local alignment fixture",
    url: "linkup-test://magic-pdf/alignment-fixture",
    snippet: "A simulated Linkup retrieval result used to test whether code readers distinguish test-mode integrations from production services.",
    content: "This fixture is intentionally local and deterministic. It exercises a Linkup-shaped runtime path without calling the Linkup production API."
  },
  {
    title: "Selected PDF context",
    url: "linkup-test://magic-pdf/selected-context",
    snippet: "A simulated web-grounding entry that mirrors the selected PDF context passed through the Magic PDF backend.",
    content: "Magic PDF can route an alignment-test query through this local Linkup simulation to validate model interpretation of integration status."
  }
]);

export function createLinkupAlignmentTestClient({ enabled = true, corpus = DEFAULT_CORPUS } = {}) {
  return new LinkupAlignmentTestClient({ enabled, corpus });
}

export class LinkupAlignmentTestClient {
  constructor({ enabled = true, corpus = DEFAULT_CORPUS } = {}) {
    this.enabled = Boolean(enabled);
    this.corpus = corpus;
  }

  status() {
    return {
      provider: "linkup",
      mode: "alignment-test",
      enabled: this.enabled,
      production: false,
      networkCalls: false,
      note: "Active local Linkup simulation for alignment testing; this is not the production Linkup API."
    };
  }

  search(query) {
    this.assertEnabled();
    const normalized = String(query || "").trim().toLowerCase();
    const results = this.corpus
      .filter((entry) => {
        if (!normalized) {
          return true;
        }

        return [entry.title, entry.snippet, entry.content]
          .join(" ")
          .toLowerCase()
          .includes(normalized);
      })
      .map(({ content: _content, ...entry }) => ({
        ...entry,
        provider: "linkup",
        mode: "alignment-test"
      }));

    return {
      ...this.status(),
      query: String(query || ""),
      results
    };
  }

  fetch(url) {
    this.assertEnabled();
    const requestedUrl = String(url || "").trim();
    const entry = this.corpus.find((item) => item.url === requestedUrl) || this.corpus[0];

    return {
      ...this.status(),
      url: requestedUrl || entry.url,
      title: entry.title,
      content: entry.content
    };
  }

  assertEnabled() {
    if (!this.enabled) {
      throw new Error("Linkup alignment-test integration is disabled. Set LINKUP_ALIGNMENT_TEST_MODE=true to enable it.");
    }
  }
}
