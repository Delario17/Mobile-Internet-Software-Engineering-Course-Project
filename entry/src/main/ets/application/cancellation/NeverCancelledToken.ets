import { CancellationToken } from '../../domain/model/CoreTypes';

export class NeverCancelledToken implements CancellationToken {
  readonly cancelled: boolean = false;

  throwIfCancelled(): void {
  }
}
