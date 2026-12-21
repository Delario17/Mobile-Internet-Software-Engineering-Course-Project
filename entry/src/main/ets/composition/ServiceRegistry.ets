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
  RecoverProjectUseCase,
  RecordInsertedSegmentUseCase,
  RecordReplacementTakeUseCase,
  ResumeSourceCaptureUseCase,
  SelectTakeUseCase,
  SetSentenceGapUseCase,
  StartSourceCaptureUseCase,
  StopSourceCaptureUseCase
} from '../application';

export interface AudioPatchServices {
  createProject: CreateProjectUseCase;
  deleteProject: DeleteProjectUseCase;
  listProjects: ListProjectsUseCase;
  startSourceCapture: StartSourceCaptureUseCase;
  pauseSourceCapture: PauseSourceCaptureUseCase;
  resumeSourceCapture: ResumeSourceCaptureUseCase;
  stopSourceCapture: StopSourceCaptureUseCase;
  cancelSourceCapture: CancelSourceCaptureUseCase;
  createManualSegment: CreateManualSegmentUseCase;
  importSourceAudio: ImportSourceAudioUseCase;
  recognizeSourceAudio: RecognizeSourceAudioUseCase;
  previewTimeline: PreviewTimelineUseCase;
  getTimelineProjection: GetTimelineProjectionUseCase;
  exportTimeline: ExportTimelineUseCase;
  recoverProject: RecoverProjectUseCase;
  recordReplacementTake: RecordReplacementTakeUseCase;
  recordInsertedSegment: RecordInsertedSegmentUseCase;
  deleteReplacementTake: DeleteReplacementTakeUseCase;
  deleteSegment: DeleteSegmentUseCase;
  editTranscript: EditTranscriptUseCase;
  selectTake: SelectTakeUseCase;
  setSentenceGap: SetSentenceGapUseCase;
}

export class ServiceRegistry {
  private static services?: AudioPatchServices;

  static install(services: AudioPatchServices): void {
    ServiceRegistry.services = services;
  }

  static resolve(): AudioPatchServices {
    if (ServiceRegistry.services === undefined) {
      throw new Error('AudioPatch services have not been installed');
    }
    return ServiceRegistry.services;
  }

  static clear(): void {
    ServiceRegistry.services = undefined;
  }
}
