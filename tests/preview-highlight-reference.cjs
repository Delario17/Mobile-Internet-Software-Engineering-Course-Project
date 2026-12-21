const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('/Applications/DevEco-Studio 26.0.app/Contents/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript');

require.extensions['.ets'] = (module, filename) => {
  module._compile(ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText, filename);
};
const root = path.resolve(__dirname, '..');
const { AudioPatchViewModel } = require(path.join(root,
  'entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets'));

async function main() {
  const vm = new AudioPatchViewModel();
  vm.state.activeProjectId = 'project';
  vm.state.activeHeadRevisionId = 'revision';
  vm.state.activeSourceAssetId = 'source';
  vm.state.sourceNativeFrameCount = 480000;
  vm.timelineSampleRateHz = 48000;
  vm.timelineSegments = [
    { segmentId: 'a', startUs: 500000, endUs: 2000000 },
    { segmentId: 'inserted', startUs: 2000000, endUs: 3500000 },
    { segmentId: 'b', startUs: 4000000, endUs: 6000000 }
  ];
  let progress, ended, failed;
  let opened = 0;
  const session = {
    onProgress: fn => { progress = fn; },
    onEnded: fn => { ended = fn; },
    onError: fn => { failed = fn; },
    play: async () => ({ ok: true }),
    pause: async () => ({ ok: true }),
    stop: async () => ({ ok: true })
  };
  vm.connect({ previewTimeline: { execute: async () => {
    opened++;
    return { ok: true, value: { session } };
  } } });
  await vm.playOutput();
  progress(0);
  assert.equal(vm.current().playingSegmentId, '');
  progress(24000);
  assert.equal(vm.current().playingSegmentId, 'a');
  progress(96000);
  assert.equal(vm.current().playingSegmentId, 'inserted');
  await vm.playOutput();
  assert.equal(vm.current().playbackPhase, 'PAUSED');
  assert.equal(vm.current().playingSegmentId, 'inserted');
  await vm.playOutput();
  assert.equal(opened, 1, 'resume must retain the same playback clock');
  progress(168000);
  assert.equal(vm.current().playingSegmentId, '', 'gap must not highlight a sentence');
  progress(192000);
  assert.equal(vm.current().playingSegmentId, 'b');
  ended();
  assert.equal(vm.current().playingSegmentId, '');
  await vm.playOutput();
  progress(24000);
  await vm.playSource();
  progress(24000);
  assert.equal(vm.current().playingSegmentId, '', 'source comparison has a different timeline');
  await vm.playOutput();
  assert.equal(opened, 4, 'film button must open output after source comparison');
  progress(24000);
  await vm.stopPlayback();
  progress(192000);
  assert.equal(vm.current().playingSegmentId, '', 'stopped session callbacks must be ignored');
  console.log('PASS: full film highlights follow playback, pauses, gaps, source comparison and stop');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
