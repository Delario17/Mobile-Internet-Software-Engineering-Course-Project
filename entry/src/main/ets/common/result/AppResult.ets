export type RecommendedAction = 'RETRY' | 'OPEN_SETTINGS' | 'RESELECT' |
  'FREE_SPACE' | 'RETURN_TO_EDITOR' | 'NONE';

export interface AppError {
  code: string;
  operation: string;
  userMessageKey: string;
  recoverable: boolean;
  recommendedAction: RecommendedAction;
  operationId?: string;
  technicalCause?: string;
}

/**
 * ArkTS does not consistently narrow a generic discriminated union after an
 * asynchronous call.  Keeping the result shape uniform lets every layer use
 * the same `ok` check while preserving a strongly typed value and error.
 */
export interface AppResult<T> {
  readonly ok: boolean;
  readonly value: T;
  readonly error: AppError;
}

export class AppSuccess<T> implements AppResult<T> {
  readonly ok: boolean = true;
  readonly value: T;

  constructor(value: T) {
    this.value = value;
  }

  get error(): AppError {
    throw new Error('Successful AppResult does not contain an error');
  }
}

export class AppFailure<T> implements AppResult<T> {
  readonly ok: boolean = false;
  readonly error: AppError;

  constructor(error: AppError) {
    this.error = error;
  }

  get value(): T {
    throw new Error('Failed AppResult does not contain a value');
  }
}

export class ResultFactory {
  static success<T>(value: T): AppResult<T> {
    return new AppSuccess<T>(value);
  }

  static failure<T>(error: AppError): AppResult<T> {
    return new AppFailure<T>(error);
  }
}
