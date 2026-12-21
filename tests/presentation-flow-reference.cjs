const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = (relative) => fs.readFileSync(path.join(root, relative), 'utf8');

const index = read('entry/src/main/ets/pages/Index.ets');
const viewModel = read('entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets');
const state = read('entry/src/main/ets/presentation/state/AudioPatchUiState.ets');
const services = read('entry/src/main/ets/composition/ServiceRegistry.ets');
const capturePage = read('entry/src/main/ets/presentation/pages/SourceCapturePage.ets');
const projectCreatePage = read('entry/src/main/ets/presentation/pages/ProjectCreatePage.ets');
const projectStoragePage = read('entry/src/main/ets/presentation/pages/ProjectStoragePage.ets');
const uiState = read('entry/src/main/ets/presentation/state/AudioPatchUiState.ets');

const requiredUiActions = [
  'this.playOutput();',
  'this.playSource();',
  'this.playSelectedContext();',
  'this.auditionTake(takeId);',
  'this.auditionTakeWithContext(takeId);',
  'this.exportTimeline();',
  'this.createManualSegment(startSeconds, endSeconds, text);',
  'this.cancelRecognition();',
  'this.cancelCapture();',
  'this.cancelReplacementCapture();'
];
for (const action of requiredUiActions) {
  assert.ok(index.includes(action), `正式页面缺少动作接线: ${action}`);
}

assert.equal((index.match(/showUnavailable\(\);/g) || []).length, 1,
  'showUnavailable 只能用于服务注册表初始化失败，不能作为按钮动作');
assert.ok(index.includes('private async leavePreviewForExport()'),
  '从预览进入导出前必须停止播放会话');
assert.ok(index.includes('private async leaveReplacement()'),
  '离开补录页必须停止播放并取消活动录音');

for (const method of [
  'async createManualSegment(',
  'async playOutput()',
  'async playSource()',
  'async auditionTake(',
  'async auditionTakeWithContext(',
  'async exportTimeline()',
  'cancelRecognition()',
  'cancelExport()'
]) {
  assert.ok(viewModel.includes(method), `ViewModel 缺少真实操作: ${method}`);
}

assert.ok(viewModel.includes('services.createManualSegment.execute({'),
  '手动句段必须提交 application 用例');
assert.ok(viewModel.includes('services.previewTimeline.execute({'),
  '预览必须打开 application 播放会话');
assert.ok(viewModel.includes('services.exportTimeline.execute({'),
  '导出必须调用 application 导出用例');
assert.ok(viewModel.includes('projectId: this.state.activeProjectId,\n      assetId:'),
  '源录音试听请求必须携带项目标识');

for (const field of [
  'recognitionProgressPercent',
  'exportProgressPercent',
  'exportedTargetUri',
  'playbackPhase',
  'recoveryIssueCount'
]) {
  assert.ok(state.includes(`next.${field} = this.${field};`),
    `UiState.clone 遗漏字段: ${field}`);
}

assert.ok(services.includes('createManualSegment: CreateManualSegmentUseCase;'),
  '手动句段用例必须注册到服务表');

const captureStart = viewModel.indexOf('async startCapture()');
const captureEnd = viewModel.indexOf('cancelCaptureCountdown()', captureStart);
const captureMethod = viewModel.slice(captureStart, captureEnd);
assert.ok(captureMethod.includes('this.state.captureCountdown = 3;') &&
  captureMethod.includes('this.state.capturePhase = CaptureUiPhase.COUNTDOWN;'),
  '点击开始录音后必须先进入 3 秒倒计时');
assert.ok(captureMethod.includes('setInterval(') &&
  !captureMethod.includes('services.startSourceCapture.execute({'),
  '开始按钮只能启动倒计时，不能立即调用录音能力');

const capturePerformStart = viewModel.indexOf('private async startCaptureAfterCountdown()');
const capturePerformEnd = viewModel.indexOf('async pauseCapture()', capturePerformStart);
const capturePerformMethod = viewModel.slice(capturePerformStart, capturePerformEnd);
assert.ok(capturePerformMethod.includes('this.state.capturePhase = CaptureUiPhase.STARTING;'),
  '倒计时完成后必须进入 STARTING 状态');
assert.ok(capturePerformMethod.indexOf('this.publish();') <
  capturePerformMethod.indexOf('services.startSourceCapture.execute({'),
  '调用录音能力前必须先发布 STARTING 状态');
