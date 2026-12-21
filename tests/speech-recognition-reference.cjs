const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const adapter = fs.readFileSync(path.join(root,
  'entry/src/main/ets/infrastructure/huawei/speech/CoreSpeechTranscriptAdapter.ets'), 'utf8');

function sourceFrame(normalizedFrame, sourceRate) {
  return Math.floor(normalizedFrame * sourceRate / 16000);
}

function testSourceBoundaryMapping() {
  assert.equal(sourceFrame(0, 44100), 0);
  assert.equal(sourceFrame(16000, 44100), 44100);
  assert.equal(sourceFrame(880000, 48000), 2640000);
  for (let frame = 0; frame < 100000; frame += 137) {
    assert(sourceFrame(frame + 1, 44100) >= sourceFrame(frame, 44100));
  }
}

function testCoreSpeechInputContract() {
  assert.match(adapter, /const SAMPLE_RATE: number = 16000/);
  assert.match(adapter, /const WRITE_FRAMES: number = 320/);
  assert.match(adapter, /new Uint8Array\(WRITE_FRAMES \* 2\)/,
    'every write, including the zero-padded tail, must be exactly 640 bytes');
  assert.match(adapter, /online: 1/);
  assert.match(adapter, /timestampCapability: 'PHRASE'/);
  assert.doesNotMatch(adapter, /confidenceCapability|confidence:/,
    'the public API exposes no confidence data, so the adapter must not create confidence fields');
  assert.match(adapter, /engine\.cancel\(sessionId\)/);
  assert.match(adapter, /finally \{[\s\S]*engine\.shutdown\(\)/);
  assert.match(adapter, /await this\.waitForStart\(/,
    'PCM must be written only after the official onStart callback');
  assert.ok(adapter.indexOf('await this.waitForStart(') <
    adapter.indexOf('engine.writeAudio(sessionId'),
  'Core Speech session readiness must precede the first audio block');
}

testSourceBoundaryMapping();
testCoreSpeechInputContract();
console.log('PASS: AudioPatch Core Speech recognition contracts');
