const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('/Applications/DevEco-Studio 26.0.app/Contents/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript');
require.extensions['.ets'] = (module, filename) => module._compile(ts.transpileModule(
  fs.readFileSync(filename, 'utf8'), { compilerOptions: {
    module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020
  } }).outputText, filename);
const base = path.resolve(__dirname, '../entry/src/main/ets');
const load = name => require(path.join(base, name));
const { SetSentenceGapUseCase } = load('application/usecase/SetSentenceGapUseCase.ets');
const { DeleteSegmentUseCase } = load('application/usecase/DeleteSegmentUseCase.ets');
const { RecordInsertedSegmentUseCase } = load('application/usecase/RecordInsertedSegmentUseCase.ets');
const { RenderPlanCompiler } = load('domain/service/RenderPlanCompiler.ets');
const { TranscriptSegmentService } = load('domain/service/TranscriptSegmentService.ets');
const source = { assetId: 'source', kind: 'SOURCE', privateRelativePath: 'source/a.wav',
  contentHash: 'hash', byteLength: 320044, durationUs: 10000000, nativeFrameCount: 160000,
  sampleRateHz: 16000, channelCount: 1, codec: 'pcm', container: 'wav', createdAtMs: 0 };
const segment = (id, order, start, end) => ({ segmentId: id, order, tokenIds: [],
  displayText: id, boundaryOrigin: 'MANUAL', textRevision: 0, textUndoStack: [], rangeRevision: 0,
  sourceRange: { start: { timeUs: start * 1000000, nativeFrame: start * 16000 },
    end: { timeUs: end * 1000000, nativeFrame: end * 16000 } } });
const segments = [segment('a', 0, 0, 2), segment('b', 1, 3, 5), segment('c', 2, 6, 10)];
let id = 0;
const transitions = new TranscriptSegmentService().createDefaultTransitions(segments, source,
  { nextId: () => 't-' + id++ }).value;
let head = { schemaVersion: 1, projectId: 'p', revisionId: 'r', sourceAssetId: 'source',
  stateHash: 'h', sequence: 0, createdAtMs: 0, segments, takes: [],
  segmentDecisions: segments.map(s => ({ segmentId: s.segmentId, targetRangeRevision: 0,
    selectionKind: 'SOURCE', gainDb: 0, fadeInUs: 0, fadeOutUs: 0 })),
  transitionDecisions: transitions, dspProfileVersion: 1,
  dspProfileSnapshot: { version: 1, defaultFadeInUs: 0, defaultFadeOutUs: 0,
    maxFadeRatio: 0.5, minimumGainDb: -24, maximumGainDb: 24 } };
const original = JSON.stringify(head);
let commitCount = 0;
const mutations = {
  loadExpectedHead: async () => ({ ok: true, value: head }),
  copyState: (r, s, t, d, g) => ({ ...r, segments: s, takes: t, segmentDecisions: d,
    transitionDecisions: g }),
  commit: async request => {
    commitCount++;
    head = request.draft;
    return { ok: true, value: { revision: head, receipt: {} } };
  }
};
const compiler = new RenderPlanCompiler();
const compile = revision => {
  const result = compiler.compile(revision, [source], {
    sampleRateHz: 16000, channelCount: 1, sampleFormat: 'S16LE'
  }, 'PREVIEW');
  assert.equal(result.ok, true, JSON.stringify(result));
  return result.value;
};
async function main() {
  const useCase = new SetSentenceGapUseCase(mutations);
  const input = { operationId: 'op', projectId: 'p', expectedHeadRevisionId: 'r',
    leftSegmentId: 'a', rightSegmentId: 'b', tenths: 1 };
  for (const tenths of [0, 1, 2, 13]) {
    const saved = await useCase.execute({ ...input, tenths });
    assert.equal(saved.ok, true);
    const manifest = compile(head);
    const b = manifest.atoms.find(a => a.ownerSegmentId === 'b');
    assert.equal(b.outputStartFrame, 32000 + tenths * 1600);
    assert.equal(manifest.totalOutputFrames, 144000 + tenths * 1600);
  }
  const beforeInvalid = commitCount;
  for (const tenths of [-1, 0.5, NaN, Infinity]) {
    assert.equal((await useCase.execute({ ...input, tenths })).ok, false);
  }
  assert.equal((await useCase.execute({ ...input, rightSegmentId: 'c' })).ok, false);
  assert.equal(commitCount, beforeInvalid);
  const deleteUseCase = new DeleteSegmentUseCase(mutations,
    { getAsset: async () => ({ ok: true, value: source }) });
  await deleteUseCase.execute({ ...input, segmentId: 'b' });
  const deleted = compile(head);
  assert.equal(deleted.totalOutputFrames, 96000);
  assert.equal(deleted.atoms.find(a => a.ownerSegmentId === 'c').outputStartFrame, 32000);
  assert(!deleted.atoms.some(a => a.assetFrameRange &&
    a.assetFrameRange.startFrame < 80000 && a.assetFrameRange.endFrame > 48000));

  const originalRevision = JSON.parse(original);
  const inserted = { ...segment('new', 1, 2, 2), boundaryOrigin: 'INSERTED' };
  const insertion = Object.create(RecordInsertedSegmentUseCase.prototype);
  const newSegments = [segments[0], inserted, ...segments.slice(1)];
  const gaps = insertion.rebuildTransitions(newSegments, originalRevision.transitionDecisions,
    source, 'insert');
  assert.equal(gaps[1].mode, 'FIXED_SILENCE');
  assert.equal(gaps[1].fixedSilenceUs, 0);
  assert.equal(gaps[2].mode, 'FIXED_SILENCE');
  assert.equal(gaps[2].fixedSilenceUs, 0);
  assert.equal(gaps[3].mode, 'PRESERVE_SOURCE', 'untouched gaps retain their settings');
  const restored = deleteUseCase.rebuildTransitions(segments, gaps, source, 'delete-inserted');
  assert.equal(restored[1].mode, 'FIXED_SILENCE');
  assert.equal(restored[1].fixedSilenceUs, 0, 'deleting inserted audio must not restore old gaps');
  console.log('PASS: 0.1 s gap editing, zero insertion/deletion joins and real render frame positions');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
