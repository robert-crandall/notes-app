import { describe, expect, test } from "bun:test";
import { parse, save, extract } from "../vendor/lydie-markdown/src/index";

describe("vendored @lydie/markdown round-trip guarantees", () => {
  test("preserves untouched lines byte-for-byte and never injects YAML frontmatter", () => {
    const original = [
      "# Project Notes",
      "",
      "* Custom star bullet untouched",
      "* Another untouched line with [[Wiki Link]]",
      "",
      "## Checklist",
      "",
      "- [ ] First task",
      "- [x] Done task",
      "",
      "> [!NOTE]",
      "> Markdown alert stays intact.",
      "",
    ].join("\n");

    const parsed = parse(original);
    const json = parsed.doc.toJSON();
    // Edit only the first heading text
    json.content[0].content[0].text = "Updated Project Notes";

    const result = save({ original: parsed, doc: json });
    expect(result.verified).toBe(true);
    expect(result.source.startsWith("---")).toBe(false);
    expect(result.source).toContain("# Updated Project Notes");
    expect(result.source).toContain("* Custom star bullet untouched");
    expect(result.source).toContain("* Another untouched line with [[Wiki Link]]");
    expect(result.source).toContain("> [!NOTE]\n> Markdown alert stays intact.");
  });

  test("extracts headings and wikilinks for the Inspector", () => {
    const md = "# Main\n\nSee [[Projects/Roadmap]] and [[Recipes/Chili|Chili]].\n\n## Details\n\nBody.\n";
    const info = extract(md);

    expect(info.headings.map((h) => ({ level: h.level, text: h.text }))).toEqual([
      { level: 1, text: "Main" },
      { level: 2, text: "Details" },
    ]);
    expect(info.links.map((l) => l.target)).toContain("Projects/Roadmap");
    expect(info.links.map((l) => l.target)).toContain("Recipes/Chili");
  });
});
