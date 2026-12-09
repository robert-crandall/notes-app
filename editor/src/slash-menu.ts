import type { Editor } from "@tiptap/core";

export interface SlashCommandItem {
  id: string;
  label: string;
  description: string;
  keywords: string[];
  shortcut?: string;
  run: (editor: Editor, range: { from: number; to: number }) => void;
}

export const SLASH_COMMANDS: SlashCommandItem[] = [
  {
    id: "h1",
    label: "Heading 1",
    description: "Top-level section title",
    keywords: ["h1", "heading", "title"],
    shortcut: "#",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).setNode("heading", { level: 1 }).run(),
  },
  {
    id: "h2",
    label: "Heading 2",
    description: "Major section heading",
    keywords: ["h2", "heading", "subtitle"],
    shortcut: "##",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).setNode("heading", { level: 2 }).run(),
  },
  {
    id: "h3",
    label: "Heading 3",
    description: "Subsection heading",
    keywords: ["h3", "heading"],
    shortcut: "###",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).setNode("heading", { level: 3 }).run(),
  },
  {
    id: "bullet",
    label: "Bullet List",
    description: "Unordered list",
    keywords: ["ul", "bullet", "list"],
    shortcut: "-",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).toggleBulletList().run(),
  },
  {
    id: "ordered",
    label: "Numbered List",
    description: "Ordered sequence",
    keywords: ["ol", "number", "ordered", "list"],
    shortcut: "1.",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).toggleOrderedList().run(),
  },
  {
    id: "todo",
    label: "Checklist",
    description: "Interactive task list",
    keywords: ["todo", "task", "check", "checkbox"],
    shortcut: "[]",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).toggleTaskList().run(),
  },
  {
    id: "table",
    label: "Table",
    description: "3x3 table with header row",
    keywords: ["table", "grid"],
    run: (editor, range) =>
      editor
        .chain()
        .focus()
        .deleteRange(range)
        .insertTable({ rows: 3, cols: 3, withHeaderRow: true })
        .run(),
  },
  {
    id: "code",
    label: "Code Block",
    description: "Fenced code block",
    keywords: ["code", "fence", "snippet", "pre"],
    shortcut: "```",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).toggleCodeBlock().run(),
  },
  {
    id: "quote",
    label: "Blockquote",
    description: "Quoted text",
    keywords: ["quote", "blockquote"],
    shortcut: ">",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).toggleBlockquote().run(),
  },
  {
    id: "callout-note",
    label: "Note Alert",
    description: "Markdown [!NOTE] callout",
    keywords: ["note", "callout", "alert", "info"],
    run: (editor, range) =>
      editor
        .chain()
        .focus()
        .deleteRange(range)
        .insertContent({
          type: "callout",
          attrs: { kind: "note", title: null, fold: null },
          content: [{ type: "paragraph" }],
        })
        .run(),
  },
  {
    id: "callout-tip",
    label: "Tip Alert",
    description: "Markdown [!TIP] callout",
    keywords: ["tip", "callout", "alert", "hint"],
    run: (editor, range) =>
      editor
        .chain()
        .focus()
        .deleteRange(range)
        .insertContent({
          type: "callout",
          attrs: { kind: "tip", title: null, fold: null },
          content: [{ type: "paragraph" }],
        })
        .run(),
  },
  {
    id: "callout-warning",
    label: "Warning Alert",
    description: "Markdown [!WARNING] callout",
    keywords: ["warning", "warn", "callout", "alert", "caution"],
    run: (editor, range) =>
      editor
        .chain()
        .focus()
        .deleteRange(range)
        .insertContent({
          type: "callout",
          attrs: { kind: "warning", title: null, fold: null },
          content: [{ type: "paragraph" }],
        })
        .run(),
  },
  {
    id: "divider",
    label: "Divider",
    description: "Horizontal rule",
    keywords: ["hr", "divider", "rule", "line"],
    shortcut: "---",
    run: (editor, range) =>
      editor.chain().focus().deleteRange(range).setHorizontalRule().run(),
  },
];

export class SlashMenuController {
  private editor: Editor;
  private el: HTMLDivElement;
  private isOpen = false;
  private activeIndex = 0;
  private filtered: SlashCommandItem[] = SLASH_COMMANDS;
  private range: { from: number; to: number } | null = null;

