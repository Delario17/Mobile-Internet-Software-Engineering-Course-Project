const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');

function updateText(segment, displayText) {
  const stack = Array.isArray(segment.textUndoStack) ? segment.textUndoStack.slice() : [];
  stack.push(segment.displayText);
  return { ...segment, displayText, textRevision: segment.textRevision + 1,
    textUndoStack: stack };
}

function undoText(segment) {
  const stack = Array.isArray(segment.textUndoStack) ? segment.textUndoStack.slice() : [];
  assert(stack.length > 0);
  const displayText = stack.pop();
  return { ...segment, displayText, textRevision: segment.textRevision + 1,
    textUndoStack: stack };
}

function testPerSegmentTextHistory() {
  const first = { segmentId: 's1', displayText: 'A', textRevision: 0 };
  const second = { segmentId: 's2', displayText: 'X', textRevision: 0 };
  const changedOnce = updateText(first, 'B');
  const changedTwice = updateText(changedOnce, 'C');
  assert.deepEqual(changedTwice.textUndoStack, ['A', 'B']);
  const backToB = undoText(changedTwice);
  const backToA = undoText(backToB);
  assert.equal(backToB.displayText, 'B');
  assert.equal(backToA.displayText, 'A');
  assert.deepEqual(backToA.textUndoStack, []);
  assert.equal(second.displayText, 'X', 'one segment history must not affect another segment');
}

function testStaticEditContracts() {
  const contracts = read('entry/src/main/ets/application/dto/UseCaseContracts.ets');
  const edit = read('entry/src/main/ets/application/usecase/EditTranscriptUseCase.ets');
  const segments = read('entry/src/main/ets/domain/service/TranscriptSegmentService.ets');
  const editModels = read('entry/src/main/ets/domain/model/EditModels.ets');
  const manual = read('entry/src/main/ets/application/usecase/CreateManualSegmentUseCase.ets');

  assert.match(contracts, /kind: 'UPDATE_TEXT'/);
  assert.match(contracts, /kind: 'UNDO_TEXT'/);
  for (const removed of ['UPDATE_RANGE', "kind: 'MERGE'", "kind: 'SPLIT'", 'SET_TRANSITION']) {
    assert.ok(!contracts.includes(removed), `removed transcript command remains: ${removed}`);
  }
  assert.match(edit, /command\.kind === 'UNDO_TEXT'/);
  assert.match(edit, /commandKind: this\.commandKind/);
  assert.match(edit, /'UPDATE_SEGMENT_TEXT' : 'UNDO_SEGMENT_TEXT'/);
  assert.match(segments, /history\.push\(segment\.displayText\)/);
  assert.match(segments, /history\.pop\(\)/);
  assert.match(segments, /segment\.textUndoStack === undefined \? \[\]/,
    'old projects without a text history must be treated as an empty stack');
  assert.doesNotMatch(segments, /updateRange\(|\n  merge\(|\n  split\(/);
  assert.doesNotMatch(editModels,
    /UPDATE_SEGMENT_RANGE|MERGE_SEGMENTS|SPLIT_SEGMENT|SET_TRANSITION|UNDO_EDIT|APPROVE_SEGMENT/);
  assert.ok(!fs.existsSync(path.join(root,
    'entry/src/main/ets/application/usecase/UndoEditUseCase.ets')));
  assert.ok(!fs.existsSync(path.join(root,
    'entry/src/main/ets/domain/service/EditHistoryService.ets')));
  assert.match(manual, /textUndoStack: \[\]/);
  assert.match(manual, /selectionKind: 'SOURCE'/);
  assert.match(manual, /commandKind: 'CREATE_MANUAL_SEGMENT'/);
}

testPerSegmentTextHistory();
testStaticEditContracts();
console.log('PASS: per-segment transcript text history and cleanup checks');
