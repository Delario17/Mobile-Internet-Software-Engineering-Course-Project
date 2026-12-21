const assert = require('node:assert/strict');
const fs = require('node:fs');

function read(path) {
  return fs.readFileSync(path, 'utf8');
}

const editor = read('entry/src/main/ets/presentation/pages/TranscriptEditorPage.ets');
const item = read('entry/src/main/ets/presentation/components/TranscriptSegmentItem.ets');
const index = read('entry/src/main/ets/pages/Index.ets');
const viewModel = read('entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets');
const strings = read('entry/src/main/resources/base/element/string.json');

assert.ok(!editor.includes("import { AudioTimelineStrip }"),
  '录音编辑页不应引用时间轴横条');
assert.ok(!editor.includes('AudioTimelineStrip({'),
  '录音编辑页不应渲染时间轴横条');
assert.ok(editor.includes("@Prop playingSegmentId: string = '';"),
  '录音编辑页应响应当前试听句段变化');
assert.ok(item.includes('@Prop playing: boolean = false;'),
  '句段卡片应响应试听状态变化');
assert.ok(editor.includes("$r('app.string.preview_selected_segment')") &&
  editor.includes("$r('app.string.stop_segment_preview')"),
  '选中句段后应提供试听和停止试听按钮');
assert.ok(index.includes('this.viewModel.playSelectedSegment()') &&
  index.includes('this.viewModel.stopPlayback()'),
  '录音编辑页试听按钮应接入播放与停止能力');
assert.match(viewModel,
  /async playSelectedSegment\(\)[\s\S]*kind: 'OUTPUT'[\s\S]*segmentId: this\.state\.selectedSegmentId[\s\S]*includePrevious: false[\s\S]*includeNext: false/,
  '单句试听只能播放选中句段');
assert.match(viewModel,
  /async stopPlayback\(\)[\s\S]*this\.state\.playingSegmentId = '';/,
  '停止试听后应立即清除句段播放状态');
assert.ok(strings.includes('"name": "preview_selected_segment", "value": "试听这句"'),
  '单句试听按钮应使用清晰的用户文案');

console.log('editor segment preview reference tests passed');
