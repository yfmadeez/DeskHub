'use strict';

// Decides which pages go on which sheet. The preview and the printer both follow this plan, so what
// you see is what comes out.

// "1-3, 5, 8-" for a document of `count` pages. Returns null if the text makes no sense.
function parsePages(text, count) {
  const out = [];
  for (const part of text.split(/[,;]/).map((s) => s.trim()).filter(Boolean)) {
    const m = /^(\d*)\s*(-?)\s*(\d*)$/.exec(part);
    if (!m || (!m[1] && !m[3]) || (!m[2] && m[3])) return null;
    const from = m[1] ? +m[1] : 1;
    const to = m[2] ? (m[3] ? +m[3] : count) : from;
    if (from < 1 || to < from || from > count) return null;
    for (let i = from; i <= Math.min(to, count); i++) out.push(i);
  }
  return out.length ? out : null;
}

const GRIDS = { 1: [1, 1], 2: [2, 1], 4: [2, 2], 6: [3, 2], 9: [3, 3] };

// How large the pages come out in this grid, on paper of w by h.
const fitIn = (page, w, h, cols, rows) => Math.min(w / cols / page.w, h / rows / page.h);

// o: { pages: [1, 2, ...], perSheet, direction, reverse }; sizes: [{ w, h }] of all pages.
function planSheets(o, sizes, paper) {
  const short = Math.min(paper.w, paper.h);
  const long = Math.max(paper.w, paper.h);
  const [a, b] = GRIDS[o.perSheet];
  const sheets = [];
  for (let i = 0; i < o.pages.length; i += o.perSheet) {
    const pages = o.pages.slice(i, i + o.perSheet);
    const first = sizes[pages[0] - 1];
    let best = null;
    // Portrait first, so that it wins when both are equally good
    for (const landscape of o.direction === 'auto' ? [false, true] : [o.direction === 'landscape']) {
      for (const [cols, rows] of a === b ? [[a, b]] : [[a, b], [b, a]]) {
        const zoom = landscape ? fitIn(first, long, short, cols, rows) : fitIn(first, short, long, cols, rows);
        if (!best || zoom > best.zoom + 1e-6) best = { pages, landscape, cols, rows, zoom };
      }
    }
    delete best.zoom;
    sheets.push(best);
  }
  return o.reverse ? sheets.reverse() : sheets;
}
