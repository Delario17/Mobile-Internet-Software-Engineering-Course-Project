import { AppResult, ResultFactory } from '../../common';
import { CancellationToken, OperationProgress } from '../../domain/model/CoreTypes';
import { AudioProject } from '../../domain/model/ProjectModels';
import {
  RecognizeSourceInput,
  RecognizeSourceOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { AssetCatalogPort } from '../port/MediaPorts';
import {
  OperationCheckpoint,
  OperationCheckpointStore,
  ProjectRepository
} from '../port/PersistencePorts';
import {
  RecognitionObserver,
  RecognitionResultCommitPort,
  SpeechRecognitionPort,
  TranscriptDraft
} from '../port/RecognitionPorts';
import { ClockPort, ContentHashPort, IdGeneratorPort } from '../port/RuntimePorts';
import { NeverCancelledToken } from '../cancellation/NeverCancelledToken';

class InputProgressRecognitionObserver implements RecognitionObserver {
  private readonly fallback: RecognitionObserver;
  private readonly callback?: (stage: string, completedUnits: number,
    totalUnits?: number) => void;

  constructor(fallback: RecognitionObserver,
    callback?: (stage: string, completedUnits: number, totalUnits?: number) => void) {
    this.fallback = fallback;
    this.callback = callback;
  }

  onProgress(progress: OperationProgress): void {
    this.fallback.onProgress(progress);
    if (this.callback !== undefined) {
      this.callback(progress.stage, progress.completedUnits, progress.totalUnits);
    }
  }

  onTranscriptDraft(draft: TranscriptDraft): void {
    if (this.fallback.onTranscriptDraft !== undefined) {
      this.fallback.onTranscriptDraft(draft);
    }
  }
}

export class RecognizeSourceAudioUseCase implements UseCase<RecognizeSourceInput,
  RecognizeSourceOutput> {
  private readonly projects: ProjectRepository;
  private readonly assets: AssetCatalogPort;
  private readonly recognition: SpeechRecognitionPort;
  private readonly committer: RecognitionResultCommitPort;
  private readonly checkpoints: OperationCheckpointStore;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;
  private readonly hashes: ContentHashPort;
  private readonly progressObserver: RecognitionObserver;

  constructor(projects: ProjectRepository, assets: AssetCatalogPort,
    recognition: SpeechRecognitionPort, committer: RecognitionResultCommitPort,
    checkpoints: OperationCheckpointStore, ids: IdGeneratorPort,
    clock: ClockPort, hashes: ContentHashPort,
    progressObserver: RecognitionObserver) {
    this.projects = projects;
    this.assets = assets;
    this.recognition = recognition;
    this.committer = committer;
    this.checkpoints = checkpoints;
    this.ids = ids;
    this.clock = clock;
    this.hashes = hashes;
    this.progressObserver = progressObserver;
  }

  async execute(input: RecognizeSourceInput,
    cancellation?: CancellationToken): Promise<AppResult<RecognizeSourceOutput>> {
    const operationId: string = this.ids.nextOperationId();
    const project = await this.projects.get(input.projectId);
    if (!project.ok) {
      return ResultFactory.failure<RecognizeSourceOutput>(project.error);
    }
    const asset = await this.assets.getAsset(input.projectId, input.sourceAssetId);
    if (!asset.ok) {
      return ResultFactory.failure<RecognizeSourceOutput>(asset.error);
    }
    const checkpoint = await this.startCheckpoint(input, operationId,
      asset.value.contentHash);
    if (!checkpoint.ok) {
      return ResultFactory.failure<RecognizeSourceOutput>(checkpoint.error);
    }
    const recognizing: AudioProject = this.withPhase(project.value, 'RECOGNIZING');
    const saved = await this.projects.save(recognizing);
    if (!saved.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<RecognizeSourceOutput>(saved.error);
    }
    const token: CancellationToken = cancellation === undefined ?
      new NeverCancelledToken() : cancellation;
    const observer = new InputProgressRecognitionObserver(this.progressObserver,
      input.onProgress);
    const result = await this.recognition.recognize({
      operationId: operationId,
      projectId: input.projectId,
      sourceContentHash: asset.value.contentHash,
      sourceAsset: asset.value,
      pcmInput: {
        projectId: input.projectId,
        assetId: asset.value.assetId,
        privateRelativePath: asset.value.privateRelativePath,
        sourceContentHash: asset.value.contentHash,
        sampleRateHz: asset.value.sampleRateHz,
        channelCount: asset.value.channelCount,
        sampleFormat: 'S16LE'
      },
      locale: input.locale,
      glossary: input.glossary
    }, observer, token);
    if (!result.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      await this.projects.save(this.withPhase(project.value, 'SOURCE_READY'));
      return ResultFactory.failure<RecognizeSourceOutput>(result.error);
    }
    observer.onProgress({
      operationId: operationId,
      stage: 'SEGMENT_RESULT',
      completedUnits: 0,
      totalUnits: 1,
      messageKey: 'recognition_saving_result'
    });
    const committed = await this.committer.commit({
      operationId: operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      sourceAssetId: input.sourceAssetId,
      sourceContentHash: asset.value.contentHash,
      result: result.value
    });
    if (!committed.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<RecognizeSourceOutput>(committed.error);
    }
    observer.onProgress({
      operationId: operationId,
      stage: 'SAVE_RESULT',
      completedUnits: 0,
      totalUnits: 1,
      messageKey: 'recognition_saving_result'
    });
    const editable: AudioProject = this.withPhase(project.value, 'EDITABLE',
      committed.value.revision.revisionId);
    const savedEditable = await this.projects.save(editable);
    if (!savedEditable.ok) {
      await this.checkpoints.markPhase(input.projectId, operationId, 'FAILED', this.clock.nowMs());
      return ResultFactory.failure<RecognizeSourceOutput>(savedEditable.error);
    }
    await this.checkpoints.markPhase(input.projectId, operationId, 'COMMITTED', this.clock.nowMs());
    observer.onProgress({
      operationId: operationId,
      stage: 'SAVE_RESULT',
      completedUnits: 1,
      totalUnits: 1,
      messageKey: 'recognition_result_saved'
    });
    return ResultFactory.success<RecognizeSourceOutput>({
      operationId: operationId,
      committedRevisionId: committed.value.revision.revisionId,
      segmentCount: committed.value.revision.segments.length,
      receipt: committed.value.receipt
    });
  }

  private async startCheckpoint(input: RecognizeSourceInput, operationId: string,
    sourceHash: string): Promise<AppResult<OperationCheckpoint>> {
    const hash = await this.hashes.hashText(input.projectId + '|' + operationId + '|' +
      input.expectedHeadRevisionId + '|' + sourceHash, 'createRecognitionCheckpoint');
    if (!hash.ok) {
      return ResultFactory.failure<OperationCheckpoint>(hash.error);
    }
    return this.checkpoints.save({
      operationId: operationId,
      projectId: input.projectId,
      operation: 'RECOGNIZE',
      phase: 'STARTED',
      startedRevisionId: input.expectedHeadRevisionId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      sourceContentHash: sourceHash,
      processedFrame: 0,
      updatedAtMs: this.clock.nowMs(),
      checkpointHash: hash.value
    });
  }

  private withPhase(project: AudioProject, phase: 'RECOGNIZING' | 'SOURCE_READY' | 'EDITABLE',
    headRevisionId?: string): AudioProject {
    return {
      projectId: project.projectId, name: project.name, inputMode: project.inputMode,
      outline: project.outline, glossary: project.glossary, phase: phase,
      headRevisionId: headRevisionId === undefined ? project.headRevisionId : headRevisionId,
      sourceAssetId: project.sourceAssetId, schemaVersion: project.schemaVersion,
      createdAtMs: project.createdAtMs, updatedAtMs: this.clock.nowMs()
    };
  }
}
