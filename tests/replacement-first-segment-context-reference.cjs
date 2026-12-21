const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = (relative) => fs.readFileSync(path.join(root, relative), 'utf8');

const indexPage = read('entry/src/main/ets/pages/Index.ets');
const viewModel = read('entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets');
const replacementPage = read('entry/src/main/ets/presentation/pages/ReplacementTakePage.ets');
const resources = read('entry/src/main/resources/base/element/string.json');

assert.ok(indexPage.includes('selectedSegmentOrder: this.uiState.selectedSegmentOrder'),
  '补录页必须接收当前句序号');
assert.ok(replacementPage.includes('@State noPreviousHintVisible: boolean = false;') &&
  replacementPage.includes('this.selectedSegmentOrder <= 1'),
  '第一句必须在补录页动作入口处拦截');
assert.ok(replacementPage.includes("Text($r('app.string.no_previous_segment'))"),
  '第一句点击后必须显示明确的页面内提示');
assert.ok(replacementPage.indexOf('return;') < replacementPage.indexOf('this.onListenPrevious();'),
  '第一句提示后必须在请求播放前返回');

const viewModelMethodStart = viewModel.indexOf('async playSelectedContext()');
const viewModelMethodEnd = viewModel.indexOf('async playSelectedSegment()', viewModelMethodStart);
const viewModelMethod = viewModel.slice(viewModelMethodStart, viewModelMethodEnd);
assert.ok(viewModelMethod.includes('this.state.selectedSegmentOrder <= 1'),
  'ViewModel 必须再次阻止第一句构造上一句播放请求');
assert.ok(viewModelMethod.indexOf('return this.current();') < viewModelMethod.indexOf('return this.openAndPlay({'),
  '首句保护必须发生在打开播放会话之前');
assert.ok(viewModelMethod.includes('segments[selectedIndex - 1].segmentId') &&
  viewModelMethod.includes('includePrevious: false') &&
  viewModelMethod.includes('includeNext: false'),
  '先听上一句结尾只能播放上一句，不能把当前句包含进来');

assert.ok(resources.includes('"no_previous_segment", "value": "当前是第一句，没有上一句"'),
  '资源中必须包含首句无上一句的提示文案');

console.log('PASS: first-segment previous-context playback regression checks');
