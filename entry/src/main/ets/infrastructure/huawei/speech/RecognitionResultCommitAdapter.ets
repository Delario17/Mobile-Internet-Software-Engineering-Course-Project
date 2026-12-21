import { AppResult, ResultFactory } from '../../../common';
import { AssetCatalogPort } from '../../../application/port/MediaPorts';
import {
  ProjectFileStore,
  RevisionStore
} from '../../../application/port/PersistencePorts';
import {
  RecognitionCommitRequest,
  RecognitionCommitResult,
  RecognitionResultCommitPort
} from '../../../application/port/RecognitionPorts';
import {
  ClockPort,
  ContentHashPort,
  IdGeneratorPort
} from '../../../application/port/RuntimePorts';
import { IdFactory } from '../../../domain/model/CoreTypes';
import {
  CommitReceipt,
  ProjectEditRevision,
  SegmentEditDecision,
  TransitionDecision
} from '../../../domain/model/EditModels';
import {
  RecognitionArtifact,
  SegmentationProfile,
  TranscriptSegment
} from '../../../domain/model/TranscriptModels';
import {
  TranscriptSegmentService,
  TranscriptSegmentationResult
} from '../../../domain/service';

const SEGMENTATION_PROFILE: SegmentationProfile = {
  version: 'segmentation-profile-1',
  pauseThresholdUs: 650000,
  minimumSegmentDurationUs: 600000,
  maximumSegmentDurationUs: 18000000
};

class SegmentIdFactory implements IdFactory {
  private readonly ids: IdGeneratorPort;

  constructor(ids: IdGeneratorPort) {
    this.ids = ids;
  }

  nextId(): string {
    return this.ids.nextArtifactId();
  }
}

/** Converts a real timed recognition result into the first editable revision. */
export class RecognitionResultCommitAdapter implements RecognitionResultCommitPort {
  private readonly revisions: RevisionStore;
  private readonly assets: AssetCatalogPort;
  private readonly files: ProjectFileStore;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;
  private readonly segments: TranscriptSegmentService;

  constructor(revisions: RevisionStore, assets: AssetCatalogPort,
    files: ProjectFileStore, ids: IdGeneratorPort, clock: ClockPort,
    hashes: ContentHashPort) {
    this.revisions = revisions;
    this.assets = assets;
    this.files = files;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
    this.segments = new TranscriptSegmentService();
  }

  async commit(request: RecognitionCommitRequest): Promise<AppResult<RecognitionCommitResult>> {
    const current = await this.revisions.readRevision(request.projectId,
      request.expectedHeadRevisionId);
    if (!current.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(current.error);
    }
    const source = await this.assets.getAsset(request.projectId, request.sourceAssetId);
    if (!source.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(source.error);
    }

    const createdAtMs: number = this.clock.nowMs();
    const artifactId: string = this.ids.nextArtifactId();
    const artifactPath: string = 'transcript/recognition-' + artifactId + '.json';
    const artifact: RecognitionArtifact = {
      artifactId: artifactId,
      provider: request.result.provider,
      modelId: request.result.modelId,
      modelVersion: request.result.modelVersion,
      locale: 'zh-CN',
      sourceContentHash: request.sourceContentHash,
      timestampCapability: request.result.timestampCapability,
      tokens: request.result.tokens.slice(),
      fullText: request.result.fullText,
      rawResultRelativePath: artifactPath,
      createdAtMs: createdAtMs
    };
    const artifactJson: string = JSON.stringify(artifact);
    const artifactHash = await this.hashes.hashText(artifactJson,
      'hashRecognitionArtifact');
    if (!artifactHash.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(artifactHash.error);
    }
    const written = await this.files.writePrivateText(request.projectId,
      artifactPath, artifactJson);
    if (!written.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(written.error);
    }

    const segmented = this.segments.segment(artifact, SEGMENTATION_PROFILE,
      new SegmentIdFactory(this.ids));
    if (!segmented.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(segmented.error);
    }
    const transitions = this.segments.createDefaultTransitions(segmented.value.segments,
      source.value, new SegmentIdFactory(this.ids));
    if (!transitions.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(transitions.error);
    }
    const decisions: Array<SegmentEditDecision> = this.sourceDecisions(
      segmented.value, current.value);
    const revisionId: string = this.ids.nextRevisionId();
    const unhashed: ProjectEditRevision = this.createRevision(current.value, revisionId,
      artifact, artifactHash.value, segmented.value.segments, decisions,
      transitions.value, createdAtMs, '');
    const stateHash = await this.hashes.hashText(JSON.stringify(unhashed),
      'hashRecognitionRevision');
    if (!stateHash.ok) {
      return ResultFactory.failure<RecognitionCommitResult>(stateHash.error);
    }
    const candidate: ProjectEditRevision = this.createRevision(current.value, revisionId,
      artifact, artifactHash.value, segmented.value.segments, decisions,
      transitions.value, createdAtMs, stateHash.value);
    const receipt: CommitReceipt = {
      operationId: request.operationId,
      commandKind: 'RECOGNIZE_SOURCE',
      projectId: request.projectId,
      beforeRevisionId: current.value.revisionId,
      committedRevisionId: revisionId,
      affectedIds: [artifactId],
      committedAtMs: createdAtMs
    };
    return this.revisions.commit({
      projectId: request.projectId,
      expectedHeadRevisionId: request.expectedHeadRevisionId,
      candidate: candidate,
      receipt: receipt
    });
  }

  private sourceDecisions(segmented: TranscriptSegmentationResult,
    current: ProjectEditRevision): Array<SegmentEditDecision> {
    const output: Array<SegmentEditDecision> = [];
    for (let index: number = 0; index < segmented.segments.length; index++) {
      const segment: TranscriptSegment = segmented.segments[index];
      output.push({
        segmentId: segment.segmentId,
        targetRangeRevision: segment.rangeRevision,
        selectionKind: 'SOURCE',
        gainDb: 0,
        fadeInUs: current.dspProfileSnapshot.defaultFadeInUs,
        fadeOutUs: current.dspProfileSnapshot.defaultFadeOutUs
      });
    }
    return output;
  }

  private createRevision(current: ProjectEditRevision, revisionId: string,
    artifact: RecognitionArtifact, artifactHash: string,
    segments: Array<TranscriptSegment>, decisions: Array<SegmentEditDecision>,
    transitions: Array<TransitionDecision>, createdAtMs: number,
    stateHash: string): ProjectEditRevision {
    return {
      schemaVersion: current.schemaVersion,
      revisionId: revisionId,
      parentRevisionId: current.revisionId,
      sequence: current.sequence + 1,
      projectId: current.projectId,
      sourceAssetId: current.sourceAssetId,
      recognitionArtifactId: artifact.artifactId,
      recognitionArtifactHash: artifactHash,
      segments: segments.slice(),
      takes: [],
      segmentDecisions: decisions,
      transitionDecisions: transitions,
      dspProfileVersion: current.dspProfileVersion,
      dspProfileSnapshot: current.dspProfileSnapshot,
      createdAtMs: createdAtMs,
      stateHash: stateHash
    };
  }
}
