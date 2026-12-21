const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');

const editorPage = read('entry/src/main/ets/presentation/pages/TranscriptEditorPage.ets');
const segmentItem = read('entry/src/main/ets/presentation/components/TranscriptSegmentItem.ets');

assert.match(editorPage, /@Prop\s+segments:\s*SegmentItemUiModel\[\]\s*=\s*\[\]/,
  'the editor must observe replacement segment arrays after a transcript edit');
assert.match(segmentItem, /@Prop\s+item:\s*SegmentItemUiModel\s*=/,
  'a keyed segment row must observe the replacement item with its latest text');
assert.ok(editorPage.includes("segment.id + ':' + segment.text"),
  'the segment text must participate in the row key so ArkUI rebuilds an edited row immediately');
assert.ok(editorPage.includes('segment.usesReplacement.toString()'),
  'the source/replacement state must participate in the row key so restore updates immediately');

console.log('PASS: transcript text refresh bindings are reactive');
