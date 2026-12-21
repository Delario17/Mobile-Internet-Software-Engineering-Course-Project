import { AppResult, ResultFactory } from '../../common';
import {
  ProjectEditRevision,
  ReplacementTake,
  SegmentEditDecision
} from '../../domain/model/EditModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import {
  RevisionMutationOutput,
  SelectTakeInput,
  UseCase
} from '../dto/UseCaseContracts';
import { RevisionMutationService } from '../service/RevisionMutationService';
import { applicationFailure } from '../ApplicationError';

export class SelectTakeUseCase implements UseCase<SelectTakeInput,
  RevisionMutationOutput> {
  private readonly mutations: RevisionMutationService;

  constructor(mutations: RevisionMutationService) {
    this.mutations = mutations;
  }

  async execute(input: SelectTakeInput): Promise<AppResult<RevisionMutationOutput>> {
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, input.operationId);
    if (!current.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(current.error);
    }
    const segment = this.findSegment(current.value, input.segmentId);
    const currentDecision = this.findDecision(current.value, input.segmentId);
    if (segment === undefined || currentDecision === undefined) {
      return applicationFailure<RevisionMutationOutput>('SEGMENT_NOT_FOUND',
        'selectTake', 'error_segment_not_found', true,
        'RETURN_TO_EDITOR', input.operationId);
    }
    if (segment.boundaryOrigin === 'INSERTED' && input.selectionKind === 'SOURCE') {
      return applicationFailure<RevisionMutationOutput>('INSERTED_SEGMENT_REQUIRES_TAKE',
        'selectTake', 'error_inserted_segment_requires_take', true,
        'RETURN_TO_EDITOR', input.operationId);
    }

    let selectedTakeId: string | undefined = undefined;
    if (input.selectionKind === 'TAKE') {
      if (input.takeId === undefined) {
        return applicationFailure<RevisionMutationOutput>('TAKE_NOT_FOUND',
          'selectTake', 'error_take_not_found', true,
          'RETURN_TO_EDITOR', input.operationId);
      }
      const take = this.findTake(current.value, input.takeId);
      if (take === undefined) {
        return applicationFailure<RevisionMutationOutput>('TAKE_NOT_FOUND',
          'selectTake', 'error_take_not_found', true,
          'RETURN_TO_EDITOR', input.operationId);
      }
      if (take.targetSegmentId !== segment.segmentId ||
        take.targetRangeRevision !== segment.rangeRevision) {
        return applicationFailure<RevisionMutationOutput>('TAKE_RANGE_MISMATCH',
          'selectTake', 'error_take_range_mismatch', true,
          'RETURN_TO_EDITOR', input.operationId);
      }
      if (take.state !== 'READY' && take.state !== 'QUALITY_WARNING') {
        return applicationFailure<RevisionMutationOutput>('TAKE_NOT_USABLE',
          'selectTake', 'error_take_not_usable', true,
          'RETURN_TO_EDITOR', input.operationId);
      }
      selectedTakeId = take.takeId;
    } else if (input.takeId !== undefined) {
      return applicationFailure<RevisionMutationOutput>('TAKE_RANGE_MISMATCH',
        'selectTake', 'error_take_range_mismatch', true,
        'RETURN_TO_EDITOR', input.operationId);
    }

    const decisions: Array<SegmentEditDecision> = [];
    for (let index = 0; index < current.value.segmentDecisions.length; index++) {
      const decision = current.value.segmentDecisions[index];
      if (decision.segmentId === input.segmentId) {
        decisions.push({
          segmentId: decision.segmentId,
          targetRangeRevision: segment.rangeRevision,
          selectionKind: input.selectionKind,
          selectedTakeId: selectedTakeId,
          gainDb: decision.gainDb,
          fadeInUs: decision.fadeInUs,
          fadeOutUs: decision.fadeOutUs
        });
      } else {
        decisions.push(decision);
      }
    }
    const draft = this.mutations.copyState(
      current.value,
      current.value.segments,
      current.value.takes,
      decisions,
      current.value.transitionDecisions
    );
    const affectedIds: Array<string> = [input.segmentId];
    if (selectedTakeId !== undefined) {
      affectedIds.push(selectedTakeId);
    }
    const committed = await this.mutations.commit({
      operationId: input.operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      commandKind: 'SELECT_TAKE',
      affectedIds: affectedIds,
      draft: draft
    });
    if (!committed.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(committed.error);
    }
    const output: RevisionMutationOutput = {
      revision: committed.value.revision,
      receipt: committed.value.receipt
    };
    return ResultFactory.success<RevisionMutationOutput>(output);
  }

  private findSegment(revision: ProjectEditRevision,
    segmentId: string): TranscriptSegment | undefined {
    for (let index = 0; index < revision.segments.length; index++) {
      if (revision.segments[index].segmentId === segmentId) {
        return revision.segments[index];
      }
    }
    return undefined;
  }

  private findDecision(revision: ProjectEditRevision,
    segmentId: string): SegmentEditDecision | undefined {
    for (let index = 0; index < revision.segmentDecisions.length; index++) {
      if (revision.segmentDecisions[index].segmentId === segmentId) {
        return revision.segmentDecisions[index];
      }
    }
    return undefined;
  }

  private findTake(revision: ProjectEditRevision, takeId: string): ReplacementTake | undefined {
    for (let index = 0; index < revision.takes.length; index++) {
      if (revision.takes[index].takeId === takeId) {
        return revision.takes[index];
      }
    }
    return undefined;
  }
}
