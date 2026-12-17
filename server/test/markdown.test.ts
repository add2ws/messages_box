import { describe, expect, test } from 'bun:test';
import { extractPlainSummary, extractTitle } from '../src/markdown.ts';

describe('markdown helpers', () => {
  test('extracts H1 title skipping leading blank lines and BOM', () => {
    const md = '\uFEFF\n  \n# 每日简报：系统状态   #\n\n正文内容';
    expect(extractTitle(md, '2026-01-01.md')).toBe('每日简报：系统状态');
  });

  test('falls back to basename without .md when first content line is not H1', () => {
    const md = '## 二级标题\n\n正文';
    expect(extractTitle(md, '/tmp/pending/001-weekly-report.md')).toBe('001-weekly-report');
  });

  test('extracts clean plain summary stripping markdown syntax and truncating', () => {
    const md = [
      '# 标题',
      '',
      '这是 **加粗** 和 `行内代码` 以及 [链接文字](https://example.com)。',
      '',
      '![图片](https://example.com/a.png)',
      '',
      '- 列表一',
      '- [x] 已完成任务',
      '',
      '```ts',
      'const x = 1;',
      '```',
      '',
      '| A | B |',
      '| --- | --- |',
      '| 1 | 2 |',
    ].join('\n');

    const summary = extractPlainSummary(md, 120);
    expect(summary).not.toContain('**');
    expect(summary).not.toContain('```');
    expect(summary).not.toContain('https://example.com');
    expect(summary).toContain('标题');
    expect(summary).toContain('加粗');
    expect(summary).toContain('链接文字');
    expect(summary).toContain('已完成任务');
  });

  test('truncates long summary cleanly with ellipsis', () => {
    const longText = '测试文字'.repeat(50);
    const summary = extractPlainSummary(longText, 20);
    expect(Array.from(summary).length).toBe(21);
    expect(summary.endsWith('…')).toBe(true);
  });
});
