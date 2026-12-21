import { AppResult, ResultFactory } from '../../common';
import { AudioAsset, AudioProject } from '../../domain/model/ProjectModels';
import {
  CaptureSessionInput,
  CaptureSourceAudioInput,
  StartCaptureOutput,
  StopCaptureInput,
  StopCaptureOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { AudioCapturePort, AudioProbePort } from '../port/MediaPorts';
import {
  OperationCheckpoint,
  OperationCheckpointStore,
  ProjectFileStore,
  ProjectRepository
} from '../port/PersistencePorts';
import { ClockPort, ContentHashPort, IdGeneratorPort } from '../port/RuntimePorts';
import { SourceAssetCommitService } from '../service/SourceAssetCommitService';
import { applicationFailure } from '../ApplicationError';

export class StartSourceCaptureUseCase implements UseCase<CaptureSourceAudioInput,
  StartCaptureOutput> {
  private readonly projects: ProjectRepository;
  private readonly files: ProjectFileStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly capture: AudioCapturePort;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;

  constructor(projects: ProjectRepository, files: ProjectFileStore,
    checkpoints: OperationCheckpointStore, capture: AudioCapturePort,
    ids: IdGeneratorPort, clock: ClockPort, hashes: ContentHashPort) {
    this.projects = projects;
    this.files = files;
    this.checkpoints = checkpoints;
    this.capture = capture;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
  }

  async execute(input: CaptureSourceAudioInput): Promise<AppResult<StartCaptureOutput>> {
    const operationId: string = this.ids.nextOperationId();
    const projectResult = await this.projects.get(input.projectId);
    if (!projectResult.ok) {
      return ResultFactory.failure<StartCaptureOutput>(projectResult.error);
    }
    const project: AudioProject = projectResult.value;
    if (project.phase !== 'NEW' && project.phase !== 'RECOVERY_REQUIRED') {
      return applicationFailure<StartCaptureOutput>('PROJECT_PHASE_INVALID',
        'startSourceCapture', 'error_project_phase_invalid', true,
        'RETURN_TO_EDITOR', operationId);
    }
    const staging = await this.files.reserveStaging(input.projectId, operationId, '.m4a.part');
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
      purpose: 'SOURCE',
      staging: staging.value,
      sampleRateHz: input.sampleRateHz,
      channelCount: input.channelCount
    });
    if (!session.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<StartCaptureOutput>(session.error);
    }
    const acquiring = this.copyWithPhase(project, 'ACQUIRING_SOURCE');
    const saved = await this.projects.save(acquiring);
    if (!saved.ok) {
      await this.capture.cancel(session.value.sessionId);
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<StartCaptureOutput>(saved.error);
    }
    await this.checkpoints.markPhase(input.projectId, operationId, 'RUNNING', this.clock.nowMs());
    return ResultFactory.success<StartCaptureOutput>({
      operationId: operationId,
      sessionId: session.value.sessionId
    });
  }

  private async createCheckpoint(input: CaptureSourceAudioInput,
    operationId: string, stagedPath: string): Promise<AppResult<OperationCheckpoint>> {
    const hash = await this.hashes.hashText(input.projectId + '|' + operationId +
      '|CAPTURE|' + stagedPath, 'createCaptureCheckpoint');
    if (!hash.ok) {
      return ResultFactory.failure<OperationCheckpoint>(hash.error);
    }
    return this.checkpoints.save({
      operationId: operationId,
      projectId: input.projectId,
      operation: 'ACQUIRE_SOURCE',
      phase: 'STARTED',
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      stagedAssetRelativePath: stagedPath,
      processedFrame: 0,
      updatedAtMs: this.clock.nowMs(),
      checkpointHash: hash.value
    });
  }

  private copyWithPhase(project: AudioProject,
    phase: 'ACQUIRING_SOURCE'): AudioProject {
    return {
      projectId: project.projectId,
      name: project.name,
      inputMode: project.inputMode,
      outline: project.outline,
      glossary: project.glossary,
      phase: phase,
      headRevisionId: project.headRevisionId,
      sourceAssetId: project.sourceAssetId,
      schemaVersion: project.schemaVersion,
      createdAtMs: project.createdAtMs,
      updatedAtMs: this.clock.nowMs()
    };
  }
}

export class PauseSourceCaptureUseCase implements UseCase<CaptureSessionInput, void> {
  private readonly capture: AudioCapturePort;

  constructor(capture: AudioCapturePort) {
    this.capture = capture;
  }

  async execute(input: CaptureSessionInput): Promise<AppResult<void>> {
    return this.capture.pause(input.sessionId);
  }
}

export class ResumeSourceCaptureUseCase implements UseCase<CaptureSessionInput, void> {
  private readonly capture: AudioCapturePort;

  constructor(capture: AudioCapturePort) {
    this.capture = capture;
  }

  async execute(input: CaptureSessionInput): Promise<AppResult<void>> {
    return this.capture.resume(input.sessionId);
  }
}

export class CancelSourceCaptureUseCase implements UseCase<CaptureSessionInput, void> {
  private readonly projects: ProjectRepository;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly capture: AudioCapturePort;
  private readonly clock: ClockPort;

