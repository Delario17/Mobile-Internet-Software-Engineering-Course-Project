import { AppError, AppResult, RecommendedAction, ResultFactory } from '../common';
import { OperationId } from '../domain/model/CoreTypes';

export function applicationFailure<T>(code: string, operation: string,
  userMessageKey: string, recoverable: boolean,
  recommendedAction: RecommendedAction, operationId?: OperationId,
  technicalCause?: string): AppResult<T> {
  const error: AppError = {
    code: code,
    operation: operation,
    userMessageKey: userMessageKey,
    recoverable: recoverable,
    recommendedAction: recommendedAction,
    operationId: operationId,
    technicalCause: technicalCause
  };
  return ResultFactory.failure<T>(error);
}

export function technicalCauseOf(error: Error): string {
  return error.name + ':' + error.message;
}