assert.ok(capturePerformMethod.includes('this.state.capturePhase = CaptureUiPhase.IDLE;'),
  '录音启动失败后必须恢复 IDLE 以允许重试');
assert.ok(capturePerformMethod.includes('try {') &&
  capturePerformMethod.includes('catch (reason) {') && capturePerformMethod.includes('finally {'),
  '录音启动必须把适配器抛出的异常收敛为可见状态');
assert.ok(capturePerformMethod.includes("this.failByCode('AUDIO_CAPTURE_FAILED');"),
  '录音适配器抛出异常时必须展示 AUDIO_CAPTURE_FAILED');
assert.ok(capturePerformMethod.includes('this.state.operationBusy = false;') &&
  capturePerformMethod.includes('this.publish();'),
  '录音启动结束后必须在 finally 释放 operationBusy');
assert.ok(uiState.includes("COUNTDOWN = 'COUNTDOWN'") &&
  uiState.includes('captureCountdown: number = 0;') &&
  uiState.includes('next.captureCountdown = this.captureCountdown;'),
  'UiState 必须完整投影录音倒计时');
assert.ok(uiState.includes("STARTING = 'STARTING'"),
  'UiState 必须定义录音启动阶段');
assert.ok(capturePage.includes('this.phase === CaptureUiPhase.COUNTDOWN') &&
  capturePage.includes("$r('app.string.capture_countdown_button', this.countdownValue)"),
  '录音页必须依次显示 3、2、1 倒计时');
assert.ok(capturePage.includes('this.phase === CaptureUiPhase.STARTING'),
  '录音页必须渲染 STARTING 阶段');
assert.ok(capturePage.includes("$r('app.string.starting_recording')"),
  '录音页必须显示启动中的可见反馈');

assert.ok(projectCreatePage.includes('selectedInputMode: ProjectInputMode'),
  '新建项目页必须保存当前选择的音频来源');
assert.ok(projectCreatePage.includes('@Prop selectedInputMode: ProjectInputMode') &&
  projectCreatePage.includes('@Prop busy: boolean'),
  '新建项目页的来源与忙碌状态必须响应父组件 UiState 更新');
assert.ok(projectCreatePage.includes("$r('app.string.creating_project')") &&
  projectCreatePage.includes('.enabled(!this.busy)'),
  '创建项目期间底部按钮必须显示进度并禁止重复提交');
assert.ok(projectCreatePage.includes('.onClick(this.onSelectCapture)') &&
  projectCreatePage.includes('.onClick(this.onSelectImport)'),
  '完整录制和导入音频卡片只能切换选项');
assert.ok(projectCreatePage.includes('.onClick(this.onContinue)'),
  '新建项目页底部必须提供统一的继续按钮');
assert.ok(index.includes('private async continueProjectCreation()'),
  '底部主按钮必须按选中的来源创建项目');
for (const flowName of ['stopCapture', 'importSourceAudio']) {
  const flowStart = index.indexOf(`private async ${flowName}()`);
  const flowEnd = index.indexOf('\n  private ', flowStart + 1);
  const flow = index.slice(flowStart, flowEnd);
  assert.ok(flow.includes('const prepared = await this.viewModel.'),
    `${flowName} 必须保存素材准备结果`);
  assert.ok(flow.includes('prepared.route === AppRoute.RECOGNITION') &&
    flow.includes('await this.viewModel.recognizeSource()'),
    `${flowName} 完成后必须依据本次结果自动启动识别`);
  assert.ok(!flow.includes('this.uiState.route === AppRoute.RECOGNITION'),
    `${flowName} 不能读取可能尚未刷新的父组件 @State`);
}
const recognitionPage = read('entry/src/main/ets/presentation/pages/RecognitionPage.ets');
const progressView = read('entry/src/main/ets/presentation/components/OperationProgressView.ets');
const transcriptEditorPage = read('entry/src/main/ets/presentation/pages/TranscriptEditorPage.ets');
const transcriptSegmentItem = read('entry/src/main/ets/presentation/components/TranscriptSegmentItem.ets');
const previewPage = read('entry/src/main/ets/presentation/pages/PreviewPage.ets');
assert.ok(recognitionPage.includes('@Prop phase: RecognitionUiPhase') &&
  recognitionPage.includes('@Prop progressPercent: number') &&
  recognitionPage.includes('@Prop recoveryIssueCount: number') &&
  recognitionPage.includes('@Prop errorCode: string'),
  '识别页面的阶段和进度必须响应 ViewModel 状态发布');
