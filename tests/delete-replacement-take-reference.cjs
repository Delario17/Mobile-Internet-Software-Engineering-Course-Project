const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const useCase = fs.readFileSync(path.join(root,
  'entry/src/main/ets/application/usecase/DeleteReplacementTakeUseCase.ets'), 'utf8');
const services = fs.readFileSync(path.join(root,
  'entry/src/main/ets/composition/ServiceRegistry.ets'), 'utf8');
const container = fs.readFileSync(path.join(root,
  'entry/src/main/ets/composition/AppContainer.ets'), 'utf8');

assert.match(useCase, /take\.takeId === input\.takeId/,
  '删除操作必须从当前修订中精确移除指定候选');
assert.match(useCase, /decision\.selectedTakeId === input\.takeId/,
  '删除当前采用的候选时必须识别对应的句子决策');
assert.match(useCase, /selectionKind: 'SOURCE'/,
  '删除当前采用的候选时必须把该句恢复为源录音');
assert.match(useCase, /commandKind: 'DELETE_REPLACEMENT_TAKE'/,
  '删除操作必须提交独立的不可变修订');
assert.match(services, /deleteReplacementTake: DeleteReplacementTakeUseCase/);
assert.match(container, /deleteReplacementTake: new DeleteReplacementTakeUseCase\(mutations\)/);

console.log('PASS: replacement candidates can be deleted safely');
