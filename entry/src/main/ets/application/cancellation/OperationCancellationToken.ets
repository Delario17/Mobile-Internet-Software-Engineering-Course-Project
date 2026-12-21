import { CancellationToken } from '../../domain/model/CoreTypes';

/** 由展示层持有的协作式取消令牌，供识别和渲染循环及时停止。 */
export class OperationCancellationToken implements CancellationToken {
  private cancellationRequested: boolean = false;

  get cancelled(): boolean {
    return this.cancellationRequested;
  }

  cancel(): void {
    this.cancellationRequested = true;
  }

  throwIfCancelled(): void {
    if (this.cancellationRequested) {
      throw new Error('OPERATION_CANCELLED');
    }
  }
}
