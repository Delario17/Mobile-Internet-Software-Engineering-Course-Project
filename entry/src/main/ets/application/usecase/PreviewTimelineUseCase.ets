import { AppResult, ResultFactory } from '../../common';
import { ProjectEditRevision, SegmentEditDecision } from '../../domain/model/EditModels';
import {
  PreviewTimelineInput,
  PreviewTimelineOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { PreviewPort, PreviewRequest, RenderManifestCompilerPort } from '../port/MediaPorts';
import { RevisionStore } from '../port/PersistencePorts';
import { applicationFailure } from '../ApplicationError';

export class PreviewTimelineUseCase implements UseCase<PreviewTimelineInput,
  PreviewTimelineOutput> {
  private readonly revisions: RevisionStore;
  private readonly compiler: RenderManifestCompilerPort;
  private readonly preview: PreviewPort;

  constructor(revisions: RevisionStore, compiler: RenderManifestCompilerPort,
    preview: PreviewPort) {
    this.revisions = revisions;
    this.compiler = compiler;
    this.preview = preview;
  }

  async execute(input: PreviewTimelineInput): Promise<AppResult<PreviewTimelineOutput>> {
    if (input.request.kind === 'SOURCE_RANGE') {
      const opened = await this.preview.open(input.request);
      if (!opened.ok) {
        return ResultFactory.failure<PreviewTimelineOutput>(opened.error);
      }
      return ResultFactory.success<PreviewTimelineOutput>({ session: opened.value });
    }

    const revision = await this.revisions.readRevision(input.projectId,
      input.request.revisionId);
    if (!revision.ok) {
      return ResultFactory.failure<PreviewTimelineOutput>(revision.error);
    }
    const previewRevision = this.revisionForRequest(revision.value, input.request);
    if (!previewRevision.ok) {
      return ResultFactory.failure<PreviewTimelineOutput>(previewRevision.error);
    }
    const manifest = await this.compiler.compile(input.projectId, previewRevision.value, 'PREVIEW');
    if (!manifest.ok) {
      return ResultFactory.failure<PreviewTimelineOutput>(manifest.error);
    }
    const opened = await this.preview.open(input.request, manifest.value);
    if (!opened.ok) {
      return ResultFactory.failure<PreviewTimelineOutput>(opened.error);
    }
    return ResultFactory.success<PreviewTimelineOutput>({ session: opened.value });
  }

  private revisionForRequest(revision: ProjectEditRevision,
    request: PreviewRequest): AppResult<ProjectEditRevision> {
    if (request.kind !== 'AUDITION') {
      return ResultFactory.success<ProjectEditRevision>(revision);
    }
    let selectedTakeId: string | undefined = undefined;
    if (request.candidateKind === 'TAKE') {
      if (request.takeId === undefined) {
        return applicationFailure<ProjectEditRevision>('AUDITION_TAKE_REQUIRED',
          'prepareAudition', 'error_audition_take_required', false, 'NONE');
      }
      let found: boolean = false;
      for (let index: number = 0; index < revision.takes.length; index++) {
        if (revision.takes[index].takeId === request.takeId &&
          revision.takes[index].targetSegmentId === request.segmentId &&
          revision.takes[index].state !== 'UNAVAILABLE') {
          found = true;
          break;
        }
      }
      if (!found) {
        return applicationFailure<ProjectEditRevision>('AUDITION_TAKE_NOT_FOUND',
          'prepareAudition', 'error_audition_take_not_found', true, 'RETRY');
      }
      selectedTakeId = request.takeId;
    }
    const decisions: Array<SegmentEditDecision> = [];
    let targetFound: boolean = false;
    for (let index: number = 0; index < revision.segmentDecisions.length; index++) {
      const value: SegmentEditDecision = revision.segmentDecisions[index];
      if (value.segmentId === request.segmentId) {
        targetFound = true;
        decisions.push({
          segmentId: value.segmentId,
          targetRangeRevision: value.targetRangeRevision,
          selectionKind: request.candidateKind,
          selectedTakeId: selectedTakeId,
          gainDb: value.gainDb,
          fadeInUs: value.fadeInUs,
          fadeOutUs: value.fadeOutUs
        });
      } else {
        decisions.push(value);
      }
    }
    if (!targetFound) {
      return applicationFailure<ProjectEditRevision>('AUDITION_SEGMENT_NOT_FOUND',
        'prepareAudition', 'error_audition_segment_not_found', true, 'RETRY');
    }
    return ResultFactory.success<ProjectEditRevision>({
      schemaVersion: revision.schemaVersion,
      revisionId: revision.revisionId,
      parentRevisionId: revision.parentRevisionId,
      sequence: revision.sequence,
      projectId: revision.projectId,
      sourceAssetId: revision.sourceAssetId,
      recognitionArtifactId: revision.recognitionArtifactId,
      recognitionArtifactHash: revision.recognitionArtifactHash,
      segments: revision.segments,
      takes: revision.takes,
      segmentDecisions: decisions,
      transitionDecisions: revision.transitionDecisions,
      dspProfileVersion: revision.dspProfileVersion,
      dspProfileSnapshot: revision.dspProfileSnapshot,
      createdAtMs: revision.createdAtMs,
      stateHash: revision.stateHash
    });
  }
}
