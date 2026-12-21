const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const root = path.resolve(__dirname, '..');
const read = (name) => fs.readFileSync(path.join(root, name), 'utf8');

test('editor exposes confirmed deletion and recorded insertion', () => {
  const editor = read('entry/src/main/ets/presentation/pages/TranscriptEditorPage.ets');
  const index = read('entry/src/main/ets/pages/Index.ets');
  assert.match(editor, /confirmDeleteSelectedSegment/);
  assert.match(editor, /onInsertSegment/);
  assert.match(index, /InsertSegmentPage/);
  assert.match(index, /startInsertedSegmentCapture/);
});

test('inserted sentence commits a TAKE-backed timeline item', () => {
  const useCase = read('entry/src/main/ets/application/usecase/RecordInsertedSegmentUseCase.ets');
  const page = read('entry/src/main/ets/presentation/pages/InsertSegmentPage.ets');
  assert.match(useCase, /boundaryOrigin: 'INSERTED'/);
  assert.match(useCase, /selectionKind: 'TAKE'/);
  assert.match(useCase, /commandKind: 'INSERT_RECORDED_SEGMENT'/);
  assert.match(useCase, /placement === 'BEFORE'/);
  assert.match(useCase, /recognition\.recognize/);
  assert.match(useCase, /recognized\.value\.fullText\.trim\(\)/);
  assert.doesNotMatch(page, /TextArea/);
});

test('deletion removes related state and supports an empty timeline', () => {
  const useCase = read('entry/src/main/ets/application/usecase/DeleteSegmentUseCase.ets');
  assert.match(useCase, /if \(segments\.length === 0\)/);
  assert.match(useCase, /targetSegmentId !== input\.segmentId/);
  assert.match(useCase, /commandKind: 'DELETE_SEGMENT'/);
  assert.match(useCase, /'FIXED_SILENCE'/);
  assert.doesNotMatch(useCase, /preserveBridgedGap/);
});

test('editor times are projected from the final render manifest', () => {
  const projection = read('entry/src/main/ets/application/usecase/GetTimelineProjectionUseCase.ets');
  const viewModel = read('entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets');
  assert.match(projection, /atom\.ownerSegmentId/);
  assert.match(projection, /atom\.outputStartFrame \+ atom\.outputFrameCount/);
  assert.match(viewModel, /getTimelineProjection\.execute/);
  assert.match(viewModel, /projectedRangeText/);
});
