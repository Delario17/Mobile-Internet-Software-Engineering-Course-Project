import { AppResult, ResultFactory } from '../../common';
import { AudioAsset, AudioProject } from '../../domain/model/ProjectModels';
import {
  ImportSourceAudioInput,
  ImportSourceAudioOutput,
  UseCase
} from '../dto/UseCaseContracts';
import {
  AudioImportPort,
  AudioProbePort
} from '../port/MediaPorts';
import {
  OperationCheckpoint,
  OperationCheckpointStore,
  ProjectFileStore,
  ProjectRepository
} from '../port/PersistencePorts';
import {
  ClockPort,
  ContentHashPort,
  IdGeneratorPort
} from '../port/RuntimePorts';
import { SourceAssetCommitService } from '../service/SourceAssetCommitService';
import { applicationFailure } from '../ApplicationError';

const MAX_SOURCE_DURATION_US: number = 20 * 60 * 1000000;

export class ImportSourceAudioUseCase implements UseCase<ImportSourceAudioInput,
  ImportSourceAudioOutput> {
  private readonly projects: ProjectRepository;
  private readonly files: ProjectFileStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly importer: AudioImportPort;
  private readonly probe: AudioProbePort;
  private readonly sourceCommit: SourceAssetCommitService;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;

  constructor(projects: ProjectRepository, files: ProjectFileStore,
    checkpoints: OperationCheckpointStore, importer: AudioImportPort,
    probe: AudioProbePort, sourceCommit: SourceAssetCommitService,
    ids: IdGeneratorPort, clock: ClockPort, hashes: ContentHashPort) {
    this.projects = projects;
    this.files = files;
    this.checkpoints = checkpoints;
    this.importer = importer;
    this.probe = probe;
    this.sourceCommit = sourceCommit;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
  }

  async execute(input: ImportSourceAudioInput): Promise<AppResult<ImportSourceAudioOutput>> {
    const operationId: string = this.ids.nextOperationId();
    const projectResult = await this.projects.get(input.projectId);
    if (!projectResult.ok) {
      return ResultFactory.failure<ImportSourceAudioOutput>(projectResult.error);
    }
    const project: AudioProject = projectResult.value;
    if (project.phase !== 'NEW' && project.phase !== 'RECOVERY_REQUIRED') {
      return applicationFailure<ImportSourceAudioOutput>('PROJECT_PHASE_INVALID',
        'importSourceAudio', 'error_project_phase_invalid', true,
        'RETURN_TO_EDITOR', operationId);
    }

    const staging = await this.files.reserveStaging(input.projectId, operationId, '.part');
    if (!staging.ok) {
      return ResultFactory.failure<ImportSourceAudioOutput>(staging.error);
    }
    const checkpoint = await this.createCheckpoint(input, operationId,
      staging.value.privateRelativePath);
    if (!checkpoint.ok) {
      return ResultFactory.failure<ImportSourceAudioOutput>(checkpoint.error);
    }

    const acquiringProject: AudioProject = this.withPhase(project, 'ACQUIRING_SOURCE');
    const acquiringSaved = await this.projects.save(acquiringProject);
    if (!acquiringSaved.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<ImportSourceAudioOutput>(acquiringSaved.error);
    }

    const imported = await this.importer.selectAndCopy({
      operationId: operationId,
      projectId: input.projectId,
      staging: staging.value
    });
    if (!imported.ok) {
      await this.failAndRestore(project, operationId);
      return ResultFactory.failure<ImportSourceAudioOutput>(imported.error);
    }
    const probed = await this.probe.probe(input.projectId, imported.value.stagedRelativePath);
    if (!probed.ok) {
      await this.failAndRestore(project, operationId);
      return ResultFactory.failure<ImportSourceAudioOutput>(probed.error);
    }
    if (!probed.value.hasAudioTrack) {
      await this.failAndRestore(project, operationId);
      return applicationFailure<ImportSourceAudioOutput>('AUDIO_TRACK_MISSING',
        'importSourceAudio', 'error_audio_track_missing', true, 'RESELECT', operationId);
    }
    if (!probed.value.decodable) {
      await this.failAndRestore(project, operationId);
      return applicationFailure<ImportSourceAudioOutput>('AUDIO_FILE_CORRUPTED',
        'importSourceAudio', 'error_audio_file_corrupted', true, 'RESELECT', operationId);
    }
    if (probed.value.durationUs <= 0 || probed.value.durationUs > MAX_SOURCE_DURATION_US) {
      await this.failAndRestore(project, operationId);
      return applicationFailure<ImportSourceAudioOutput>('AUDIO_DURATION_UNSUPPORTED',
        'importSourceAudio', 'error_audio_duration_unsupported', true, 'RESELECT', operationId);
    }

    const contentHash = await this.hashes.hashPrivateFile(input.projectId,
      imported.value.stagedRelativePath, 'importSourceAudio');
    if (!contentHash.ok) {
      await this.failAndRestore(project, operationId);
      return ResultFactory.failure<ImportSourceAudioOutput>(contentHash.error);
    }
    const assetId: string = this.ids.nextAssetId();
    const asset: AudioAsset = {
      assetId: assetId,
      kind: 'SOURCE',
      privateRelativePath: 'source/original.' + this.safeSuffix(probed.value.container),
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
      operationId: operationId,
      asset: asset,
      stagedRelativePath: imported.value.stagedRelativePath
    });
    if (!sealed.ok) {
      await this.failAndRestore(project, operationId);
      return ResultFactory.failure<ImportSourceAudioOutput>(sealed.error);
    }
    const committed = await this.sourceCommit.commit({
      operationId: operationId,
      project: project,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      asset: sealed.value,
      commandKind: 'IMPORT_SOURCE'
    });
    if (!committed.ok) {
      await this.failAndRestore(project, operationId);
      return ResultFactory.failure<ImportSourceAudioOutput>(committed.error);
    }
    await this.checkpoints.markPhase(input.projectId, operationId, 'COMMITTED', this.clock.nowMs());
    return ResultFactory.success<ImportSourceAudioOutput>({
      project: committed.value.project,
      sourceAsset: sealed.value,
      revision: committed.value.revision
    });
  }

  private async createCheckpoint(input: ImportSourceAudioInput, operationId: string,
    stagedPath: string): Promise<AppResult<OperationCheckpoint>> {
    const seed: string = input.projectId + '|' + operationId + '|IMPORT|' + stagedPath;
    const hash = await this.hashes.hashText(seed, 'createImportCheckpoint');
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
      updatedAtMs: this.clock.nowMs(),
      checkpointHash: hash.value
    });
  }

  private async failAndRestore(project: AudioProject, operationId: string): Promise<void> {
    await this.checkpoints.markPhase(project.projectId, operationId, 'FAILED', this.clock.nowMs());
    await this.projects.save(project);
  }

  private withPhase(project: AudioProject,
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

  private safeSuffix(container: string): string {
    const normalized: string = container.toLowerCase();
    if (normalized === 'wav' || normalized === 'm4a' || normalized === 'mp4' ||
      normalized === 'aac' || normalized === 'flac') {
      return normalized;
    }
    return 'audio';
  }
}
