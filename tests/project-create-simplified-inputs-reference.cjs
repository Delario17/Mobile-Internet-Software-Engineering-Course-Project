const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');

const page = read('entry/src/main/ets/presentation/pages/ProjectCreatePage.ets');
const index = read('entry/src/main/ets/pages/Index.ets');
const strings = read('entry/src/main/resources/base/element/string.json');

for (const removed of [
  '@Prop script:', '@Prop terms:', 'onScriptChange:', 'onTermsChange:',
  "app.string.script_label", "app.string.script_placeholder",
  "app.string.terms_label", "app.string.terms_placeholder"
]) {
  assert.ok(!page.includes(removed), `new-project page still exposes removed field: ${removed}`);
}

for (const removedWiring of [
  'script: this.uiState.script', 'terms: this.uiState.terms',
  'onScriptChange:', 'onTermsChange:'
]) {
  assert.ok(!index.includes(removedWiring),
    `Index still wires a removed new-project input: ${removedWiring}`);
}

assert.ok(page.includes("app.string.optional_inputs_title") && page.includes('onOutlineChange'),
  'the outline input must remain available');
assert.ok(!strings.includes('"name": "script_label"') &&
  !strings.includes('"name": "terms_label"'),
  'removed page-only strings must not remain in resources');

for (const removedText of [
  'create_project_subtitle',
  'record_whole_desc',
  'import_audio_desc',
  'optional_inputs_desc',
  'outline_label'
]) {
  assert.ok(!page.includes(`app.string.${removedText}`),
    `new-project page still shows removed helper text: ${removedText}`);
  assert.ok(!strings.includes(`"name": "${removedText}"`),
    `removed helper text remains in resources: ${removedText}`);
}
assert.ok(strings.includes('"name": "optional_inputs_title", "value": "提纲 · 可选"'),
  'the optional outline section must use its concise title');
assert.ok(!page.includes('project_name_placeholder') && !page.includes('outline_placeholder') &&
  !strings.includes('"name": "project_name_placeholder"') &&
  !strings.includes('"name": "outline_placeholder"'),
  'project name and outline inputs must not show placeholders');
assert.match(page, /project_name_label'[\s\S]*?\.fontSize\(17\)[\s\S]*?\.fontWeight\(FontWeight\.Medium\)/,
  'the project name label must use a readable section-title size');

console.log('PASS: new-project page keeps only the useful outline input');
