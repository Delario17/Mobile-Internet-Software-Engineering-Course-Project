import { AppResult, ResultFactory } from '../../common';
import {
  ProjectEditRevision,
  ReplacementTake
} from '../../domain/model/EditModels';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { applicationFailure } from '../ApplicationError';
import {
  CaptureSessionInput,
  RecordReplacementTakeInput,
  StartCaptureOutput,
  StopReplacementTakeOutput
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
import {
  ClockPort,
  ContentHashPort,
  IdGeneratorPort
} from '../port/RuntimePorts';
import { RevisionMutationService } from '../service/RevisionMutationService';

interface ActiveReplacementCapture {
  projectId: string;
  operationId: string;
  sessionId: string;
  expectedHeadRevisionId: string;
  targetSegmentId: string;
  targetRangeRevision: number;
  stagedRelativePath: string;
}

/**
 * Records an immutable candidate take for one exact segment boundary version.
 * Adding the candidate leaves the segment's current SOURCE/TAKE decision intact.
 */
export class RecordReplacementTakeUseCase {
  private readonly files: ProjectFileStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly capture: AudioCapturePort;
  private readonly probe: AudioProbePort;
  private readonly assets: AssetCatalogPort;
  private readonly mutations: RevisionMutationService;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;
  private active?: ActiveReplacementCapture;

  constructor(files: ProjectFileStore, checkpoints: OperationCheckpointStore,
    capture: AudioCapturePort, probe: AudioProbePort, assets: AssetCatalogPort,
    mutations: RevisionMutationService, ids: IdGeneratorPort,
    clock: ClockPort, hashes: ContentHashPort) {
    this.files = files;
    this.checkpoints = checkpoints;
    this.capture = capture;
    this.probe = probe;
    this.assets = assets;
    this.mutations = mutations;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
  }

  async start(input: RecordReplacementTakeInput): Promise<AppResult<StartCaptureOutput>> {
    const operationId: string = this.ids.nextOperationId();
    if (this.active !== undefined) {
      return applicationFailure<StartCaptureOutput>('MICROPHONE_IN_USE',
        'startReplacementTake', 'error_microphone_in_use', true,
        'RETRY', operationId);
    }
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, operationId);
    if (!current.ok) {
      return ResultFactory.failure<StartCaptureOutput>(current.error);
    }
    const target = this.findSegment(current.value, input.targetSegmentId);
    if (target === undefined) {
      return this.missingSegment<StartCaptureOutput>(operationId);
    }
    if (target.rangeRevision !== input.expectedRangeRevision) {
      return this.rangeChanged<StartCaptureOutput>(operationId);
    }
    if (input.sampleRateHz <= 0 || input.channelCount <= 0) {
      return applicationFailure<StartCaptureOutput>('CAPTURE_FORMAT_INVALID',
        'startReplacementTake', 'error_capture_format_invalid', true,
        'RETURN_TO_EDITOR', operationId);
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
      targetSegmentId: input.targetSegmentId,
      targetRangeRevision: input.expectedRangeRevision,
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

  async pause(input: CaptureSessionInput): Promise<AppResult<void>> {
    const active = this.requireActive(input, 'pauseReplacementTake');
    if (!active.ok) {
      return ResultFactory.failure<void>(active.error);
    }
    return this.capture.pause(active.value.sessionId);
  }

  async resume(input: CaptureSessionInput): Promise<AppResult<void>> {
    const active = this.requireActive(input, 'resumeReplacementTake');
    if (!active.ok) {
      return ResultFactory.failure<void>(active.error);
    }
    return this.capture.resume(active.value.sessionId);
  }

  async stop(input: CaptureSessionInput): Promise<AppResult<StopReplacementTakeOutput>> {
    const active = this.requireActive(input, 'stopReplacementTake');
    if (!active.ok) {
      return ResultFactory.failure<StopReplacementTakeOutput>(active.error);
    }
    const stopped = await this.capture.stop(active.value.sessionId);
    this.active = undefined;
    if (!stopped.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopReplacementTakeOutput>(stopped.error);
    }
    await this.markPhase(active.value, 'STAGED');
    const draftValidation = this.validateDraft(active.value, stopped.value);
    if (!draftValidation.ok) {
      return ResultFactory.failure<StopReplacementTakeOutput>(draftValidation.error);
    }

    const probed = await this.probe.probe(active.value.projectId,
      stopped.value.stagedRelativePath);
    if (!probed.ok) {
      return ResultFactory.failure<StopReplacementTakeOutput>(probed.error);
    }
    if (!probed.value.hasAudioTrack || !probed.value.decodable ||
      probed.value.nativeFrameCount <= 0) {
      return applicationFailure<StopReplacementTakeOutput>('TAKE_AUDIO_INVALID',
        'stopReplacementTake', 'error_take_audio_invalid', true,
        'RETRY', active.value.operationId);
    }
    const contentHash = await this.hashes.hashPrivateFile(active.value.projectId,
      stopped.value.stagedRelativePath, 'hashReplacementTake');
    if (!contentHash.ok) {
      return ResultFactory.failure<StopReplacementTakeOutput>(contentHash.error);
    }

    const current = await this.mutations.loadExpectedHead(active.value.projectId,
      active.value.expectedHeadRevisionId, active.value.operationId);
    if (!current.ok) {
      return ResultFactory.failure<StopReplacementTakeOutput>(current.error);
    }
    const target = this.findSegment(current.value, active.value.targetSegmentId);
    if (target === undefined) {
      return this.missingSegment<StopReplacementTakeOutput>(active.value.operationId);
    }
    if (target.rangeRevision !== active.value.targetRangeRevision) {
      return this.rangeChanged<StopReplacementTakeOutput>(active.value.operationId);
    }

    const takeId: string = this.ids.nextTakeId();
    const asset: AudioAsset = this.createAsset(takeId,
      contentHash.value, probed.value.byteLength, probed.value.durationUs,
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
      return ResultFactory.failure<StopReplacementTakeOutput>(sealed.error);
    }
    const savedAsset = await this.assets.saveAsset(active.value.projectId, sealed.value);
    if (!savedAsset.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopReplacementTakeOutput>(savedAsset.error);
    }

    const take: ReplacementTake = {
      takeId: takeId,
      targetSegmentId: target.segmentId,
      targetRangeRevision: target.rangeRevision,
      rawAssetId: savedAsset.value.assetId,
      contentRange: {
        startFrame: 0,
        endFrame: savedAsset.value.nativeFrameCount
      },
      state: 'READY',
      qualityCodes: [],
      createdAtMs: this.clock.nowMs()
    };
    const takes: Array<ReplacementTake> = current.value.takes.slice();
    takes.push(take);
    const draft = this.mutations.copyState(
      current.value,
      current.value.segments,
      takes,
      current.value.segmentDecisions,
      current.value.transitionDecisions
    );
    const committed = await this.mutations.commit({
      operationId: active.value.operationId,
      projectId: active.value.projectId,
      expectedHeadRevisionId: active.value.expectedHeadRevisionId,
      commandKind: 'ADD_REPLACEMENT_TAKE',
      affectedIds: [target.segmentId, take.takeId, savedAsset.value.assetId],
      draft: draft
    });
    if (!committed.ok) {
      await this.markPhase(active.value, 'FAILED');
      return ResultFactory.failure<StopReplacementTakeOutput>(committed.error);
    }
    await this.markPhase(active.value, 'COMMITTED');
    return ResultFactory.success<StopReplacementTakeOutput>({
      take: take,
      rawAsset: savedAsset.value,
      revision: committed.value.revision,
      receipt: committed.value.receipt
    });
  }

  async cancel(input: CaptureSessionInput): Promise<AppResult<void>> {
    const active = this.requireActive(input, 'cancelReplacementTake');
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

  private async createCheckpoint(input: RecordReplacementTakeInput,
    operationId: string, stagedRelativePath: string): Promise<AppResult<OperationCheckpoint>> {
    const seed: string = input.projectId + '|' + operationId + '|RECORD_TAKE|' +
      input.expectedHeadRevisionId + '|' + input.targetSegmentId + '|' +
      input.expectedRangeRevision.toString() + '|' + stagedRelativePath;
    const hash = await this.hashes.hashText(seed, 'createReplacementTakeCheckpoint');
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

  private validateDraft(active: ActiveReplacementCapture,
    draft: CapturedDraft): AppResult<void> {
    if (draft.operationId !== active.operationId ||
      draft.sessionId !== active.sessionId ||
      draft.stagedRelativePath !== active.stagedRelativePath) {
      return applicationFailure<void>('CAPTURE_DRAFT_MISMATCH',
        'stopReplacementTake', 'error_capture_draft_mismatch', false,
        'RETURN_TO_EDITOR', active.operationId);
    }
    if (!draft.decodable || draft.validFrameCount <= 0) {
      return applicationFailure<void>('CAPTURE_DRAFT_REQUIRES_RECOVERY',
        'stopReplacementTake', 'error_capture_draft_requires_recovery', true,
        'RETRY', active.operationId);
    }
    return ResultFactory.success<void>(undefined);
  }

  private createAsset(takeId: string, contentHash: string,
    byteLength: number, durationUs: number,
    nativeFrameCount: number, sampleRateHz: number, channelCount: number,
    codec: string, container: string): AudioAsset {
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
    operation: string): AppResult<ActiveReplacementCapture> {
    if (this.active === undefined ||
      this.active.projectId !== input.projectId ||
      this.active.operationId !== input.operationId ||
      this.active.sessionId !== input.sessionId) {
      return applicationFailure<ActiveReplacementCapture>('CAPTURE_SESSION_NOT_FOUND',
        operation, 'error_capture_session_not_found', true,
        'RETURN_TO_EDITOR', input.operationId);
    }
    return ResultFactory.success<ActiveReplacementCapture>(this.active);
  }

  private findSegment(revision: ProjectEditRevision,
    segmentId: string): TranscriptSegment | undefined {
    for (let index: number = 0; index < revision.segments.length; index++) {
      if (revision.segments[index].segmentId === segmentId) {
        return revision.segments[index];
      }
    }
    return undefined;
  }

  private async markPhase(active: ActiveReplacementCapture,
    phase: 'CANCELLING' | 'STAGED' | 'COMMITTED' | 'FAILED'): Promise<void> {
    await this.checkpoints.markPhase(active.projectId, active.operationId,
      phase, this.clock.nowMs());
  }

  private missingSegment<T>(operationId: string): AppResult<T> {
    return applicationFailure<T>('SEGMENT_NOT_FOUND', 'recordReplacementTake',
      'error_segment_not_found', true, 'RETURN_TO_EDITOR', operationId);
  }

  private rangeChanged<T>(operationId: string): AppResult<T> {
    return applicationFailure<T>('SEGMENT_RANGE_CHANGED', 'recordReplacementTake',
      'error_segment_range_changed', true, 'RETURN_TO_EDITOR', operationId);
  }
}
