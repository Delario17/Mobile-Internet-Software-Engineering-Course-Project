import { AppResult, NumberValidation, ResultFactory } from '../../common';
import { SourceBoundaryAnchor, SourceRangeAnchor } from '../../domain/model/CoreTypes';
import {
  ProjectEditRevision,
  SegmentEditDecision,
  TransitionDecision
} from '../../domain/model/EditModels';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { applicationFailure } from '../ApplicationError';
import {
  CreateManualSegmentInput,
  RevisionMutationOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { AssetCatalogPort } from '../port/MediaPorts';
import { RevisionMutationService } from '../service/RevisionMutationService';

export class CreateManualSegmentUseCase implements UseCase<CreateManualSegmentInput,
  RevisionMutationOutput> {
  private readonly mutations: RevisionMutationService;
  private readonly assets: AssetCatalogPort;

  constructor(mutations: RevisionMutationService, assets: AssetCatalogPort) {
    this.mutations = mutations;
    this.assets = assets;
  }

  async execute(input: CreateManualSegmentInput): Promise<AppResult<RevisionMutationOutput>> {
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, input.operationId);
    if (!current.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(current.error);
    }
    const source = await this.assets.getAsset(input.projectId, current.value.sourceAssetId);
    if (!source.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(source.error);
    }
    const rangeValidation = this.validateRange(input.sourceRange, source.value,
      current.value.segments, input.operationId);
    if (!rangeValidation.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(rangeValidation.error);
    }

    const segmentId = `segment-${input.operationId}-manual`;
    const manual: TranscriptSegment = {
      segmentId: segmentId,
      order: 0,
      tokenIds: [],
      displayText: input.displayText,
      sourceRange: input.sourceRange,
      boundaryOrigin: 'MANUAL',
      textRevision: 0,
      textUndoStack: [],
      rangeRevision: 0
    };
    const segments = this.insertAndReindex(current.value.segments, manual);
    const decisions = this.rebuildDecisions(current.value, segments, segmentId);
    const transitions = this.rebuildTransitions(
      segments,
      current.value.transitionDecisions,
      source.value,
      input.operationId
    );
    const draft = this.mutations.copyState(
      current.value,
      segments,
      current.value.takes,
      decisions,
      transitions
    );
    const committed = await this.mutations.commit({
      operationId: input.operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      commandKind: 'CREATE_MANUAL_SEGMENT',
      affectedIds: [segmentId],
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

  private validateRange(sourceRange: SourceRangeAnchor, source: AudioAsset,
    segments: Array<TranscriptSegment>, operationId: string): AppResult<boolean> {
    const start = sourceRange.start;
    const end = sourceRange.end;
    if (!NumberValidation.isNonNegativeSafeInteger(start.nativeFrame) ||
      !NumberValidation.isNonNegativeSafeInteger(end.nativeFrame) ||
      !NumberValidation.isNonNegativeSafeInteger(start.timeUs) ||
      !NumberValidation.isNonNegativeSafeInteger(end.timeUs) ||
      start.nativeFrame >= end.nativeFrame || start.timeUs >= end.timeUs ||
      end.nativeFrame > source.nativeFrameCount || end.timeUs > source.durationUs) {
      return applicationFailure<boolean>('SEGMENT_RANGE_INVALID',
        'createManualSegment', 'error_segment_range_invalid', true,
        'RETURN_TO_EDITOR', operationId);
    }
    for (let index = 0; index < segments.length; index++) {
      const existing = segments[index].sourceRange;
      const entirelyBefore = end.nativeFrame <= existing.start.nativeFrame &&
        end.timeUs <= existing.start.timeUs;
      const entirelyAfter = start.nativeFrame >= existing.end.nativeFrame &&
        start.timeUs >= existing.end.timeUs;
      if (!entirelyBefore && !entirelyAfter) {
        return applicationFailure<boolean>('SEGMENT_OVERLAP',
          'createManualSegment', 'error_segment_overlap', true,
          'RETURN_TO_EDITOR', operationId);
      }
    }
    return ResultFactory.success<boolean>(true);
  }

  private insertAndReindex(existing: Array<TranscriptSegment>,
    manual: TranscriptSegment): Array<TranscriptSegment> {
    const output: Array<TranscriptSegment> = [];
    let inserted = false;
    for (let index = 0; index < existing.length; index++) {
      if (!inserted && manual.sourceRange.start.nativeFrame <
        existing[index].sourceRange.start.nativeFrame) {
        output.push(this.copyWithOrder(manual, output.length));
        inserted = true;
      }
      output.push(this.copyWithOrder(existing[index], output.length));
    }
    if (!inserted) {
      output.push(this.copyWithOrder(manual, output.length));
    }
    return output;
  }

  private rebuildDecisions(current: ProjectEditRevision,
    segments: Array<TranscriptSegment>, manualSegmentId: string): Array<SegmentEditDecision> {
    const decisions: Array<SegmentEditDecision> = [];
    for (let segmentIndex = 0; segmentIndex < segments.length; segmentIndex++) {
      const segment = segments[segmentIndex];
      const existing = this.findDecision(current.segmentDecisions, segment.segmentId);
      if (segment.segmentId === manualSegmentId || existing === undefined) {
        decisions.push({
          segmentId: segment.segmentId,
          targetRangeRevision: segment.rangeRevision,
          selectionKind: 'SOURCE',
          gainDb: 0,
          fadeInUs: current.dspProfileSnapshot.defaultFadeInUs,
          fadeOutUs: current.dspProfileSnapshot.defaultFadeOutUs
        });
      } else {
        decisions.push(existing);
      }
    }
    return decisions;
  }

  private rebuildTransitions(segments: Array<TranscriptSegment>,
    previous: Array<TransitionDecision>, source: AudioAsset,
    operationId: string): Array<TransitionDecision> {
    const transitions: Array<TransitionDecision> = [];
    for (let gapIndex = 0; gapIndex <= segments.length; gapIndex++) {
      const left = gapIndex === 0 ? undefined : segments[gapIndex - 1];
      const right = gapIndex === segments.length ? undefined : segments[gapIndex];
      const start: SourceBoundaryAnchor = left === undefined ?
        { timeUs: 0, nativeFrame: 0 } : left.sourceRange.end;
      const end: SourceBoundaryAnchor = right === undefined ?
        { timeUs: source.durationUs, nativeFrame: source.nativeFrameCount } :
        right.sourceRange.start;
      const existing = this.findTransition(previous,
        left === undefined ? undefined : left.segmentId,
        right === undefined ? undefined : right.segmentId);
      transitions.push({
        transitionId: existing === undefined ?
          `transition-${operationId}-${gapIndex}` : existing.transitionId,
        leftSegmentId: left === undefined ? undefined : left.segmentId,
        rightSegmentId: right === undefined ? undefined : right.segmentId,
        leftRangeRevision: left === undefined ? undefined : left.rangeRevision,
        rightRangeRevision: right === undefined ? undefined : right.rangeRevision,
        sourceGapRange: { start: start, end: end },
        mode: existing === undefined ? 'PRESERVE_SOURCE' : existing.mode,
        fixedSilenceUs: existing === undefined || existing.mode === 'PRESERVE_SOURCE' ?
          0 : existing.fixedSilenceUs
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
      rangeRevision: segment.rangeRevision,
    };
  }

  private findDecision(decisions: Array<SegmentEditDecision>,
    segmentId: string): SegmentEditDecision | undefined {
    for (let index = 0; index < decisions.length; index++) {
      if (decisions[index].segmentId === segmentId) {
        return decisions[index];
      }
    }
    return undefined;
  }

  private findTransition(transitions: Array<TransitionDecision>,
    leftSegmentId: string | undefined,
    rightSegmentId: string | undefined): TransitionDecision | undefined {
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
