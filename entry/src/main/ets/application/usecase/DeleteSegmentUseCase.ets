import { AppResult, ResultFactory } from '../../common';
import { SourceBoundaryAnchor } from '../../domain/model/CoreTypes';
import {
  ReplacementTake,
  SegmentEditDecision,
  TransitionDecision
} from '../../domain/model/EditModels';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { applicationFailure } from '../ApplicationError';
import {
  DeleteSegmentInput,
  RevisionMutationOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { AssetCatalogPort } from '../port/MediaPorts';
import { RevisionMutationService } from '../service/RevisionMutationService';

export class DeleteSegmentUseCase implements UseCase<DeleteSegmentInput,
  RevisionMutationOutput> {
  private readonly mutations: RevisionMutationService;
  private readonly assets: AssetCatalogPort;

  constructor(mutations: RevisionMutationService, assets: AssetCatalogPort) {
    this.mutations = mutations;
    this.assets = assets;
  }

  async execute(input: DeleteSegmentInput): Promise<AppResult<RevisionMutationOutput>> {
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, input.operationId);
    if (!current.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(current.error);
    }
    let removed: TranscriptSegment | undefined = undefined;
    const segments: Array<TranscriptSegment> = [];
    for (let index = 0; index < current.value.segments.length; index++) {
      const segment = current.value.segments[index];
      if (segment.segmentId === input.segmentId) {
        removed = segment;
      } else {
        segments.push(this.copyWithOrder(segment, segments.length));
      }
    }
    if (removed === undefined) {
      return applicationFailure<RevisionMutationOutput>('SEGMENT_NOT_FOUND',
        'deleteSegment', 'error_segment_not_found', true,
        'RETURN_TO_EDITOR', input.operationId);
    }
    const source = await this.assets.getAsset(input.projectId, current.value.sourceAssetId);
    if (!source.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(source.error);
    }
    const decisions: Array<SegmentEditDecision> = [];
    for (let index = 0; index < current.value.segmentDecisions.length; index++) {
      if (current.value.segmentDecisions[index].segmentId !== input.segmentId) {
        decisions.push(current.value.segmentDecisions[index]);
      }
    }
    const takes: Array<ReplacementTake> = [];
    for (let index = 0; index < current.value.takes.length; index++) {
      if (current.value.takes[index].targetSegmentId !== input.segmentId) {
        takes.push(current.value.takes[index]);
      }
    }
    const transitions = this.rebuildTransitions(segments, current.value.transitionDecisions,
      source.value, input.operationId);
    const draft = this.mutations.copyState(current.value, segments, takes,
      decisions, transitions);
    const committed = await this.mutations.commit({
      operationId: input.operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      commandKind: 'DELETE_SEGMENT',
      affectedIds: [input.segmentId],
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

  private rebuildTransitions(segments: Array<TranscriptSegment>,
    previous: Array<TransitionDecision>, source: AudioAsset,
    operationId: string): Array<TransitionDecision> {
    const transitions: Array<TransitionDecision> = [];
    if (segments.length === 0) {
      return transitions;
    }
    for (let gapIndex = 0; gapIndex <= segments.length; gapIndex++) {
      const left = gapIndex === 0 ? undefined : segments[gapIndex - 1];
      const right = gapIndex === segments.length ? undefined : segments[gapIndex];
      const existing = this.findTransition(previous,
        left === undefined ? undefined : left.segmentId,
        right === undefined ? undefined : right.segmentId);
      const start: SourceBoundaryAnchor = left === undefined ?
        { timeUs: 0, nativeFrame: 0 } : left.sourceRange.end;
      const end: SourceBoundaryAnchor = right === undefined ?
        { timeUs: source.durationUs, nativeFrame: source.nativeFrameCount } : right.sourceRange.start;
      transitions.push({
        transitionId: existing === undefined ?
          `transition-${operationId}-${gapIndex}` : existing.transitionId,
        leftSegmentId: left === undefined ? undefined : left.segmentId,
        rightSegmentId: right === undefined ? undefined : right.segmentId,
        leftRangeRevision: left === undefined ? undefined : left.rangeRevision,
        rightRangeRevision: right === undefined ? undefined : right.rangeRevision,
        sourceGapRange: { start: start, end: end },
        mode: existing === undefined ? 'FIXED_SILENCE' : existing.mode,
        fixedSilenceUs: existing === undefined ? 0 : existing.fixedSilenceUs
      });
    }
    return transitions;
  }

  private copyWithOrder(segment: TranscriptSegment, order: number): TranscriptSegment {
    return {
      segmentId: segment.segmentId,
      order: order,
      tokenIds: segment.tokenIds.slice(),
      displayText: segment.displayText,
      sourceRange: segment.sourceRange,
      boundaryOrigin: segment.boundaryOrigin,
      textRevision: segment.textRevision,
      textUndoStack: segment.textUndoStack === undefined ? [] : segment.textUndoStack.slice(),
      rangeRevision: segment.rangeRevision
    };
  }

  private findTransition(transitions: Array<TransitionDecision>,
    leftSegmentId?: string, rightSegmentId?: string): TransitionDecision | undefined {
    for (let index = 0; index < transitions.length; index++) {
      const candidate = transitions[index];
      if (candidate.leftSegmentId === leftSegmentId &&
        candidate.rightSegmentId === rightSegmentId) {
        return candidate;
      }
    }
    return undefined;
  }

}
