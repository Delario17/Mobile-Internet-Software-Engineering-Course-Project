import { AppError, RecommendedAction } from '../../common/result/AppResult';

export type DomainErrorCode = 'INVALID_SAFE_INTEGER' | 'INVALID_TIME_RANGE' |
  'INVALID_FRAME_RANGE' | 'INVALID_PROJECT' | 'SOURCE_ASSET_MISSING' |
  'SOURCE_ASSET_INVALID' | 'SOURCE_HASH_MISMATCH' | 'ASSET_MISSING' |
  'ASSET_PATH_INVALID' | 'SEGMENT_ORDER_INVALID' | 'SEGMENT_RANGE_INVALID' |
  'SEGMENT_OVERLAP' | 'SEGMENT_DECISION_MISSING' | 'SEGMENT_DECISION_DUPLICATE' |
  'TAKE_NOT_FOUND' | 'TAKE_NOT_USABLE' | 'TAKE_RANGE_MISMATCH' |
  'TAKE_ASSET_MISSING' | 'TRANSITION_MISSING' | 'TRANSITION_DUPLICATE' |
  'TRANSITION_RANGE_INVALID' | 'TRANSITION_MODE_INVALID' | 'DSP_PARAMETER_INVALID' |
  'TOKEN_SEQUENCE_INVALID' | 'SEGMENTATION_PROFILE_INVALID' | 'SEGMENT_NOT_FOUND' |
  'OUTPUT_FORMAT_INVALID' |
  'RENDER_MANIFEST_INVALID' | 'OUTPUT_POSITION_OUT_OF_RANGE' |
  'EDIT_HISTORY_EMPTY' | 'TIMED_ALIGNMENT_NOT_AVAILABLE';

export class DomainErrors {
  static create(
    code: DomainErrorCode,
    operation: string,
    technicalCause: string,
    recoverable: boolean = true,
    recommendedAction: RecommendedAction = 'RETURN_TO_EDITOR'
  ): AppError {
    return {
      code: code,
      operation: operation,
      userMessageKey: `error.${code.toLowerCase()}`,
      recoverable: recoverable,
      recommendedAction: recommendedAction,
      technicalCause: technicalCause
    };
  }
}
