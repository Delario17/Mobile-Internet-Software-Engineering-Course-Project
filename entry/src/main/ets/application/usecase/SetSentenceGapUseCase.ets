import { AppResult, ResultFactory } from '../../common';
import { TransitionDecision } from '../../domain/model/EditModels';
import { applicationFailure } from '../ApplicationError';
import { RevisionMutationOutput, SetSentenceGapInput, UseCase } from '../dto/UseCaseContracts';
import { RevisionMutationService } from '../service/RevisionMutationService';

/** Persist a sentence boundary as silence in integer tenths of a second. */
export class SetSentenceGapUseCase implements UseCase<SetSentenceGapInput, RevisionMutationOutput> {
  private readonly mutations: RevisionMutationService;

  constructor(mutations: RevisionMutationService) {
    this.mutations = mutations;
  }

  async execute(input: SetSentenceGapInput): Promise<AppResult<RevisionMutationOutput>> {
    if (!Number.isSafeInteger(input.tenths) || input.tenths < 0 ||
      !Number.isSafeInteger(input.tenths * 100000)) {
      return applicationFailure<RevisionMutationOutput>('GAP_DURATION_INVALID',
        'setSentenceGap', 'error_gap_duration_invalid', true, 'RETURN_TO_EDITOR', input.operationId);
    }
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, input.operationId);
    if (!current.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(current.error);
    }
    let adjacent: boolean = false;
    for (let index: number = 0; index + 1 < current.value.segments.length; index += 1) {
      if (current.value.segments[index].segmentId === input.leftSegmentId &&
        current.value.segments[index + 1].segmentId === input.rightSegmentId) {
        adjacent = true;
        break;
      }
    }
    if (!adjacent) {
      return applicationFailure<RevisionMutationOutput>('GAP_TARGET_CHANGED',
        'setSentenceGap', 'error_gap_target_changed', true, 'RETURN_TO_EDITOR', input.operationId);
    }
    const transitions: Array<TransitionDecision> = [];
    let found: boolean = false;
    for (let index: number = 0; index < current.value.transitionDecisions.length; index += 1) {
      const value = current.value.transitionDecisions[index];
      if (value.leftSegmentId === input.leftSegmentId &&
        value.rightSegmentId === input.rightSegmentId) {
        found = true;
        transitions.push({
          transitionId: value.transitionId,
          leftSegmentId: value.leftSegmentId,
          rightSegmentId: value.rightSegmentId,
          leftRangeRevision: value.leftRangeRevision,
          rightRangeRevision: value.rightRangeRevision,
          sourceGapRange: value.sourceGapRange,
          mode: 'FIXED_SILENCE',
          fixedSilenceUs: input.tenths * 100000
        });
      } else {
        transitions.push(value);
      }
    }
    if (!found) {
      return applicationFailure<RevisionMutationOutput>('GAP_TARGET_CHANGED',
        'setSentenceGap', 'error_gap_target_changed', true, 'RETURN_TO_EDITOR', input.operationId);
    }
    const committed = await this.mutations.commit({
      operationId: input.operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      commandKind: 'SET_SENTENCE_GAP',
      affectedIds: [input.leftSegmentId, input.rightSegmentId],
      draft: this.mutations.copyState(current.value, current.value.segments,
        current.value.takes, current.value.segmentDecisions, transitions)
    });
    if (!committed.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(committed.error);
    }
    return ResultFactory.success<RevisionMutationOutput>({
      revision: committed.value.revision,
      receipt: committed.value.receipt
    });
  }
}
