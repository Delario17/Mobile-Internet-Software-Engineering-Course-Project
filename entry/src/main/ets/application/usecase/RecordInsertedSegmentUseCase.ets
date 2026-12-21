import { AppResult, ResultFactory } from '../../common';
import { SourceBoundaryAnchor } from '../../domain/model/CoreTypes';
import {
  ProjectEditRevision,
  ReplacementTake,
  SegmentEditDecision,
  TransitionDecision
} from '../../domain/model/EditModels';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { applicationFailure } from '../ApplicationError';
import {
  CaptureSessionInput,
  InsertSegmentPlacement,
  RecordInsertedSegmentInput,
  StartCaptureOutput,
  StopInsertedSegmentOutput
} from '../dto/UseCaseContracts';
import {
  AssetCatalogPort,
  AudioCapturePort,
  AudioProbePort,
  CapturedDraft
} from '../port/MediaPorts';
import {
  OperationCheckpoint,
  OperationCheckpointStore,
  ProjectFileStore
} from '../port/PersistencePorts';
import { ClockPort, ContentHashPort, IdGeneratorPort } from '../port/RuntimePorts';
import { RecognitionObserver, SpeechRecognitionPort } from '../port/RecognitionPorts';
import { NeverCancelledToken } from '../cancellation/NeverCancelledToken';
import { RevisionMutationService } from '../service/RevisionMutationService';

class InsertedSegmentRecognitionObserver implements RecognitionObserver {
  onProgress(): void {
  }
}

interface ActiveInsertedCapture {
  projectId: string;
  operationId: string;
  sessionId: string;
  expectedHeadRevisionId: string;
  anchorSegmentId: string;
  anchorRangeRevision: number;
  placement: InsertSegmentPlacement;
  stagedRelativePath: string;
}

export class RecordInsertedSegmentUseCase {
  private readonly files: ProjectFileStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly capture: AudioCapturePort;
  private readonly probe: AudioProbePort;
  private readonly assets: AssetCatalogPort;
  private readonly mutations: RevisionMutationService;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;
  private readonly recognition: SpeechRecognitionPort;
  private active?: ActiveInsertedCapture;

  constructor(files: ProjectFileStore, checkpoints: OperationCheckpointStore,
    capture: AudioCapturePort, probe: AudioProbePort, assets: AssetCatalogPort,
    mutations: RevisionMutationService, ids: IdGeneratorPort,
    clock: ClockPort, hashes: ContentHashPort, recognition: SpeechRecognitionPort) {
    this.files = files;
    this.checkpoints = checkpoints;
    this.capture = capture;
    this.probe = probe;
    this.assets = assets;
    this.mutations = mutations;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
    this.recognition = recognition;
  }

  async start(input: RecordInsertedSegmentInput): Promise<AppResult<StartCaptureOutput>> {
    const operationId = this.ids.nextOperationId();
    if (this.active !== undefined) {
      return applicationFailure<StartCaptureOutput>('MICROPHONE_IN_USE',
        'startInsertedSegment', 'error_microphone_in_use', true, 'RETRY', operationId);
    }
    if (input.sampleRateHz <= 0 || input.channelCount <= 0) {
      return applicationFailure<StartCaptureOutput>('CAPTURE_FORMAT_INVALID',
        'startInsertedSegment', 'error_capture_format_invalid', true,
        'RETURN_TO_EDITOR', operationId);
    }
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, operationId);
    if (!current.ok) {
      return ResultFactory.failure<StartCaptureOutput>(current.error);
    }
    const anchor = this.findSegment(current.value, input.anchorSegmentId);
    if (anchor === undefined) {
      return this.missingSegment<StartCaptureOutput>(operationId);
    }
    if (anchor.rangeRevision !== input.expectedRangeRevision) {
      return this.rangeChanged<StartCaptureOutput>(operationId);
    }

