const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');

const previewPage = read('entry/src/main/ets/presentation/pages/PreviewPage.ets');
const indexPage = read('entry/src/main/ets/pages/Index.ets');
const previewWiringStart = indexPage.indexOf('PreviewPage({');
const previewWiringEnd = indexPage.indexOf('})', previewWiringStart);
const previewWiring = indexPage.slice(previewWiringStart, previewWiringEnd);

assert.ok(!previewPage.includes("import { AudioTimelineStrip }"),
  'the full-film page must not import the source/output timeline strip');
assert.ok(!previewPage.includes('AudioTimelineStrip({'),
  'the full-film page must not render the two timeline bars');
assert.ok(!previewPage.includes('hasTimeline:'),
  'the full-film page no longer needs a timeline-presence parameter');
assert.ok(previewWiringStart >= 0 && !previewWiring.includes('hasTimeline:'),
  'Index must not pass an obsolete timeline parameter to PreviewPage');
assert.ok(previewPage.includes("$r('app.string.play_film')") &&
  previewPage.includes("$r('app.string.compare_source')"),
  'removing the bars must preserve full-film and source playback actions');

console.log('PASS: full-film page omits the source/output timeline bars');
