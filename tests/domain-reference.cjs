const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = relativePath => fs.readFileSync(path.join(root, relativePath), 'utf8');

function mapFrame(nativeFrame, nativeRate, outputRate) {
  const numerator = nativeFrame * outputRate;
  assert(Number.isSafeInteger(numerator), 'frame mapping numerator must stay exact');
  return Math.floor(numerator / nativeRate);
}

function mappedRangeLength(startFrame, endFrame, nativeRate, outputRate) {
  return mapFrame(endFrame, nativeRate, outputRate) -
    mapFrame(startFrame, nativeRate, outputRate);
}

function fadeFrames(contentFrames, requestedUs, outputRate, maxFadeRatio) {
  const requested = Math.floor(requestedUs * outputRate / 1_000_000);
  const limit = Math.floor(contentFrames * maxFadeRatio);
  const actual = Math.min(requested, limit);
  return actual < 2 ? 0 : actual;
}

function testRationalFrameMapping() {
  const boundaries = [0, 22050, 44100].map(frame => mapFrame(frame, 44100, 48000));
  assert.deepEqual(boundaries, [0, 24000, 48000]);
  assert.equal(boundaries[1] - boundaries[0], 24000);
  assert.equal(boundaries[2] - boundaries[1], 24000);

  for (let boundary = 0; boundary <= 44100; boundary += 137) {
    const left = mappedRangeLength(0, boundary, 44100, 48000);
    const right = mappedRangeLength(boundary, 44100, 44100, 48000);
    assert.equal(left + right, 48000, 'shared boundary must have no hole or overlap');
  }
}

function testReplacementLengthChangesOnlyOutputTimeline() {
  const sourceRate = 44100;
  const outputRate = 48000;
  const segmentStart = 4410;
  const segmentEnd = 13230;
  const sourceEnd = 44100;
  const takeFrames = 14400;

  const leading = mappedRangeLength(0, segmentStart, sourceRate, outputRate);
  const original = mappedRangeLength(segmentStart, segmentEnd, sourceRate, outputRate);
  const trailing = mappedRangeLength(segmentEnd, sourceEnd, sourceRate, outputRate);
  assert.equal(leading + original + trailing, 48000);
  assert.equal(leading + takeFrames + trailing, 52800);
  assert.deepEqual([segmentStart, segmentEnd], [4410, 13230],
    'replacement duration must not mutate source anchors');
}

function testShortFadeRule() {
  assert.equal(fadeFrames(1, 10000, 48000, 0.5), 0);
  assert.equal(fadeFrames(2, 10000, 48000, 0.5), 0);
  assert.equal(fadeFrames(3, 10000, 48000, 0.5), 0);
  assert.equal(fadeFrames(4, 10000, 48000, 0.5), 2);
  assert.equal(fadeFrames(48000, 10000, 48000, 0.5), 480);
}

function testStaticDomainContracts() {
  const compiler = read('entry/src/main/ets/domain/service/RenderPlanCompiler.ets');
  const validator = read('entry/src/main/ets/domain/service/RevisionValidator.ets');
  const segments = read('entry/src/main/ets/domain/service/TranscriptSegmentService.ets');
  const stableHash = read('entry/src/main/ets/common/hash/StableHash.ets');

  assert.match(compiler, /mapFrame\(frameRange\.startFrame/);
  assert.match(compiler, /mapFrame\(frameRange\.endFrame/);
  assert.doesNotMatch(compiler, /reviewGate|HUMAN_REVIEW/,
    'preview and export must not contain a removed human-review gate');
  assert.match(compiler, /actual|fadeInFrames < 2/);
  assert.doesNotMatch(compiler.match(/private canonicalManifest[\s\S]*$/)[0], /RenderMode|mode:/,
    'preview/export mode must not alter the canonical manifest');

  assert.doesNotMatch(validator, /reviewStatus|reviewGate|reviewedTextRevision/);
  assert.doesNotMatch(segments, /confidence|ReviewPolicy|reviewStatus/);
  assert.match(segments, /textUndoStack/);
  assert.match(segments, /start\.timeUs < previousEndUs/);

  assert.match(stableHash, /sha256:/);
  assert.match(stableHash, /utf8Bytes/);
  assert.equal(
    crypto.createHash('sha256').update('AudioPatch音频补丁', 'utf8').digest('hex'),
    '0e8104cc1e78ba1d58753c16b835ea61eb1a49eb54e30ebb59ce3855ecb1f4f3'
  );
}

testRationalFrameMapping();
testReplacementLengthChangesOnlyOutputTimeline();
testShortFadeRule();
testStaticDomainContracts();
console.log('PASS: AudioPatch domain reference checks');
