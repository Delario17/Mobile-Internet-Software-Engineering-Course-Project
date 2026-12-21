import { AppResult, ResultFactory } from '../../common';
import { AudioAsset, AudioProject } from '../../domain/model/ProjectModels';
import {
  CommandKind,
  CommitReceipt,
  DspProfile,
  ProjectEditRevision
} from '../../domain/model/EditModels';
import { AssetCatalogPort } from '../port/MediaPorts';
import {
  ProjectRepository,
  RevisionStore
} from '../port/PersistencePorts';
import {
  ClockPort,
  ContentHashPort,
  IdGeneratorPort
} from '../port/RuntimePorts';

const DEFAULT_DSP_PROFILE: DspProfile = {
  version: 1,
  defaultFadeInUs: 10000,
  defaultFadeOutUs: 10000,
  maxFadeRatio: 0.5,
  loudnessAlgorithmVersion: 1,
  minimumGainDb: -24,
  maximumGainDb: 24
};

export interface SourceAssetCommitRequest {
  operationId: string;
  project: AudioProject;
  expectedHeadRevisionId?: string;
  asset: AudioAsset;
  commandKind: CommandKind;
}

export interface SourceAssetCommitResult {
  project: AudioProject;
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export class SourceAssetCommitService {
  private readonly projects: ProjectRepository;
  private readonly revisions: RevisionStore;
  private readonly assets: AssetCatalogPort;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;

  constructor(projects: ProjectRepository, revisions: RevisionStore,
    assets: AssetCatalogPort, ids: IdGeneratorPort, clock: ClockPort,
    hashes: ContentHashPort) {
    this.projects = projects;
    this.revisions = revisions;
    this.assets = assets;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
  }

  async commit(request: SourceAssetCommitRequest): Promise<AppResult<SourceAssetCommitResult>> {
    let sequence: number = 1;
    if (request.expectedHeadRevisionId !== undefined) {
      const current = await this.revisions.readRevision(request.project.projectId,
        request.expectedHeadRevisionId);
      if (!current.ok) {
        return ResultFactory.failure<SourceAssetCommitResult>(current.error);
      }
      sequence = current.value.sequence + 1;
    }

    const savedAsset = await this.assets.saveAsset(request.project.projectId, request.asset);
    if (!savedAsset.ok) {
      return ResultFactory.failure<SourceAssetCommitResult>(savedAsset.error);
    }

    const revisionId: string = this.ids.nextRevisionId();
    const createdAtMs: number = this.clock.nowMs();
    const stateSeed: string = request.project.projectId + '|' + revisionId + '|' +
      sequence.toString() + '|' + request.asset.assetId + '|' +
      request.asset.contentHash + '|DSP:' + DEFAULT_DSP_PROFILE.version.toString();
    const stateHash = await this.hashes.hashText(stateSeed, 'commitSourceAsset');
    if (!stateHash.ok) {
      return ResultFactory.failure<SourceAssetCommitResult>(stateHash.error);
    }

    const revision: ProjectEditRevision = {
      schemaVersion: 1,
      revisionId: revisionId,
      parentRevisionId: request.expectedHeadRevisionId,
      sequence: sequence,
      projectId: request.project.projectId,
      sourceAssetId: request.asset.assetId,
      segments: [],
      takes: [],
      segmentDecisions: [],
      transitionDecisions: [],
      dspProfileVersion: DEFAULT_DSP_PROFILE.version,
      dspProfileSnapshot: DEFAULT_DSP_PROFILE,
      createdAtMs: createdAtMs,
      stateHash: stateHash.value
    };
    const receipt: CommitReceipt = {
      operationId: request.operationId,
      commandKind: request.commandKind,
      projectId: request.project.projectId,
      beforeRevisionId: request.expectedHeadRevisionId,
      committedRevisionId: revisionId,
      affectedIds: [request.asset.assetId],
      committedAtMs: createdAtMs
    };
    const committed = await this.revisions.commit({
      projectId: request.project.projectId,
      expectedHeadRevisionId: request.expectedHeadRevisionId,
      candidate: revision,
      receipt: receipt
    });
    if (!committed.ok) {
      return ResultFactory.failure<SourceAssetCommitResult>(committed.error);
    }

    const updatedProject: AudioProject = {
      projectId: request.project.projectId,
      name: request.project.name,
      inputMode: request.project.inputMode,
      outline: request.project.outline,
      glossary: request.project.glossary,
      phase: 'SOURCE_READY',
      headRevisionId: revisionId,
      sourceAssetId: request.asset.assetId,
      schemaVersion: request.project.schemaVersion,
      createdAtMs: request.project.createdAtMs,
      updatedAtMs: createdAtMs
    };
    const savedProject = await this.projects.save(updatedProject);
    if (!savedProject.ok) {
      return ResultFactory.failure<SourceAssetCommitResult>(savedProject.error);
    }
    return ResultFactory.success<SourceAssetCommitResult>({
      project: savedProject.value,
      revision: committed.value.revision,
      receipt: committed.value.receipt
    });
  }
}
