import { common } from '@kit.AbilityKit';
import { AppResult } from '../common';
import {
  AudioProject,
  CommitReceipt,
  OperationProgress,
  ProjectEditRevision,
  RevisionValidator,
  RenderPlanCompiler,
  TranscriptSegmentService
} from '../domain';
import {
  CancelSourceCaptureUseCase,
  CreateManualSegmentUseCase,
  CreateProjectUseCase,
  DeleteReplacementTakeUseCase,
  DeleteSegmentUseCase,
  DeleteProjectUseCase,
  EditTranscriptUseCase,
  ExportTimelineUseCase,
  GetTimelineProjectionUseCase,
  ImportSourceAudioUseCase,
  ListProjectsUseCase,
  PauseSourceCaptureUseCase,
  PreviewTimelineUseCase,
  RecognizeSourceAudioUseCase,
  RecordInsertedSegmentUseCase,
  RecordReplacementTakeUseCase,
  RecoverProjectUseCase,
  ResumeSourceCaptureUseCase,
  RevisionMutationService,
  SelectTakeUseCase,
  SetSentenceGapUseCase,
  SourceAssetCommitService,
  StartSourceCaptureUseCase,
  StopSourceCaptureUseCase,
  SystemClock
} from '../application';
import {
  ExportRecord,
  OperationCheckpoint,
  ProjectRepository
} from '../application/port/PersistencePorts';
import {
  RecognitionObserver,
  TranscriptDraft
} from '../application/port/RecognitionPorts';
import { AudioAsset } from '../domain/model/ProjectModels';
import {
  DomainRenderManifestCompilerAdapter,
  HarmonyAudioCaptureAdapter,
  HarmonyAudioProbeAdapter,
  HarmonyAudioRenderAdapter,
  HarmonyPcmPlaybackAdapter,
  NativePcmNormalizer,
  NativePcmTimelineRenderer
} from '../infrastructure/huawei/audio';
import {
  HarmonyAudioPickerAdapter,
  HarmonyDocumentExportAdapter,
  HarmonyUriFileTransferAdapter
} from '../infrastructure/huawei/file';
import { HarmonyPermissionAdapter } from '../infrastructure/huawei/permission/HarmonyPermissionAdapter';
import {
  CoreSpeechTranscriptAdapter,
  RecognitionResultCommitAdapter
} from '../infrastructure/huawei/speech';
import {
  AppendOnlyRevisionStore,
  ArkJsonCodec,
  DomainCommitGuard,
  FileAssetCatalog,
  FileExportRecordStore,
  FileOperationCheckpointStore,
  FileProjectFileStore,
  FileProjectRepository,
  HarmonyPrivateFileSystem,
  ProjectPathResolver
} from '../infrastructure/persistence';
import {
  HarmonySha256HashAdapter,
  HarmonyUuidGenerator
} from '../infrastructure/runtime';
import { AudioPatchServices, ServiceRegistry } from './ServiceRegistry';

class SilentRecognitionObserver implements RecognitionObserver {
  onProgress(progress: OperationProgress): void {
  }

  onTranscriptDraft(draft: TranscriptDraft): void {
  }
}

export class AppContainer {
  readonly services: AudioPatchServices;
  readonly projects: ProjectRepository;

  private constructor(services: AudioPatchServices, projects: ProjectRepository) {
    this.services = services;
    this.projects = projects;
  }