  constructor(editor: Editor) {
    this.editor = editor;
    this.el = document.createElement("div");
    this.el.className = "slash-menu";
    this.el.style.display = "none";
    document.body.appendChild(this.el);

    this.editor.on("selectionUpdate", () => this.sync());
    this.editor.on("update", () => this.sync());

    document.addEventListener("keydown", (e) => this.handleKeyDown(e), true);
    document.addEventListener("mousedown", (e) => {
      if (this.isOpen && !this.el.contains(e.target as Node)) {
        this.close();
      }
    });
  }

  private findTrigger(): { query: string; range: { from: number; to: number } } | null {
    if (!this.editor.isEditable) return null;
    const { state } = this.editor;
    const { selection } = state;
    if (!selection.empty) return null;

    const $from = selection.$from;
    if ($from.parent.type.spec.code) return null;

    const textBefore = $from.parent.textBetween(0, $from.parentOffset, undefined, "\ufffc");
    const match = /(?:^|\s)\/([a-zA-Z0-9-]*)$/.exec(textBefore);
    if (!match) return null;

    const query = match[1];
    const slashOffset = textBefore.lastIndexOf("/");
    const from = $from.start() + slashOffset;
    const to = selection.from;
    return { query, range: { from, to } };
  }

  private sync() {
    const trigger = this.findTrigger();
    if (!trigger) {
      this.close();
      return;
    }

    const q = trigger.query.toLowerCase();
    const matches = SLASH_COMMANDS.filter(
      (item) =>
        !q ||
        item.label.toLowerCase().includes(q) ||
        item.keywords.some((k) => k.includes(q)),
    );

    if (matches.length === 0) {
      this.close();
      return;
    }

    this.filtered = matches;
    this.range = trigger.range;
    if (this.activeIndex >= matches.length) this.activeIndex = 0;
    this.openAndPosition();
  }

  private openAndPosition() {
    this.isOpen = true;
    this.render();
    this.el.style.display = "block";

    const coords = this.editor.view.coordsAtPos(this.editor.state.selection.from);
    const menuHeight = Math.min(this.el.offsetHeight || 280, 320);
    const spaceBelow = window.innerHeight - coords.bottom;
    const top =
      spaceBelow > menuHeight + 12
        ? coords.bottom + 6
        : Math.max(8, coords.top - menuHeight - 6);
    const left = Math.min(coords.left, window.innerWidth - 280);

    this.el.style.top = `${top}px`;
    this.el.style.left = `${Math.max(12, left)}px`;
  }

  private render() {
    this.el.innerHTML = "";
    this.filtered.forEach((item, index) => {
      const row = document.createElement("button");
      row.type = "button";
      row.className = `slash-item${index === this.activeIndex ? " is-active" : ""}`;
      row.innerHTML = `
        <span class="slash-item-main">
          <span class="slash-item-label">${item.label}</span>
          <span class="slash-item-desc">${item.description}</span>
        </span>
        ${item.shortcut ? `<span class="slash-item-key">${item.shortcut}</span>` : ""}
      `;
      row.addEventListener("mouseenter", () => {
        this.activeIndex = index;
        this.updateActiveClass();
      });
      row.addEventListener("mousedown", (e) => {
        e.preventDefault();
        this.execute(item);
      });
      this.el.appendChild(row);
    });
  }

  private updateActiveClass() {
    const children = this.el.querySelectorAll(".slash-item");
    children.forEach((el, idx) => {
      el.classList.toggle("is-active", idx === this.activeIndex);
    });
  }

  private execute(item: SlashCommandItem) {
    if (!this.range) return;
    const range = this.range;
    this.close();
    item.run(this.editor, range);
  }

  private handleKeyDown(e: KeyboardEvent) {
    if (!this.isOpen) return;
    if (e.key === "ArrowDown") {
      e.preventDefault();
      e.stopPropagation();
      this.activeIndex = (this.activeIndex + 1) % this.filtered.length;
      this.updateActiveClass();
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      e.stopPropagation();
      this.activeIndex = (this.activeIndex - 1 + this.filtered.length) % this.filtered.length;
      this.updateActiveClass();
    } else if (e.key === "Enter") {
      e.preventDefault();
      e.stopPropagation();
      const item = this.filtered[this.activeIndex];
      if (item) this.execute(item);
    } else if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      this.close();
    }
  }

  public close() {
    if (!this.isOpen) return;
    this.isOpen = false;
    this.range = null;
    this.activeIndex = 0;
    this.el.style.display = "none";
  }
}
