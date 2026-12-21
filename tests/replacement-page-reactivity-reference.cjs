const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const page = fs.readFileSync(path.join(root,
  'entry/src/main/ets/presentation/pages/ReplacementTakePage.ets'), 'utf8');
const index = fs.readFileSync(path.join(root,
  'entry/src/main/ets/pages/Index.ets'), 'utf8');
const editor = fs.readFileSync(path.join(root,
  'entry/src/main/ets/presentation/pages/TranscriptEditorPage.ets'), 'utf8');
const viewModel = fs.readFileSync(path.join(root,
  'entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets'), 'utf8');
const uiState = fs.readFileSync(path.join(root,
  'entry/src/main/ets/presentation/state/AudioPatchUiState.ets'), 'utf8');

for (const declaration of [
  '@Prop segments: SegmentItemUiModel[] = [];',
  '@Prop candidates: ReplacementTakeUiModel[] = [];',
  "@Prop selectedSegmentId: string = '';",
  '@Prop phase: CaptureUiPhase = CaptureUiPhase.IDLE;',
  '@Prop countdownValue: number = 0;',
  "@Prop durationText: string = '00:00.0';"
]) {
  assert.ok(page.includes(declaration),
    `局部重录页必须响应父页面状态变化: ${declaration}`);
}

assert.ok(index.includes('phase: this.uiState.replacementCapturePhase'),
  '局部重录页必须接收 ViewModel 的录音阶段');
assert.ok(index.includes('durationText: this.uiState.replacementCaptureDurationText'),
  '局部重录页必须接收 ViewModel 的录音时长');
assert.ok(index.includes('countdownValue: this.uiState.replacementCaptureCountdown'),
  '局部重录页必须接收 ViewModel 的三秒倒计时');
assert.ok(editor.includes('this.onRerecord();'),
  '重录按钮必须在点击时调用页面导航回调');
assert.ok(page.includes('if (this.phase === CaptureUiPhase.IDLE)') &&
  page.includes("$r('app.string.stop_save_candidate')"),
  '录音阶段变化后必须把开始按钮切换为停止并保存按钮');
assert.ok(!page.includes("$r('app.string.starting_recording')"),
  '局部重录倒计时结束后必须直接进入录音状态，不显示启动中间态');
assert.ok(page.includes('this.phase === CaptureUiPhase.COUNTDOWN') &&
  page.includes('Text(this.countdownValue.toString())') &&
  viewModel.includes('this.state.replacementCaptureCountdown = 3') &&
  viewModel.includes('advanceReplacementCaptureCountdown()'),
  '局部重录必须先显示三秒倒计时，再启动录音服务');
assert.ok(page.includes("$r('app.string.replacement_recording_active')") &&
  page.includes('Text(this.durationText)'),
  '局部重录开始后必须显示正在录音状态和实时计时');
assert.ok(uiState.includes("replacementCaptureDurationText: string = '00:00.0';") &&
  viewModel.includes('startReplacementCaptureTimer()') &&
  viewModel.includes('resetReplacementCaptureTimer()') &&
  viewModel.includes('clearInterval(this.replacementCaptureTimer)'),
  '局部重录计时必须由 ViewModel 驱动并在结束时清理');
assert.ok(page.includes("$r('app.string.delete_candidate')") &&
  page.includes('getPromptAction().showDialog({') &&
  page.includes('this.confirmDeleteCandidate(candidate);') &&
  page.includes('this.onDelete(candidate.id);') &&
  index.includes('this.viewModel.deleteReplacementTake(takeId)'),
  '每个补录候选必须经过弹窗确认后再交由 ViewModel 删除');
assert.ok(page.includes("candidate.selected ?\n                  $r('app.color.primary_soft')") &&
  page.includes('width: candidate.selected ? 2 : 0') &&
  page.includes("candidate.id + '-' + candidate.selected.toString()"),
  '当前采用的补录候选必须使用强调色背景和边框高亮');
assert.ok(page.indexOf("$r('app.string.restore_source')") <
  page.indexOf("$r('app.string.candidate_versions')"),
  '恢复源录音入口必须位于候选列表开头');
assert.ok(page.includes("$r('app.string.listen_source_candidate')") &&
  page.includes('.onClick(this.onAuditionSource)') &&
  page.includes('.borderRadius(12)') &&
  index.includes('this.viewModel.auditionSelectedSource()') &&
  viewModel.includes("candidateKind: 'SOURCE'"),
  '局部重录页必须能试听当前句子的源录音');
assert.ok(page.includes("$r('app.string.listen_candidate_context')") &&
  page.includes('this.onAuditionContext(candidate.id);') &&
  index.includes('this.viewModel.auditionTakeWithContext(takeId)') &&
  viewModel.includes('async auditionTakeWithContext(takeId: string)') &&
  viewModel.includes('includePrevious: true') && viewModel.includes('includeNext: true'),
  '补录候选必须支持单句试听和前后句上下文试听');

const auditionTakeStart = viewModel.indexOf('async auditionTake(takeId: string)');
const auditionContextStart = viewModel.indexOf('async auditionTakeWithContext(takeId: string)');
const auditionTakeBody = viewModel.slice(auditionTakeStart, auditionContextStart);
assert.ok(auditionTakeBody.includes('includePrevious: false') &&
  auditionTakeBody.includes('includeNext: false'),
  '试听此候选只能播放当前这一句');

console.log('PASS: replacement page reacts to capture and candidate state');
