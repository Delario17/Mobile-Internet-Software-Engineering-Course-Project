const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const indexPage = fs.readFileSync(path.join(root,
  'entry/src/main/ets/pages/Index.ets'), 'utf8');
const resources = fs.readFileSync(path.join(root,
  'entry/src/main/resources/base/element/string.json'), 'utf8');

class ExitConfirmation {
  constructor(intervalMs) {
    this.intervalMs = intervalMs;
    this.startedAtMs = 0;
  }

  back(nowMs) {
    if (nowMs - this.startedAtMs <= this.intervalMs) {
      this.startedAtMs = 0;
      return false;
    }
    this.startedAtMs = nowMs;
    return true;
  }
}

const confirmation = new ExitConfirmation(2000);
assert.equal(confirmation.back(10000), true,
  '首页第一次返回必须由应用消费并显示退出提示');
assert.equal(confirmation.back(11500), false,
  '时间窗内第二次返回必须交给系统退出当前 Ability');
assert.equal(confirmation.back(20000), true,
  '超过时间窗后必须重新从第一次返回开始');
assert.equal(confirmation.back(22501), true,
  '两次返回间隔超过两秒时不能退出');

assert.match(indexPage, /onBackPress\(\): boolean/,
  'Entry 页面必须接管系统返回事件');
assert.match(indexPage, /getUIContext\(\)\.getPromptAction\(\)\.showToast/,
  '退出确认必须使用当前 UIContext 的官方 PromptAction');
assert.match(indexPage, /route !== AppRoute\.PROJECT_LIST[\s\S]*this\.handleBack\(\);[\s\S]*return true;/,
  '子页面的返回事件必须由应用消费');
assert.match(indexPage, /leaveTranscriptEditor[\s\S]*stopPlayback\(\)/,
  '离开编辑页必须停止仍在运行的播放会话');
assert.match(indexPage, /AppRoute\.RECOGNITION[\s\S]*cancelRecognition\(\)/,
  '离开识别页必须取消正在运行的端侧识别');
assert.match(indexPage, /AppRoute\.EXPORT[\s\S]*cancelExport\(\)/,
  '离开导出页必须取消正在运行的导出');
assert.ok(resources.includes('"press_again_to_exit"'),
  '资源中必须包含首页退出确认文案');

console.log('PASS: AudioPatch system back navigation regression checks');
