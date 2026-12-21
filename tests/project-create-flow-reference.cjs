const assert = require('node:assert/strict');

const NONE = 'NONE';
const PROJECT_CREATE = 'PROJECT_CREATE';
const SOURCE_CAPTURE = 'SOURCE_CAPTURE';
const SOURCE_IMPORT = 'SOURCE_IMPORT';

async function continueProjectCreation(inputMode, createProject, startCapture, importAudio,
  update) {
  const created = await createProject(inputMode);
  update(created);
  if (created.noticeKind !== NONE) {
    return;
  }
  if (inputMode === 'IMPORT' && created.route === SOURCE_IMPORT &&
    created.activeProjectId.length > 0) {
    update(await importAudio());
  }
}

async function run() {
  const captureUpdates = [];
  let captureStarts = 0;
  await continueProjectCreation('CAPTURE', async () => ({
    route: SOURCE_CAPTURE,
    activeProjectId: 'project-1',
    noticeKind: NONE
  }), async () => {
    captureStarts += 1;
    return { route: SOURCE_CAPTURE, capturePhase: 'RECORDING', noticeKind: NONE };
  }, async () => ({ route: SOURCE_IMPORT, noticeKind: NONE }),
  (state) => captureUpdates.push(state));
  assert.equal(captureStarts, 0, '创建录音项目后必须等待用户在录音页明确点击开始');
  assert.deepEqual(captureUpdates.map((state) => state.route),
    [SOURCE_CAPTURE], '创建录音项目后必须停留在录音页 IDLE 状态');

  let failedCaptureStarts = 0;
  const failureUpdates = [];
  await continueProjectCreation('CAPTURE', async () => ({
    route: PROJECT_CREATE,
    activeProjectId: '',
    noticeKind: 'OPERATION_FAILED'
  }), async () => {
    failedCaptureStarts += 1;
    return { route: SOURCE_CAPTURE, noticeKind: NONE };
  }, async () => ({ route: SOURCE_IMPORT, noticeKind: NONE }),
  (state) => failureUpdates.push(state));
  assert.equal(failedCaptureStarts, 0, '项目创建失败时不能调用录音能力');
  assert.equal(failureUpdates.length, 1, '项目创建失败状态必须保留给页面展示');

  let imports = 0;
  await continueProjectCreation('IMPORT', async () => ({
    route: SOURCE_IMPORT,
    activeProjectId: 'project-2',
    noticeKind: NONE
  }), async () => ({ route: SOURCE_CAPTURE, noticeKind: NONE }), async () => {
    imports += 1;
    return { route: SOURCE_IMPORT, noticeKind: NONE };
  }, () => {});
  assert.equal(imports, 1, '导入模式必须进入文件选择流程，不能启动录音');

  console.log('PASS: AudioPatch project creation flow regression checks');
}

run().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
