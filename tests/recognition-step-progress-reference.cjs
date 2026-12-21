const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');

const page = read('entry/src/main/ets/presentation/pages/RecognitionPage.ets');
const steps = read('entry/src/main/ets/presentation/components/OperationProgressView.ets');

assert.ok(page.includes('progressPercent: this.progressPercent'),
  '整理录音页必须把同一进度百分比传给五步进度组件');
assert.ok(steps.includes('@Prop progressPercent: number = 0;'),
  '五步进度组件必须响应进度百分比变化');
for (const boundary of [20, 40, 60, 80]) {
  assert.ok(steps.includes(`this.progressPercent < ${boundary}`),
    `五步进度必须包含 ${boundary}% 的阶段边界`);
}
assert.ok(steps.includes('Math.max(this.phaseStep(), this.progressStep())'),
  '当前步骤必须同时采用识别阶段和全局进度中靠后的结果');
assert.ok(steps.includes('index === this.currentStep()') &&
  steps.includes('index < this.currentStep()'),
  '当前步骤与已完成步骤必须使用不同视觉状态');

const viewModel = read('entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets');
assert.ok(steps.includes('index === this.currentStep()') &&
  !steps.includes('StageRow(index: number, label: ResourceStr, currentStep: number)'),
  '步骤行必须直接读取响应式进度，不能缓存 Builder 的步骤值参数');
assert.ok(viewModel.includes('recognitionOverallProgress(') &&
  viewModel.includes('20 + Math.round(localPercent * 40 / 100)') &&
  viewModel.includes('40 + Math.round(localPercent * 20 / 100)') &&
  viewModel.includes('60 + Math.round(localPercent * 20 / 100)') &&
  viewModel.includes('80 + Math.round(localPercent * 20 / 100)'),
  '识别阶段必须映射为连续的五步整体进度，转写区间同时推进文字与对齐步骤');
assert.ok(viewModel.includes("normalized.indexOf('DETECT') >= 0") &&
  !viewModel.includes("normalized.indexOf('SEGMENT') >= 0 || normalized.indexOf('DETECT') >= 0"),
  '语音检测发生在识别前，必须归入读取阶段以保持整体进度单调');

const recognizer = read('entry/src/main/ets/infrastructure/huawei/speech/CoreSpeechTranscriptAdapter.ets');
const useCase = read('entry/src/main/ets/application/usecase/RecognizeSourceAudioUseCase.ets');
assert.ok(recognizer.includes('segmentIndex * 1000 + segmentProgress') &&
  recognizer.includes('segmentCount * 1000'),
  '单句识别也必须按音频写入进度连续推进，不能第一次回调就跳到阶段末尾');
assert.ok(useCase.includes("stage: 'SEGMENT_RESULT'") &&
  useCase.includes("stage: 'SAVE_RESULT'"),
  '整理句子和保存结果必须分别发布进度阶段');

console.log('PASS: recognition steps advance with the published progress');
