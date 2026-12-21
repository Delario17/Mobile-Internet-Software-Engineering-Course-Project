import { AppResult, ResultFactory } from '../../common';
import {
  RecoverProjectInput,
  RecoverProjectOutput,
  RecoveryIssue,
  UseCase
} from '../dto/UseCaseContracts';
import {
  OperationCheckpointStore,
  ProjectRepository,
  RevisionStore
} from '../port/PersistencePorts';
import { AssetCatalogPort } from '../port/MediaPorts';
import { AudioAsset, AudioProject, ProjectPhase } from '../../domain/model/ProjectModels';
import { ClockPort } from '../port/RuntimePorts';

export class RecoverProjectUseCase implements UseCase<RecoverProjectInput,
  RecoverProjectOutput> {
  private readonly projects: ProjectRepository;
  private readonly revisions: RevisionStore;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly assets: AssetCatalogPort;
  private readonly clock: ClockPort;

  constructor(projects: ProjectRepository, revisions: RevisionStore,
    checkpoints: OperationCheckpointStore, assets: AssetCatalogPort,
    clock: ClockPort) {
    this.projects = projects;
    this.revisions = revisions;
    this.checkpoints = checkpoints;
    this.assets = assets;
    this.clock = clock;
  }

  async execute(input: RecoverProjectInput): Promise<AppResult<RecoverProjectOutput>> {
    const project = await this.projects.get(input.projectId);
    if (!project.ok) {
      return ResultFactory.failure<RecoverProjectOutput>(project.error);
    }
    const pending = await this.checkpoints.listRecoverable(input.projectId);
    if (!pending.ok) {
      return ResultFactory.failure<RecoverProjectOutput>(pending.error);
    }
    const issues: Array<RecoveryIssue> = [];
    for (let index: number = 0; index < pending.value.length; index++) {
      issues.push({
        code: 'OPERATION_RECOVERY_REQUIRED',
        recoverable: true,
        relatedOperationId: pending.value[index].operationId
      });
      await this.checkpoints.markPhase(input.projectId,
        pending.value[index].operationId, 'FAILED', this.clock.nowMs());
    }
    const restoredProjectResult = await this.restoreInterruptedPhase(project.value,
      pending.value.length > 0);
    if (!restoredProjectResult.ok) {
      return ResultFactory.failure<RecoverProjectOutput>(restoredProjectResult.error);
    }
    const restoredProject = restoredProjectResult.value;
    let sourceAsset: AudioAsset | undefined = undefined;
    if (restoredProject.sourceAssetId !== undefined) {
      const loadedAsset = await this.assets.getAsset(input.projectId,
        restoredProject.sourceAssetId);
      if (loadedAsset.ok) {
        sourceAsset = loadedAsset.value;
      } else {
        issues.push({ code: 'SOURCE_ASSET_UNAVAILABLE', recoverable: true });
      }
    }
    if (restoredProject.headRevisionId === undefined) {
      return ResultFactory.success<RecoverProjectOutput>({
        project: restoredProject,
        sourceAsset: sourceAsset,
        checkpoints: pending.value,
        issues: issues
      });
    }
    const revision = await this.revisions.readRevision(input.projectId,
      restoredProject.headRevisionId);
    if (!revision.ok) {
      issues.push({ code: 'HEAD_REVISION_CORRUPTED', recoverable: true });
      return ResultFactory.success<RecoverProjectOutput>({
        project: restoredProject,
        sourceAsset: sourceAsset,
        checkpoints: pending.value,
        issues: issues
      });
    }
    return ResultFactory.success<RecoverProjectOutput>({
      project: restoredProject,
      sourceAsset: sourceAsset,
      revision: revision.value,
      checkpoints: pending.value,
      issues: issues
    });
  }

  private async restoreInterruptedPhase(project: AudioProject,
    hasPendingOperation: boolean): Promise<AppResult<AudioProject>> {
    if (!hasPendingOperation) {
      return ResultFactory.success<AudioProject>(project);
    }
    let phase: ProjectPhase = project.phase;
    if (project.phase === 'ACQUIRING_SOURCE') {
      phase = 'RECOVERY_REQUIRED';
    } else if (project.phase === 'RECOGNIZING') {
      phase = project.sourceAssetId === undefined ? 'RECOVERY_REQUIRED' : 'SOURCE_READY';
    }
    if (phase === project.phase) {
      return ResultFactory.success<AudioProject>(project);
    }
    return this.projects.save({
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
    });
  }
}