  static create(context: common.UIAbilityContext): AppContainer {
    const fs = new HarmonyPrivateFileSystem();
    const paths = new ProjectPathResolver(context.filesDir);
    const ids = new HarmonyUuidGenerator();
    const clock = new SystemClock();
    const hashes = new HarmonySha256HashAdapter(paths);

    const projectFiles = new FileProjectFileStore(fs, paths);
    const projects = new FileProjectRepository(fs, paths,
      new ArkJsonCodec<AudioProject>('AudioProject'));
    const assets = new FileAssetCatalog(fs, paths,
      new ArkJsonCodec<AudioAsset>('AudioAsset'));
    const guard = new DomainCommitGuard(assets, new RevisionValidator());
    const revisions = new AppendOnlyRevisionStore(fs, paths,
      new ArkJsonCodec<ProjectEditRevision>('ProjectEditRevision'),
      new ArkJsonCodec<CommitReceipt>('CommitReceipt'), guard);
    const checkpoints = new FileOperationCheckpointStore(fs, paths,
      new ArkJsonCodec<OperationCheckpoint>('OperationCheckpoint'), hashes);
    const exportRecords = new FileExportRecordStore(fs, paths,
      new ArkJsonCodec<ExportRecord>('ExportRecord'));

    const permission = new HarmonyPermissionAdapter(context);
    const capture = new HarmonyAudioCaptureAdapter(permission, paths);
    const transfer = new HarmonyUriFileTransferAdapter(paths);
    const importer = new HarmonyAudioPickerAdapter(context, transfer);
    const publisher = new HarmonyDocumentExportAdapter(context, transfer);
    const probe = new HarmonyAudioProbeAdapter(paths);
    const pcmNormalizer = new NativePcmNormalizer(paths);
    const pcmTimeline = new NativePcmTimelineRenderer(assets, pcmNormalizer);
    const playback = new HarmonyPcmPlaybackAdapter(assets, pcmTimeline, paths);
    const renderer = new HarmonyAudioRenderAdapter(pcmTimeline, paths, hashes);
    const manifestCompiler = new DomainRenderManifestCompilerAdapter(assets,
      new RenderPlanCompiler());
    const recognition = new CoreSpeechTranscriptAdapter(pcmNormalizer);
    const recognitionCommitter = new RecognitionResultCommitAdapter(revisions, assets,
      projectFiles, ids, clock, hashes);
    const sourceCommit = new SourceAssetCommitService(projects, revisions, assets,
      ids, clock, hashes);
    const mutations = new RevisionMutationService(projects, revisions, assets,
      ids, clock, hashes, new RevisionValidator());

    const services: AudioPatchServices = {
      createProject: new CreateProjectUseCase(projects, projectFiles, ids, clock),
      deleteProject: new DeleteProjectUseCase(projects),
      listProjects: new ListProjectsUseCase(projects),
      startSourceCapture: new StartSourceCaptureUseCase(projects, projectFiles,
        checkpoints, capture, ids, clock, hashes),
      pauseSourceCapture: new PauseSourceCaptureUseCase(capture),
      resumeSourceCapture: new ResumeSourceCaptureUseCase(capture),
      stopSourceCapture: new StopSourceCaptureUseCase(projects, projectFiles,
        checkpoints, capture, probe, sourceCommit, ids, clock, hashes),
      cancelSourceCapture: new CancelSourceCaptureUseCase(projects, checkpoints,
        capture, clock),
      importSourceAudio: new ImportSourceAudioUseCase(projects, projectFiles,
        checkpoints, importer, probe, sourceCommit, ids, clock, hashes),
      recognizeSourceAudio: new RecognizeSourceAudioUseCase(projects, assets,
        recognition, recognitionCommitter, checkpoints, ids, clock, hashes,
        new SilentRecognitionObserver()),
      previewTimeline: new PreviewTimelineUseCase(revisions, manifestCompiler, playback),
      getTimelineProjection: new GetTimelineProjectionUseCase(manifestCompiler),
      exportTimeline: new ExportTimelineUseCase(revisions, manifestCompiler,
        projectFiles, renderer, publisher, exportRecords, checkpoints, ids,
        clock, hashes),
      recoverProject: new RecoverProjectUseCase(projects, revisions, checkpoints, assets, clock),
      recordReplacementTake: new RecordReplacementTakeUseCase(projectFiles, checkpoints,
        capture, probe, assets, mutations, ids, clock, hashes),
      recordInsertedSegment: new RecordInsertedSegmentUseCase(projectFiles, checkpoints,
        capture, probe, assets, mutations, ids, clock, hashes, recognition),
      deleteReplacementTake: new DeleteReplacementTakeUseCase(mutations),
      deleteSegment: new DeleteSegmentUseCase(mutations, assets),
      editTranscript: new EditTranscriptUseCase(mutations, new TranscriptSegmentService()),
      createManualSegment: new CreateManualSegmentUseCase(mutations, assets),
      selectTake: new SelectTakeUseCase(mutations),
      setSentenceGap: new SetSentenceGapUseCase(mutations)
    };
    return new AppContainer(services, projects);
  }

  install(): void {
    ServiceRegistry.install(this.services);
  }
}
