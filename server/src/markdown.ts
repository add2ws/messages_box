import path from 'node:path';

/**
 * Extracts title from the first non-empty line if it is a level-1 ATX heading (`# Title`).
 * Otherwise falls back to the filename without `.md` extension.
 */
export function extractTitle(markdown: string, fallbackName = '未命名消息'): string {
  const cleaned = markdown.replace(/^\uFEFF/, '');
  const lines = cleaned.split(/\r?\n/);

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    const match = /^#\s+(.+?)\s*#*$/.exec(trimmed);
    if (match && match[1]) {
      return match[1].trim();
    }
    break;
  }

  const base = path.basename(fallbackName).replace(/\.md$/i, '').trim();
  return base || '未命名消息';
}

/**
 * Strips common Markdown syntax to produce a clean plain-text preview for notifications and list items.
 */
export function extractPlainSummary(markdown: string, maxLength = 120): string {
  let text = markdown.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n');

  // Remove fenced code block markers while preserving inner text
  text = text.replace(/^[ \t]*(?:```|~~~)[^\n]*\n?/gm, '');
  // Replace images ![alt](url) with alt text (or empty)
  text = text.replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1');
  // Replace links [label](url) with label
  text = text.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1');
  // Strip inline code backticks
  text = text.replace(/`([^`]*)`/g, '$1');
  // Strip ATX headings and blockquote prefixes
  text = text.replace(/^[ \t]{0,3}#{1,6}[ \t]+/gm, '');
  text = text.replace(/^[ \t]*>[ \t]?/gm, '');
  // Strip task list and unordered/ordered list prefixes
  text = text.replace(/^[ \t]*[-*+][ \t]+\[[ xX]\][ \t]+/gm, '');
  text = text.replace(/^[ \t]*[-*+][ \t]+/gm, '');
  text = text.replace(/^[ \t]*\d+\.[ \t]+/gm, '');
  // Remove horizontal rules and table separator lines
  text = text.replace(/^[ \t]*([-*_])(?:\s*\1){2,}[ \t]*$/gm, ' ');
  text = text.replace(/^[ \t]*\|?(?:\s*:?-+:?\s*\|)+\s*$/gm, ' ');
  // Replace table pipes and emphasis markers
  text = text.replace(/\|/g, ' ');
  text = text.replace(/(\*\*|__|~~|\*|_)/g, '');
  // Collapse whitespace
  text = text.replace(/\s+/g, ' ').trim();

  if (maxLength <= 0) return '';
  const chars = Array.from(text);
  if (chars.length <= maxLength) {
    return text;
  }
  return `${chars.slice(0, maxLength).join('').trimEnd()}…`;
}
