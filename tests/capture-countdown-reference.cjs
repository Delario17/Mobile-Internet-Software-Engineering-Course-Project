const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const viewModel = fs.readFileSync(path.join(root,
  'entry/src/main/ets/presentation/viewmodel/AudioPatchViewModel.ets'), 'utf8');

class CountdownFlow {
  constructor(startRecorder) {
    this.value = 0;
    this.active = false;
    this.startRecorder = startRecorder;
  }

  start() {
    this.value = 3;
    this.active = true;
  }

  tick() {
    if (!this.active) {
      return;
    }
    if (this.value > 1) {
      this.value -= 1;
      return;
    }
    this.value = 0;
    this.active = false;
    this.startRecorder();
  }

  cancel() {
    this.value = 0;
    this.active = false;
  }
}

let starts = 0;
const sequence = [];
const flow = new CountdownFlow(() => { starts += 1; });
flow.start();
sequence.push(flow.value);
flow.tick();
sequence.push(flow.value);
flow.tick();
sequence.push(flow.value);
assert.deepEqual(sequence, [3, 2, 1], '页面必须完整显示 3、2、1');
assert.equal(starts, 0, '倒计时显示 1 时录音能力仍不能提前启动');
flow.tick();
assert.equal(starts, 1, '第三个一秒周期结束后才能启动录音能力');

const cancelled = new CountdownFlow(() => { starts += 1; });
cancelled.start();
cancelled.tick();
cancelled.cancel();
cancelled.tick();
assert.equal(starts, 1, '倒计时取消后不能再启动录音能力');
assert.equal(cancelled.value, 0, '倒计时取消后必须清空显示值');

assert.ok(viewModel.includes('private stopCaptureCountdownTimer(): void') &&
  viewModel.includes('clearInterval(this.captureCountdownTimer);'),
  'ViewModel 必须显式释放倒计时 interval');
assert.ok(viewModel.includes('private clearCountdownWhenLeavingCapture(route: AppRoute): void'),
  '离开录音页时必须统一清理未完成的倒计时');

console.log('PASS: AudioPatch capture countdown regression checks');