assert.ok(recognitionPage.includes("$r('app.string.recognition_failed_body', this.errorCode)"),
  '识别失败页必须显示可诊断的错误代码');
assert.ok(progressView.includes('@Prop phase: RecognitionUiPhase'),
  '识别步骤组件必须响应父页面阶段变化');
assert.ok(transcriptEditorPage.includes("@Prop selectedSegmentId: string = '';"),
  '录音编辑页必须响应父状态中的选中句段标识');
assert.ok(transcriptEditorPage.includes('@Prop selectedSegmentOrder: number = 0;'),
  '录音编辑页必须响应父状态中的选中句段序号');
assert.ok(transcriptSegmentItem.includes('@Prop selected: boolean = false;'),
  '句段卡片必须响应父页面的选中状态');
assert.ok(previewPage.includes('@Prop playbackPhase: PlaybackUiPhase'),
  '完整成片页必须响应父状态中的播放阶段');
assert.ok(transcriptSegmentItem.includes("$r('app.string.undo_text_change')") &&
  transcriptSegmentItem.includes('this.onUndoText(this.item.id);') &&
  transcriptSegmentItem.includes('.enabled(this.item.canUndoText)'),
  '每条句子必须拥有由自身文字历史控制的撤销按钮');
assert.ok(viewModel.includes('async undoSegmentText(segmentId: string)') &&
  viewModel.includes("kind: 'UNDO_TEXT'"),
  '逐句撤销必须提交目标句子的 UNDO_TEXT 命令');
assert.ok(!fs.existsSync(path.join(root,
  'entry/src/main/ets/presentation/pages/ReviewPage.ets')) &&
  !index.includes('AppRoute.REVIEW'),
  '人工检查页面和路由必须彻底移除');
const createFlowStart = index.indexOf('private async continueProjectCreation()');
const createFlowEnd = index.indexOf('private async openProject(', createFlowStart);
const createFlow = index.slice(createFlowStart, createFlowEnd);
assert.ok(createFlow.includes('const created = await this.viewModel.createProject(inputMode);'),
  '创建与录音的链式流程必须保存本次创建结果');
assert.ok(createFlow.includes('created.noticeKind') && createFlow.includes('created.route'),
  '项目创建后的分支必须依据本次创建结果，不能依赖 @State 的异步刷新时机');
assert.ok(!createFlow.includes('this.uiState.route'),
  '创建完成后的分支不能读取可能尚未刷新的父组件 @State');
assert.ok(!createFlow.includes('this.viewModel.startCapture()'),
  'CAPTURE 项目创建完成后只能进入待录音页，不能自动启动录音能力');
assert.ok(index.includes('this.update(this.viewModel.cancelCaptureCountdown());'),
  '倒计时期间返回必须先清理计时器');
assert.ok(index.includes('this.update(this.viewModel.backTo(AppRoute.PROJECT_LIST));'),
  '录音项目创建后返回必须进入项目列表，避免从新建页重复创建项目');
assert.ok(index.includes("this.update(this.viewModel.setProjectInputMode('CAPTURE'));"),
  '完整录制卡片必须只更新选中模式');
assert.ok(index.includes("this.update(this.viewModel.setProjectInputMode('IMPORT'));"),
  '导入音频卡片必须只更新选中模式');
assert.ok(!projectStoragePage.includes('storage_network_title'),
  '项目与存储页不能显示开发验收文案');

const projectStart = viewModel.indexOf('async createProject(');
const projectEnd = viewModel.indexOf('async openProject(', projectStart);
const projectMethod = viewModel.slice(projectStart, projectEnd);
assert.ok(projectMethod.indexOf('this.publish();') <
  projectMethod.indexOf('services.createProject.execute({'),
  '创建项目必须先发布忙碌状态，避免本地目录初始化期间界面无反馈');
assert.ok(projectMethod.includes('try {') && projectMethod.includes('catch (reason) {') &&
  projectMethod.includes('finally {'),
  '创建项目必须将持久化层抛出的异常收敛为可恢复状态');
assert.ok(projectMethod.includes("this.failByCode('PROJECT_CREATE_FAILED');") &&
  projectMethod.includes('this.state.operationBusy = false;'),
  '创建异常必须展示 PROJECT_CREATE_FAILED 并释放 operationBusy');
assert.ok(capturePage.includes('@Prop phase: CaptureUiPhase') &&
  capturePage.includes('@Prop durationText: string'),
  '录音阶段与时长必须响应 ViewModel 的持续状态发布');

console.log('PASS: AudioPatch presentation flow wiring checks');
