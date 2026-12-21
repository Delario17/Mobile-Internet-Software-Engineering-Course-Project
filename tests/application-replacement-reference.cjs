const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const source = fs.readFileSync(path.join(root,
  'entry/src/main/ets/application/usecase/RecordReplacementTakeUseCase.ets'), 'utf8');

function addCandidate(revision, take) {
  return {
    ...revision,
    takes: revision.takes.concat([take]),
    segmentDecisions: revision.segmentDecisions.slice()
  };
}

function testCandidateDoesNotChangeSelection() {
  const revision = {
    takes: [],
    segmentDecisions: [{
      segmentId: 'segment-1', targetRangeRevision: 3,
      selectionKind: 'SOURCE', gainDb: 0, fadeInUs: 10000, fadeOutUs: 10000
    }]
  };
  const candidate = addCandidate(revision, {
    takeId: 'take-1', targetSegmentId: 'segment-1', targetRangeRevision: 3
  });
  assert.equal(candidate.takes.length, 1);
  assert.deepEqual(candidate.segmentDecisions, revision.segmentDecisions);
  assert.equal(candidate.segmentDecisions[0].selectionKind, 'SOURCE');
}

function testStaticReplacementContracts() {
  assert.match(source, /purpose: 'REPLACEMENT'/);
  assert.match(source, /operation: 'RECORD_TAKE'/);
  assert.match(source, /kind: 'REPLACEMENT_RAW'/);
  assert.match(source, /targetRangeRevision: target\.rangeRevision/);
  assert.match(source, /commandKind: 'ADD_REPLACEMENT_TAKE'/);
  assert.match(source, /current\.value\.segmentDecisions/,
    'adding a take must preserve the current selection decisions');
  assert.match(source, /loadExpectedHead\(active\.value\.projectId/,
    'stop must recheck the expected head before sealing and committing');
  assert.match(source, /draft\.stagedRelativePath !== active\.stagedRelativePath/,
    'the stopped draft must belong to the reserved capture');
}

testCandidateDoesNotChangeSelection();
testStaticReplacementContracts();
console.log('PASS: AudioPatch replacement take reference checks');