    const staging = await this.files.reserveStaging(input.projectId,
      operationId, '.m4a.part');
    if (!staging.ok) {
      return ResultFactory.failure<StartCaptureOutput>(staging.error);
    }
    const checkpoint = await this.createCheckpoint(input, operationId,
      staging.value.privateRelativePath);
    if (!checkpoint.ok) {
      return ResultFactory.failure<StartCaptureOutput>(checkpoint.error);
    }
    const session = await this.capture.prepare({
      operationId: operationId,
      projectId: input.projectId,
      purpose: 'REPLACEMENT',
      staging: staging.value,
      sampleRateHz: input.sampleRateHz,
      channelCount: input.channelCount
    });
    if (!session.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId,
        'FAILED', this.clock.nowMs());
      return ResultFactory.failure<StartCaptureOutput>(session.error);
    }
    this.active = {
      projectId: input.projectId,
      operationId: operationId,
      sessionId: session.value.sessionId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      anchorSegmentId: input.anchorSegmentId,
      anchorRangeRevision: input.expectedRangeRevision,
      placement: input.placement,
      stagedRelativePath: staging.value.privateRelativePath
    };
    const running = await this.checkpoints.markPhase(input.projectId,
      operationId, 'RUNNING', this.clock.nowMs());
    if (!running.ok) {
      await this.capture.cancel(session.value.sessionId);
      this.active = undefined;
      return ResultFactory.failure<StartCaptureOutput>(running.error);
    }
    return ResultFactory.success<StartCaptureOutput>({
      operationId: operationId,
      sessionId: session.value.sessionId
    });
  }

  async stop(input: CaptureSessionInput): Promise<AppResult<StopInsertedSegmentOutput>> {
    const active = this.requireActive(input, 'stopInsertedSegment');
    if (!active.ok) {
      return ResultFactory.failure<StopInsertedSegmentOutput>(active.error);
    }
    const stopped = await this.capture.stop(active.value.sessionId);
    this.active = undefined;
    if (!stopped.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopInsertedSegmentOutput>(stopped.error);
    }
    await this.markPhase(active.value, 'STAGED');
    const draftValidation = this.validateDraft(active.value, stopped.value);
    if (!draftValidation.ok) {
      return ResultFactory.failure<StopInsertedSegmentOutput>(draftValidation.error);
    }
    const probed = await this.probe.probe(active.value.projectId,
      stopped.value.stagedRelativePath);
    if (!probed.ok) {
      return ResultFactory.failure<StopInsertedSegmentOutput>(probed.error);
    }
    if (!probed.value.hasAudioTrack || !probed.value.decodable ||
      probed.value.nativeFrameCount <= 0) {
      return applicationFailure<StopInsertedSegmentOutput>('TAKE_AUDIO_INVALID',
        'stopInsertedSegment', 'error_take_audio_invalid', true,
        'RETRY', active.value.operationId);
    }
    const contentHash = await this.hashes.hashPrivateFile(active.value.projectId,
      stopped.value.stagedRelativePath, 'hashInsertedSegment');
    if (!contentHash.ok) {
      return ResultFactory.failure<StopInsertedSegmentOutput>(contentHash.error);
    }
    const current = await this.mutations.loadExpectedHead(active.value.projectId,
      active.value.expectedHeadRevisionId, active.value.operationId);
    if (!current.ok) {
      return ResultFactory.failure<StopInsertedSegmentOutput>(current.error);
    }
    const anchor = this.findSegment(current.value, active.value.anchorSegmentId);
    if (anchor === undefined) {
      return this.missingSegment<StopInsertedSegmentOutput>(active.value.operationId);
    }
    if (anchor.rangeRevision !== active.value.anchorRangeRevision) {
      return this.rangeChanged<StopInsertedSegmentOutput>(active.value.operationId);
    }

    const takeId = this.ids.nextTakeId();
    const asset = this.createAsset(takeId, contentHash.value,
      probed.value.byteLength, probed.value.durationUs,
      probed.value.nativeFrameCount, probed.value.sampleRateHz,
      probed.value.channelCount, probed.value.codec, probed.value.container);
    const sealed = await this.files.sealAsset({
      projectId: active.value.projectId,
      operationId: active.value.operationId,
      asset: asset,
      stagedRelativePath: stopped.value.stagedRelativePath
    });
    if (!sealed.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopInsertedSegmentOutput>(sealed.error);
    }
    const recognized = await this.recognition.recognize({
      operationId: active.value.operationId,
      projectId: active.value.projectId,
      sourceContentHash: sealed.value.contentHash,
      sourceAsset: sealed.value,
      pcmInput: {
        projectId: active.value.projectId,
        assetId: sealed.value.assetId,
        privateRelativePath: sealed.value.privateRelativePath,
        sourceContentHash: sealed.value.contentHash,
        sampleRateHz: sealed.value.sampleRateHz,
        channelCount: sealed.value.channelCount,
        sampleFormat: 'S16LE'
      },
      locale: 'zh-CN',
      glossary: []
    }, new InsertedSegmentRecognitionObserver(), new NeverCancelledToken());
    if (!recognized.ok || recognized.value.fullText.trim().length === 0) {
      await this.markPhase(active.value, 'FAILED');
      await this.files.moveToTrash(active.value.projectId, sealed.value.privateRelativePath);
      if (!recognized.ok) {
        return ResultFactory.failure<StopInsertedSegmentOutput>(recognized.error);
      }
      return applicationFailure<StopInsertedSegmentOutput>('CORE_SPEECH_NO_SPEECH',
        'recognizeInsertedSegment', 'error_core_speech_no_speech', true,
        'RETRY', active.value.operationId);
    }
    const savedAsset = await this.assets.saveAsset(active.value.projectId, sealed.value);
    if (!savedAsset.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopInsertedSegmentOutput>(savedAsset.error);
    }

    const segmentId = `segment-${active.value.operationId}-inserted`;
    const point: SourceBoundaryAnchor = active.value.placement === 'BEFORE' ?
      anchor.sourceRange.start : anchor.sourceRange.end;
    const segment: TranscriptSegment = {
      segmentId: segmentId,
      order: 0,
      tokenIds: [],
      displayText: recognized.value.fullText.trim(),
      sourceRange: {
        start: { timeUs: point.timeUs, nativeFrame: point.nativeFrame },
        end: { timeUs: point.timeUs, nativeFrame: point.nativeFrame }
      },
      boundaryOrigin: 'INSERTED',
      textRevision: 0,
      textUndoStack: [],
      rangeRevision: 0
    };
    const take: ReplacementTake = {
      takeId: takeId,
      targetSegmentId: segmentId,
      targetRangeRevision: 0,
      rawAssetId: savedAsset.value.assetId,
      contentRange: { startFrame: 0, endFrame: savedAsset.value.nativeFrameCount },
      state: 'READY',
      qualityCodes: [],
      createdAtMs: this.clock.nowMs()
    };
    const segments = this.insertAndReindex(current.value.segments, segment,
      active.value.anchorSegmentId, active.value.placement);
    const takes = current.value.takes.slice();
    takes.push(take);
    const decisions = current.value.segmentDecisions.slice();
    const insertedDecision: SegmentEditDecision = {
      segmentId: segmentId,
      targetRangeRevision: 0,
      selectionKind: 'TAKE',
      selectedTakeId: takeId,
      gainDb: 0,
      fadeInUs: current.value.dspProfileSnapshot.defaultFadeInUs,
      fadeOutUs: current.value.dspProfileSnapshot.defaultFadeOutUs
    };
    decisions.splice(segment.order, 0, insertedDecision);
    const source = await this.assets.getAsset(active.value.projectId,
      current.value.sourceAssetId);
    if (!source.ok) {
      return ResultFactory.failure<StopInsertedSegmentOutput>(source.error);
    }
    const transitions = this.rebuildTransitions(segments,
      current.value.transitionDecisions, source.value, active.value.operationId);
    const revisionDraft = this.mutations.copyState(current.value,
      segments, takes, decisions, transitions);
    const committed = await this.mutations.commit({
      operationId: active.value.operationId,
      projectId: active.value.projectId,
      expectedHeadRevisionId: active.value.expectedHeadRevisionId,
      commandKind: 'INSERT_RECORDED_SEGMENT',
      affectedIds: [segmentId, takeId, savedAsset.value.assetId],
      draft: revisionDraft
    });
    if (!committed.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopInsertedSegmentOutput>(committed.error);
    }
    await this.markPhase(active.value, 'COMMITTED');
    return ResultFactory.success<StopInsertedSegmentOutput>({
      segment: segment,
      take: take,
      rawAsset: savedAsset.value,
      revision: committed.value.revision,
      receipt: committed.value.receipt
    });
  }

  async cancel(input: CaptureSessionInput): Promise<AppResult<void>> {
    const active = this.requireActive(input, 'cancelInsertedSegment');
    if (!active.ok) {
      return ResultFactory.failure<void>(active.error);
    }
    const cancelled = await this.capture.cancel(active.value.sessionId);
    if (!cancelled.ok) {
      await this.markPhase(active.value, 'CANCELLING');
      return ResultFactory.failure<void>(cancelled.error);
    }
    this.active = undefined;
    await this.markPhase(active.value, 'FAILED');
    const discarded = await this.files.moveToTrash(active.value.projectId,
      active.value.stagedRelativePath);
    if (!discarded.ok) {
      return ResultFactory.failure<void>(discarded.error);
    }
    return ResultFactory.success<void>(undefined);
  }

  private insertAndReindex(existing: Array<TranscriptSegment>, inserted: TranscriptSegment,
    anchorSegmentId: string, placement: InsertSegmentPlacement): Array<TranscriptSegment> {
    const output: Array<TranscriptSegment> = [];
    for (let index = 0; index < existing.length; index++) {
      if (existing[index].segmentId === anchorSegmentId && placement === 'BEFORE') {
        output.push(this.copyWithOrder(inserted, output.length));
      }
      output.push(this.copyWithOrder(existing[index], output.length));
      if (existing[index].segmentId === anchorSegmentId && placement === 'AFTER') {
        output.push(this.copyWithOrder(inserted, output.length));
      }
    }
    inserted.order = placement === 'BEFORE' ?
      this.findSegmentIndex(existing, anchorSegmentId) :
      this.findSegmentIndex(existing, anchorSegmentId) + 1;
    return output;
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
      const existing = this.findReusableTransition(previous,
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
        mode: existing === undefined ? 'FIXED_SILENCE' : existing.mode,
        fixedSilenceUs: existing === undefined || existing.mode === 'PRESERVE_SOURCE' ?
          0 : existing.fixedSilenceUs
      });
    }
    return transitions;
  }

  private findReusableTransition(previous: Array<TransitionDecision>,
    leftSegmentId: string | undefined, rightSegmentId: string | undefined): TransitionDecision | undefined {
    for (let index = 0; index < previous.length; index++) {
      const candidate = previous[index];
      if (candidate.leftSegmentId === leftSegmentId &&
        candidate.rightSegmentId === rightSegmentId) {
        return candidate;
      }
    }
    return undefined;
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

  private async createCheckpoint(input: RecordInsertedSegmentInput,
    operationId: string, stagedRelativePath: string): Promise<AppResult<OperationCheckpoint>> {
    const seed = input.projectId + '|' + operationId + '|INSERT_SEGMENT|' +
      input.expectedHeadRevisionId + '|' + input.anchorSegmentId + '|' +
      input.expectedRangeRevision.toString() + '|' + input.placement + '|' +
      stagedRelativePath;
    const hash = await this.hashes.hashText(seed, 'createInsertedSegmentCheckpoint');
    if (!hash.ok) {
      return ResultFactory.failure<OperationCheckpoint>(hash.error);
    }
    return this.checkpoints.save({
      operationId: operationId,
      projectId: input.projectId,
      operation: 'RECORD_TAKE',
      phase: 'STARTED',
      startedRevisionId: input.expectedHeadRevisionId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      stagedAssetRelativePath: stagedRelativePath,
      processedFrame: 0,
      updatedAtMs: this.clock.nowMs(),
      checkpointHash: hash.value
    });
  }

  private validateDraft(active: ActiveInsertedCapture,
    draft: CapturedDraft): AppResult<void> {
    if (draft.operationId !== active.operationId ||
      draft.sessionId !== active.sessionId ||
      draft.stagedRelativePath !== active.stagedRelativePath) {
      return applicationFailure<void>('CAPTURE_DRAFT_MISMATCH',
        'stopInsertedSegment', 'error_capture_draft_mismatch', false,
        'RETURN_TO_EDITOR', active.operationId);
    }
    if (!draft.decodable || draft.validFrameCount <= 0) {
      return applicationFailure<void>('CAPTURE_DRAFT_REQUIRES_RECOVERY',
        'stopInsertedSegment', 'error_capture_draft_requires_recovery', true,
        'RETRY', active.operationId);
    }
    return ResultFactory.success<void>(undefined);
  }

  private createAsset(takeId: string, contentHash: string, byteLength: number,
    durationUs: number, nativeFrameCount: number, sampleRateHz: number,
    channelCount: number, codec: string, container: string): AudioAsset {
    return {
      assetId: this.ids.nextAssetId(),
      kind: 'REPLACEMENT_RAW',
      privateRelativePath: 'takes/' + takeId + '.m4a',
      contentHash: contentHash,
      byteLength: byteLength,
      durationUs: durationUs,
      nativeFrameCount: nativeFrameCount,
      sampleRateHz: sampleRateHz,
      channelCount: channelCount,
      codec: codec,
      container: container,
      createdAtMs: this.clock.nowMs()
    };
  }

  private requireActive(input: CaptureSessionInput,
    operation: string): AppResult<ActiveInsertedCapture> {
    if (this.active === undefined || this.active.projectId !== input.projectId ||
      this.active.operationId !== input.operationId ||
      this.active.sessionId !== input.sessionId) {
      return applicationFailure<ActiveInsertedCapture>('CAPTURE_SESSION_NOT_FOUND',
        operation, 'error_capture_session_not_found', true,
        'RETURN_TO_EDITOR', input.operationId);
    }
    return ResultFactory.success<ActiveInsertedCapture>(this.active);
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

  private findSegmentIndex(segments: Array<TranscriptSegment>, segmentId: string): number {
    for (let index = 0; index < segments.length; index++) {
      if (segments[index].segmentId === segmentId) {
        return index;
      }
    }
    return 0;
  }

  private async markPhase(active: ActiveInsertedCapture,
    phase: 'CANCELLING' | 'STAGED' | 'COMMITTED' | 'FAILED'): Promise<void> {
    await this.checkpoints.markPhase(active.projectId, active.operationId,
      phase, this.clock.nowMs());
  }

  private missingSegment<T>(operationId: string): AppResult<T> {
    return applicationFailure<T>('SEGMENT_NOT_FOUND', 'recordInsertedSegment',
      'error_segment_not_found', true, 'RETURN_TO_EDITOR', operationId);
  }

  private rangeChanged<T>(operationId: string): AppResult<T> {
    return applicationFailure<T>('SEGMENT_RANGE_CHANGED', 'recordInsertedSegment',
      'error_segment_range_changed', true, 'RETURN_TO_EDITOR', operationId);
  }
}
