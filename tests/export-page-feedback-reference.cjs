const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');
const exportPage = read('entry/src/main/ets/presentation/pages/ExportPage.ets');
const index = read('entry/src/main/ets/pages/Index.ets');

assert.ok(!exportPage.includes("import { AudioTimelineStrip }") &&
  !exportPage.includes('AudioTimelineStrip({'),
  '导出成片页面必须移除两条无操作价值的时间轴');
assert.ok(index.includes('next.exportPhase === ExportUiPhase.COMPLETED') &&
  index.includes('getPromptAction().showDialog({') &&
  index.includes("$r('app.string.export_success_title')"),
  '导出成功后必须弹出明确的成功提示');

console.log('PASS: export page removes timeline bars and reports success');
