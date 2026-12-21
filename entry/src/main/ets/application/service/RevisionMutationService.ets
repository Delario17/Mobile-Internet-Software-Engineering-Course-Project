import { AppResult, ResultFactory } from '../../common';
import { ProjectEditRevision, CommandKind, CommitReceipt } from '../../domain/model/EditModels';
import { AudioAsset, AudioProject } from '../../domain/model/ProjectModels';
import { RevisionValidator } from '../../domain/service/RevisionValidator';
import { applicationFailure } from '../ApplicationError';
import { AssetCatalogPort } from '../port/MediaPorts';
import { ProjectRepository, RevisionStore } from '../port/PersistencePorts';
import { ClockPort, ContentHashPort, IdGeneratorPort } from '../port/RuntimePorts';

export interface RevisionMutationRequest {
  operationId: string;
  projectId: string;
  expectedHeadRevisionId: string;
  commandKind: CommandKind;
  affectedIds: Array<string>;
  draft: ProjectEditRevision;
}

export interface RevisionMutationResult {
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export class RevisionMutationService {
  private readonly projects: ProjectRepository;
  private readonly revisions: RevisionStore;
  private readonly assets: AssetCatalogPort;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;
  private readonly validator: RevisionValidator;

  constructor(projects: ProjectRepository, revisions: RevisionStore,
    assets: AssetCatalogPort, ids: IdGeneratorPort, clock: ClockPort,
    hashes: ContentHashPort, validator: RevisionValidator) {
    this.projects = projects;
    this.revisions = revisions;
    this.assets = assets;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
    this.validator = validator;
  }

  async loadExpectedHead(projectId: string, expectedHeadRevisionId: string,
    operationId: string): Promise<AppResult<ProjectEditRevision>> {
    const current = await this.revisions.readHead(projectId);
    if (!current.ok) {
      return ResultFactory.failure<ProjectEditRevision>(current.error);
    }
    if (current.value.revisionId !== expectedHeadRevisionId) {
      return applicationFailure<ProjectEditRevision>('REVISION_CONFLICT',
        'loadExpectedHead', 'error_revision_conflict', true, 'RETRY', operationId);
    }
    return ResultFactory.success<ProjectEditRevision>(current.value);
  }

  async commit(request: RevisionMutationRequest): Promise<AppResult<RevisionMutationResult>> {
    const project = await this.projects.get(request.projectId);
    if (!project.ok) {
      return ResultFactory.failure<RevisionMutationResult>(project.error);
    }
    const latest = await this.loadExpectedHead(request.projectId,
      request.expectedHeadRevisionId, request.operationId);
    if (!latest.ok) {
      return ResultFactory.failure<RevisionMutationResult>(latest.error);
    }
    if (request.draft.projectId !== request.projectId ||
      request.draft.sourceAssetId !== latest.value.sourceAssetId) {
      return applicationFailure<RevisionMutationResult>('INVALID_PROJECT',
        'commitRevisionMutation', 'error_invalid_project', false,
        'RETURN_TO_EDITOR', request.operationId);
    }

    const revisionId: string = this.ids.nextRevisionId();
    const committedAtMs: number = this.clock.nowMs();
    const unhashed = this.createCandidate(request.draft, latest.value,
      revisionId, committedAtMs, '');
    const encodedState: string = JSON.stringify(unhashed);
    const stateHash = await this.hashes.hashText(encodedState, 'hashRevisionMutation');
    if (!stateHash.ok) {
      return ResultFactory.failure<RevisionMutationResult>(stateHash.error);
    }
    const candidate = this.createCandidate(request.draft, latest.value,
      revisionId, committedAtMs, stateHash.value);
    const loadedAssets = await this.loadAssets(request.projectId, candidate);
    if (!loadedAssets.ok) {
      return ResultFactory.failure<RevisionMutationResult>(loadedAssets.error);
    }
    const validation = this.validator.validate(candidate, { assets: loadedAssets.value });
    if (!validation.ok) {
      return ResultFactory.failure<RevisionMutationResult>(validation.error);
    }

    const receipt: CommitReceipt = {
      operationId: request.operationId,
      commandKind: request.commandKind,
      projectId: request.projectId,
      beforeRevisionId: latest.value.revisionId,
      committedRevisionId: revisionId,
      affectedIds: request.affectedIds.slice(),
      committedAtMs: committedAtMs
    };
    const committed = await this.revisions.commit({
      projectId: request.projectId,
      expectedHeadRevisionId: latest.value.revisionId,
      candidate: candidate,
      receipt: receipt
    });
    if (!committed.ok) {
      return ResultFactory.failure<RevisionMutationResult>(committed.error);
    }
    const savedProject = await this.projects.save(this.withHead(
      project.value, candidate.revisionId, committedAtMs
    ));
    if (!savedProject.ok) {
      return ResultFactory.failure<RevisionMutationResult>(savedProject.error);
    }
    return ResultFactory.success<RevisionMutationResult>({
      revision: committed.value.revision,
      receipt: committed.value.receipt
    });
  }

  copyState(source: ProjectEditRevision,
    segments = source.segments,
    takes = source.takes,
    segmentDecisions = source.segmentDecisions,
    transitionDecisions = source.transitionDecisions): ProjectEditRevision {
    return {
      schemaVersion: source.schemaVersion,
      revisionId: source.revisionId,
      parentRevisionId: source.parentRevisionId,
      sequence: source.sequence,
      projectId: source.projectId,
      sourceAssetId: source.sourceAssetId,
      recognitionArtifactId: source.recognitionArtifactId,
      recognitionArtifactHash: source.recognitionArtifactHash,
      segments: segments.slice(),
      takes: takes.slice(),
      segmentDecisions: segmentDecisions.slice(),
      transitionDecisions: transitionDecisions.slice(),
      dspProfileVersion: source.dspProfileVersion,
      dspProfileSnapshot: source.dspProfileSnapshot,
      createdAtMs: source.createdAtMs,
      stateHash: source.stateHash
    };
  }

  private createCandidate(draft: ProjectEditRevision, current: ProjectEditRevision,
    revisionId: string, createdAtMs: number, stateHash: string): ProjectEditRevision {
    return {
      schemaVersion: draft.schemaVersion,
      revisionId: revisionId,
      parentRevisionId: current.revisionId,
      sequence: current.sequence + 1,
      projectId: draft.projectId,
      sourceAssetId: draft.sourceAssetId,
      recognitionArtifactId: draft.recognitionArtifactId,
      recognitionArtifactHash: draft.recognitionArtifactHash,
      segments: draft.segments.slice(),
      takes: draft.takes.slice(),
      segmentDecisions: draft.segmentDecisions.slice(),
      transitionDecisions: draft.transitionDecisions.slice(),
      dspProfileVersion: draft.dspProfileVersion,
      dspProfileSnapshot: draft.dspProfileSnapshot,
      createdAtMs: createdAtMs,
      stateHash: stateHash
    };
  }

  private async loadAssets(projectId: string,
    revision: ProjectEditRevision): Promise<AppResult<Array<AudioAsset>>> {
    const assetIds: Array<string> = [revision.sourceAssetId];
    for (let index = 0; index < revision.takes.length; index++) {
      const assetId = revision.takes[index].rawAssetId;
      if (assetIds.indexOf(assetId) < 0) {
        assetIds.push(assetId);
      }
    }
    const loadedAssets: Array<AudioAsset> = [];
    for (let index = 0; index < assetIds.length; index++) {
      const loaded = await this.assets.getAsset(projectId, assetIds[index]);
      if (!loaded.ok) {
        return ResultFactory.failure<Array<AudioAsset>>(loaded.error);
      }
      loadedAssets.push(loaded.value);
    }
    return ResultFactory.success<Array<AudioAsset>>(loadedAssets);
  }

  private withHead(project: AudioProject, headRevisionId: string,
    updatedAtMs: number): AudioProject {
    return {
      projectId: project.projectId,
      name: project.name,
      inputMode: project.inputMode,
      outline: project.outline,
      glossary: project.glossary.slice(),
      phase: 'EDITABLE',
      headRevisionId: headRevisionId,
      sourceAssetId: project.sourceAssetId,
      schemaVersion: project.schemaVersion,
      createdAtMs: project.createdAtMs,
      updatedAtMs: updatedAtMs
    };
  }
}
