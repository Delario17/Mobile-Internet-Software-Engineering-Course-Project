import { AppResult, ResultFactory } from '../../common';
import { CancellationToken, OperationProgress } from '../../domain/model/CoreTypes';
import {
  ExportTimelineInput,
  ExportTimelineOutput,
  UseCase
} from '../dto/UseCaseContracts';
import {
  AudioExportPublicationPort,
  AudioRenderPort,
  RenderManifestCompilerPort
} from '../port/MediaPorts';
import {
  ExportRecord,
  ExportRecordStore,
  OperationCheckpoint,
  OperationCheckpointStore,
  ProjectFileStore,
  RevisionStore
} from '../port/PersistencePorts';
import { ClockPort, ContentHashPort, IdGeneratorPort } from '../port/RuntimePorts';
import { NeverCancelledToken } from '../cancellation/NeverCancelledToken';
import { applicationFailure } from '../ApplicationError';

export class ExportTimelineUseCase implements UseCase<ExportTimelineInput,
  ExportTimelineOutput> {
  private readonly revisions: RevisionStore;
  private readonly compiler: RenderManifestCompilerPort;
  private readonly files: ProjectFileStore;
  private readonly renderer: AudioRenderPort;
  private readonly publisher: AudioExportPublicationPort;
  private readonly records: ExportRecordStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;

  constructor(revisions: RevisionStore, compiler: RenderManifestCompilerPort,
    files: ProjectFileStore, renderer: AudioRenderPort,
    publisher: AudioExportPublicationPort, records: ExportRecordStore,
    checkpoints: OperationCheckpointStore, ids: IdGeneratorPort,
    clock: ClockPort, hashes: ContentHashPort) {
    this.revisions = revisions;
    this.compiler = compiler;
    this.files = files;
    this.renderer = renderer;
    this.publisher = publisher;
    this.records = records;
    this.checkpoints = checkpoints;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
  }

  async execute(input: ExportTimelineInput,
    cancellation?: CancellationToken): Promise<AppResult<ExportTimelineOutput>> {
    const operationId: string = this.ids.nextOperationId();
    const token: CancellationToken = cancellation === undefined ?
      new NeverCancelledToken() : cancellation;
    const revision = await this.revisions.readRevision(input.projectId, input.revisionId);
    if (!revision.ok) {
      return ResultFactory.failure<ExportTimelineOutput>(revision.error);
    }
    const manifest = await this.compiler.compile(input.projectId, revision.value,
      'EXPORT', input.format);
    if (!manifest.ok) {
      return ResultFactory.failure<ExportTimelineOutput>(manifest.error);
    }
    const staging = await this.files.reserveStaging(input.projectId, operationId,
      '.' + input.extension + '.part');
    if (!staging.ok) {
      return ResultFactory.failure<ExportTimelineOutput>(staging.error);
    }
    const checkpoint = await this.startCheckpoint(input, operationId,
      manifest.value.manifestHash, staging.value.privateRelativePath);
    if (!checkpoint.ok) {
      return ResultFactory.failure<ExportTimelineOutput>(checkpoint.error);
    }
    const rendered = await this.renderer.export({
      operationId: operationId,
      projectId: input.projectId,
      manifest: manifest.value,
      format: input.format,
      staging: staging.value
    }, (progress: OperationProgress): void => {
      input.onProgress(progress.completedUnits, progress.totalUnits);
    }, token);
    if (!rendered.ok) {
      await this.recordFailure(input, operationId, manifest.value.manifestHash,
        staging.value.privateRelativePath, rendered.error.code,
        token.cancelled ? 'CANCELLED' : 'FAILED');
      return ResultFactory.failure<ExportTimelineOutput>(rendered.error);
    }

    const exportId: string = this.ids.nextExportId();
    const staged: ExportRecord = {
      exportId: exportId,
      operationId: operationId,
      projectId: input.projectId,
      revisionId: input.revisionId,
      manifestHash: manifest.value.manifestHash,
      status: 'STAGED',
      stagedRelativePath: rendered.value.stagedRelativePath,
      outputContentHash: rendered.value.outputContentHash,
      createdAtMs: this.clock.nowMs()
    };
    const stagedSaved = await this.records.append(staged);
    if (!stagedSaved.ok) {
      return ResultFactory.failure<ExportTimelineOutput>(stagedSaved.error);
    }
    await this.checkpoints.markPhase(input.projectId, operationId, 'STAGED', this.clock.nowMs());
    const published = await this.publisher.publish({
      operationId: operationId,
      projectId: input.projectId,
      stagedRelativePath: rendered.value.stagedRelativePath,
      suggestedFileName: input.suggestedFileName,
      extension: input.extension
    });
    if (!published.ok) {
      const failed: ExportRecord = {
        exportId: exportId,
        operationId: operationId,
        projectId: input.projectId,
        revisionId: input.revisionId,
        manifestHash: manifest.value.manifestHash,
        status: 'FAILED',
        stagedRelativePath: rendered.value.stagedRelativePath,
        outputContentHash: rendered.value.outputContentHash,
        failureCode: published.error.code,
        createdAtMs: staged.createdAtMs,
        completedAtMs: this.clock.nowMs()
      };
      await this.records.append(failed);
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<ExportTimelineOutput>(published.error);
    }
    const completed: ExportRecord = {
      exportId: exportId,
      operationId: operationId,
      projectId: input.projectId,
      revisionId: input.revisionId,
      manifestHash: manifest.value.manifestHash,
      status: 'PUBLISHED',
      targetUri: published.value.targetUri,
      outputContentHash: rendered.value.outputContentHash,
      createdAtMs: staged.createdAtMs,
      completedAtMs: this.clock.nowMs()
    };
    const completedSaved = await this.records.append(completed);
    if (!completedSaved.ok) {
      return ResultFactory.failure<ExportTimelineOutput>(completedSaved.error);
    }
    await this.checkpoints.markPhase(input.projectId, operationId, 'COMMITTED', this.clock.nowMs());
    return ResultFactory.success<ExportTimelineOutput>({ record: completedSaved.value });
  }

  private async startCheckpoint(input: ExportTimelineInput, operationId: string,
    manifestHash: string, stagedPath: string): Promise<AppResult<OperationCheckpoint>> {
    const checksum = await this.hashes.hashText(input.projectId + '|' + operationId +
      '|' + input.revisionId + '|' + manifestHash + '|' + stagedPath,
    'createExportCheckpoint');
    if (!checksum.ok) {
      return ResultFactory.failure<OperationCheckpoint>(checksum.error);
    }
    return this.checkpoints.save({
      operationId: operationId,
      projectId: input.projectId,
      operation: 'EXPORT',
      phase: 'STARTED',
      startedRevisionId: input.revisionId,
      expectedHeadRevisionId: input.revisionId,
      stagedAssetRelativePath: stagedPath,
      processedFrame: 0,
      updatedAtMs: this.clock.nowMs(),
      checkpointHash: checksum.value
    });
  }

  private async recordFailure(input: ExportTimelineInput, operationId: string,
    manifestHash: string, stagedPath: string, failureCode: string,
    status: 'FAILED' | 'CANCELLED'): Promise<void> {
    await this.records.append({
      exportId: this.ids.nextExportId(),
      operationId: operationId,
      projectId: input.projectId,
      revisionId: input.revisionId,
      manifestHash: manifestHash,
      status: status,
      stagedRelativePath: stagedPath,
      failureCode: failureCode,
      createdAtMs: this.clock.nowMs(),
      completedAtMs: this.clock.nowMs()
    });
    await this.checkpoints.markPhase(input.projectId, operationId,
      'FAILED', this.clock.nowMs());
  }
}
