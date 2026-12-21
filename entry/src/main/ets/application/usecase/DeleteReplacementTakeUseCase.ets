import { AppResult, ResultFactory } from '../../common';
import {
  ReplacementTake,
  SegmentEditDecision
} from '../../domain/model/EditModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import {
  DeleteReplacementTakeInput,
  RevisionMutationOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { RevisionMutationService } from '../service/RevisionMutationService';
import { applicationFailure } from '../ApplicationError';

export class DeleteReplacementTakeUseCase implements UseCase<DeleteReplacementTakeInput,
  RevisionMutationOutput> {
  private readonly mutations: RevisionMutationService;

  constructor(mutations: RevisionMutationService) {
    this.mutations = mutations;
  }

  async execute(input: DeleteReplacementTakeInput): Promise<AppResult<RevisionMutationOutput>> {
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, input.operationId);
    if (!current.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(current.error);
    }

    let removed: ReplacementTake | undefined = undefined;
    const takes: Array<ReplacementTake> = [];
    for (let index = 0; index < current.value.takes.length; index++) {
      const take = current.value.takes[index];
      if (take.takeId === input.takeId) {
        removed = take;
      } else {
        takes.push(take);
      }
    }
    if (removed === undefined) {
      return applicationFailure<RevisionMutationOutput>('TAKE_NOT_FOUND',
        'deleteReplacementTake', 'error_take_not_found', true,
        'RETURN_TO_EDITOR', input.operationId);
    }

    const insertedSegment = this.isInsertedSegment(current.value.segments,
      removed.targetSegmentId);
    let fallbackTake: ReplacementTake | undefined = undefined;
    if (insertedSegment) {
      for (let index = takes.length - 1; index >= 0; index--) {
        const candidate = takes[index];
        if (candidate.targetSegmentId === removed.targetSegmentId &&
          candidate.targetRangeRevision === removed.targetRangeRevision &&
          (candidate.state === 'READY' || candidate.state === 'QUALITY_WARNING')) {
          fallbackTake = candidate;
          break;
        }
      }
      if (fallbackTake === undefined) {
        return applicationFailure<RevisionMutationOutput>('INSERTED_SEGMENT_REQUIRES_TAKE',
          'deleteReplacementTake', 'error_inserted_segment_requires_take', true,
          'RETURN_TO_EDITOR', input.operationId);
      }
    }

    const decisions: Array<SegmentEditDecision> = [];
    for (let index = 0; index < current.value.segmentDecisions.length; index++) {
      const decision = current.value.segmentDecisions[index];
      if (decision.selectedTakeId === input.takeId) {
        if (insertedSegment && fallbackTake !== undefined) {
          decisions.push({
            segmentId: decision.segmentId,
            targetRangeRevision: decision.targetRangeRevision,
            selectionKind: 'TAKE',
            selectedTakeId: fallbackTake.takeId,
            gainDb: decision.gainDb,
            fadeInUs: decision.fadeInUs,
            fadeOutUs: decision.fadeOutUs
          });
        } else {
          decisions.push({
            segmentId: decision.segmentId,
            targetRangeRevision: decision.targetRangeRevision,
            selectionKind: 'SOURCE',
            gainDb: decision.gainDb,
            fadeInUs: decision.fadeInUs,
            fadeOutUs: decision.fadeOutUs
          });
        }
      } else {
        decisions.push(decision);
      }
    }

    const draft = this.mutations.copyState(current.value, current.value.segments,
      takes, decisions, current.value.transitionDecisions);
    const committed = await this.mutations.commit({
      operationId: input.operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      commandKind: 'DELETE_REPLACEMENT_TAKE',
      affectedIds: [removed.targetSegmentId, removed.takeId, removed.rawAssetId],
      draft: draft
    });
    if (!committed.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(committed.error);
    }
    return ResultFactory.success<RevisionMutationOutput>({
      revision: committed.value.revision,
      receipt: committed.value.receipt
    });
  }

  private isInsertedSegment(segments: Array<TranscriptSegment>,
    segmentId: string): boolean {
    for (let index = 0; index < segments.length; index++) {
      if (segments[index].segmentId === segmentId) {
        return segments[index].boundaryOrigin === 'INSERTED';
      }
    }
    return false;
  }
}
