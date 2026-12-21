const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const editor = fs.readFileSync(path.join(root,
  'entry/src/main/ets/presentation/pages/TranscriptEditorPage.ets'), 'utf8');
const strings = fs.readFileSync(path.join(root,
  'entry/src/main/resources/base/element/string.json'), 'utf8');

assert.ok(!editor.includes("$r('app.string.more_actions')"),
  '录音编辑页不应再显示更多操作按钮');
assert.ok(!strings.includes('"name": "more_actions"'),
  '已移除的更多操作文案不应继续保留');
assert.match(editor, /Button\(\$r\('app\.string\.modify_text'\)\)[\s\S]*?\.width\('100%'\)/,
  '修改文字按钮应占满可用宽度');

console.log('PASS: transcript editor actions are simplified');
