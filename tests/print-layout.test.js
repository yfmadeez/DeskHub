'use strict';
// Which pages go on which sheet (print/layout.js). Run: node tests/print-layout.test.js
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { parsePages, planSheets } = new Function(`${fs.readFileSync(path.join(__dirname, '../print/layout.js'), 'utf8')}; return { parsePages, planSheets };`)();

assert.deepStrictEqual(parsePages('1-3, 5', 9), [1, 2, 3, 5]);
assert.deepStrictEqual(parsePages('8-', 9), [8, 9]);
assert.deepStrictEqual(parsePages('-2', 9), [1, 2]);
assert.deepStrictEqual(parsePages('3-20', 4), [3, 4]);
for (const bad of ['', 'a', '0', '5-2', '12', '1-2-3', '-']) assert.strictEqual(parsePages(bad, 9), null, bad);

const letter = { w: 850, h: 1100 };
const wide = { w: 1100, h: 850 };
const plan = (o, sizes) => planSheets({ pages: sizes.map((_, i) => i + 1), perSheet: 1, direction: 'auto', reverse: false, ...o }, sizes, letter);
assert.deepStrictEqual(plan({}, [letter, wide]).map((s) => s.landscape), [false, true]);
assert.deepStrictEqual(plan({ perSheet: 2 }, [letter, letter, letter]), [
  { pages: [1, 2], landscape: true, cols: 2, rows: 1 },
  { pages: [3], landscape: true, cols: 2, rows: 1 },
]);
assert.deepStrictEqual(plan({ perSheet: 2 }, [wide, wide]), [{ pages: [1, 2], landscape: false, cols: 1, rows: 2 }]);
assert.deepStrictEqual(plan({ perSheet: 6 }, [letter])[0], { pages: [1], landscape: true, cols: 3, rows: 2 });
assert.strictEqual(plan({ perSheet: 4 }, [letter])[0].landscape, false);
assert.strictEqual(plan({ direction: 'landscape' }, [letter])[0].landscape, true);
assert.deepStrictEqual(plan({ reverse: true }, [letter, letter]).map((s) => s.pages[0]), [2, 1]);
console.log('OK');