  constructor(projects: ProjectRepository, checkpoints: OperationCheckpointStore,
    capture: AudioCapturePort, clock: ClockPort) {
    this.projects = projects;
    this.checkpoints = checkpoints;
    this.capture = capture;
    this.clock = clock;
  }

  async execute(input: CaptureSessionInput): Promise<AppResult<void>> {
    const cancelled = await this.capture.cancel(input.sessionId);
    await this.checkpoints.markPhase(input.projectId, input.operationId,
      cancelled.ok ? 'FAILED' : 'CANCELLING', this.clock.nowMs());
    if (!cancelled.ok) {
      return cancelled;
    }
    const project = await this.projects.get(input.projectId);
    if (project.ok) {
      const restored: AudioProject = {
        projectId: project.value.projectId,
        name: project.value.name,
        inputMode: project.value.inputMode,
        outline: project.value.outline,
        glossary: project.value.glossary,
        phase: project.value.headRevisionId === undefined ? 'NEW' : 'SOURCE_READY',
        headRevisionId: project.value.headRevisionId,
        sourceAssetId: project.value.sourceAssetId,
        schemaVersion: project.value.schemaVersion,
        createdAtMs: project.value.createdAtMs,
        updatedAtMs: this.clock.nowMs()
      };
      await this.projects.save(restored);
    }
    return ResultFactory.success<void>(undefined);
  }
}

export class StopSourceCaptureUseCase implements UseCase<StopCaptureInput,
  StopCaptureOutput> {
  private readonly projects: ProjectRepository;
  private readonly files: ProjectFileStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly capture: AudioCapturePort;
  private readonly probe: AudioProbePort;
  private readonly sourceCommit: SourceAssetCommitService;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;

  constructor(projects: ProjectRepository, files: ProjectFileStore,
    checkpoints: OperationCheckpointStore, capture: AudioCapturePort,
    probe: AudioProbePort, sourceCommit: SourceAssetCommitService,
    ids: IdGeneratorPort, clock: ClockPort, hashes: ContentHashPort) {
    this.projects = projects;
    this.files = files;
    this.checkpoints = checkpoints;
    this.capture = capture;
    this.probe = probe;
    this.sourceCommit = sourceCommit;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
  }

  async execute(input: StopCaptureInput): Promise<AppResult<StopCaptureOutput>> {
    const project = await this.projects.get(input.projectId);
    if (!project.ok) {
      return ResultFactory.failure<StopCaptureOutput>(project.error);
    }
    const draft = await this.capture.stop(input.sessionId);
    if (!draft.ok) {
      await this.checkpoints.markPhase(input.projectId, input.operationId,
        'FAILED', this.clock.nowMs());
      return ResultFactory.failure<StopCaptureOutput>(draft.error);
    }
    if (!draft.value.decodable || draft.value.validFrameCount <= 0) {
      await this.checkpoints.markPhase(input.projectId, input.operationId,
        'STAGED', this.clock.nowMs());
      return applicationFailure<StopCaptureOutput>('CAPTURE_DRAFT_REQUIRES_RECOVERY',
        'stopSourceCapture', 'error_capture_draft_requires_recovery', true,
        'RETRY', input.operationId);
    }
    const probed = await this.probe.probe(input.projectId, draft.value.stagedRelativePath);
    if (!probed.ok) {
      return ResultFactory.failure<StopCaptureOutput>(probed.error);
    }
    const contentHash = await this.hashes.hashPrivateFile(input.projectId,
      draft.value.stagedRelativePath, 'stopSourceCapture');
    if (!contentHash.ok) {
      return ResultFactory.failure<StopCaptureOutput>(contentHash.error);
    }
    const asset: AudioAsset = {
      assetId: this.ids.nextAssetId(),
      kind: 'SOURCE',
      privateRelativePath: 'source/original.m4a',
      contentHash: contentHash.value,
      byteLength: probed.value.byteLength,
      durationUs: probed.value.durationUs,
      nativeFrameCount: probed.value.nativeFrameCount,
      sampleRateHz: probed.value.sampleRateHz,
      channelCount: probed.value.channelCount,
      codec: probed.value.codec,
      container: probed.value.container,
      createdAtMs: this.clock.nowMs()
    };
    const sealed = await this.files.sealAsset({
      projectId: input.projectId,
      operationId: input.operationId,
      asset: asset,
      stagedRelativePath: draft.value.stagedRelativePath
    });
    if (!sealed.ok) {
      return ResultFactory.failure<StopCaptureOutput>(sealed.error);
    }
    const committed = await this.sourceCommit.commit({
      operationId: input.operationId,
      project: project.value,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      asset: sealed.value,
      commandKind: 'RECORD_SOURCE'
    });
    if (!committed.ok) {
      return ResultFactory.failure<StopCaptureOutput>(committed.error);
    }
    await this.checkpoints.markPhase(input.projectId, input.operationId,
      'COMMITTED', this.clock.nowMs());
    return ResultFactory.success<StopCaptureOutput>({
      project: committed.value.project,
      sourceAsset: sealed.value,
      revision: committed.value.revision
    });
  }
}
