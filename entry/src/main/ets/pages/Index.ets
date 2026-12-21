import { CapabilityNotice } from '../presentation/components/CapabilityNotice';
import { ServiceRegistry } from '../composition/ServiceRegistry';
import { AppRoute } from '../presentation/navigation/AppRoute';
import { ExportPage } from '../presentation/pages/ExportPage';
import { InsertSegmentPage } from '../presentation/pages/InsertSegmentPage';
import { PreviewPage } from '../presentation/pages/PreviewPage';
import { ProjectCreatePage } from '../presentation/pages/ProjectCreatePage';
import { ProjectListPage } from '../presentation/pages/ProjectListPage';
import { ProjectStoragePage } from '../presentation/pages/ProjectStoragePage';
import { RecognitionPage } from '../presentation/pages/RecognitionPage';
import { ReplacementTakePage } from '../presentation/pages/ReplacementTakePage';
import { SourceCapturePage } from '../presentation/pages/SourceCapturePage';
import { SourceImportPage } from '../presentation/pages/SourceImportPage';
import { TranscriptEditorPage } from '../presentation/pages/TranscriptEditorPage';
import {
  AudioPatchUiState,
  CaptureUiPhase,
  ExportUiPhase,
  InsertPlacement,
  SegmentItemUiModel,
  UiNoticeKind
} from '../presentation/state/AudioPatchUiState';
import { AudioPatchViewModel } from '../presentation/viewmodel/AudioPatchViewModel';

const EXIT_CONFIRM_INTERVAL_MS: number = 2000;

@Entry
@Component
struct Index {
  private readonly viewModel: AudioPatchViewModel = new AudioPatchViewModel();
  @State uiState: AudioPatchUiState = new AudioPatchUiState();
  private exitConfirmStartedAtMs: number = 0;

  aboutToAppear(): void {
    this.viewModel.onStateChanged((state: AudioPatchUiState): void => {
      this.update(state);
    });
    this.initialize();
  }

  private update(next: AudioPatchUiState): void {
    this.uiState = next;
  }

  private showUnavailable(): void {
    this.update(this.viewModel.showCapabilityNotConnected());
  }

  private async initialize(): Promise<void> {
    try {
      this.viewModel.connect(ServiceRegistry.resolve());
      this.update(await this.viewModel.loadProjects());
    } catch (error) {
      this.showUnavailable();
    }
  }

  private async continueProjectCreation(): Promise<void> {
    const inputMode = this.uiState.projectInputMode;
    const created = await this.viewModel.createProject(inputMode);
    this.update(created);
    if (created.noticeKind !== UiNoticeKind.NONE) {
      return;
    }
    if (inputMode === 'IMPORT' && created.route === AppRoute.SOURCE_IMPORT &&
      created.activeProjectId.length > 0) {
      await this.importSourceAudio();
    }
  }

  private async openProject(projectId: string): Promise<void> {
    this.update(await this.viewModel.openProject(projectId));
  }

  private async deleteProject(projectId: string): Promise<void> {
    this.update(await this.viewModel.deleteProject(projectId));
  }

  private async startCapture(): Promise<void> {
    this.update(await this.viewModel.startCapture());
  }

  private async pauseCapture(): Promise<void> {
    this.update(await this.viewModel.pauseCapture());
  }

  private async resumeCapture(): Promise<void> {
    this.update(await this.viewModel.resumeCapture());
  }

  private async stopCapture(): Promise<void> {
    const prepared = await this.viewModel.stopCapture();
    this.update(prepared);
    if (prepared.route === AppRoute.RECOGNITION &&
      prepared.noticeKind === UiNoticeKind.NONE) {
      this.update(await this.viewModel.recognizeSource());
    }
  }

  private async cancelCapture(): Promise<void> {
    this.update(await this.viewModel.cancelCapture());
  }

  private async importSourceAudio(): Promise<void> {
    const prepared = await this.viewModel.importSourceAudio();
    this.update(prepared);
    if (prepared.route === AppRoute.RECOGNITION &&
      prepared.noticeKind === UiNoticeKind.NONE) {
      this.update(await this.viewModel.recognizeSource());
    }
  }

  private async recognizeSource(): Promise<void> {
    this.update(await this.viewModel.recognizeSource());
  }

  private cancelRecognition(): void {
    this.update(this.viewModel.cancelRecognition());
  }

  private async updateSegmentText(segmentId: string, text: string): Promise<void> {
    this.update(await this.viewModel.updateSegmentText(segmentId, text));
  }

  private async undoSegmentText(segmentId: string): Promise<void> {
    this.update(await this.viewModel.undoSegmentText(segmentId));
  }

  private async deleteSegment(segmentId: string): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(await this.viewModel.deleteSegment(segmentId));
  }

  private async restoreSelectedSource(): Promise<void> {
    this.update(await this.viewModel.restoreSelectedSource());
  }

  private async startReplacementCapture(): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(await this.viewModel.startReplacementCapture());
  }

  private async stopReplacementCapture(): Promise<void> {
    this.update(await this.viewModel.stopReplacementCapture());
  }

  private async cancelReplacementCapture(): Promise<void> {
    this.update(await this.viewModel.cancelReplacementCapture());
  }

  private selectedSegmentText(): string {
    for (let index: number = 0; index < this.uiState.segments.length; index += 1) {
      const segment: SegmentItemUiModel = this.uiState.segments[index];
      if (segment.id === this.uiState.selectedSegmentId) {
        return segment.text;
      }
    }
    return '';
  }

  private async startInsertedSegmentCapture(): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(await this.viewModel.startInsertedSegmentCapture());
  }

  private async stopInsertedSegmentCapture(): Promise<void> {
    this.update(await this.viewModel.stopInsertedSegmentCapture());
  }

  private async cancelInsertedSegmentCapture(): Promise<void> {
    this.update(await this.viewModel.cancelInsertedSegmentCapture());
  }

  private async leaveInsertSegment(): Promise<void> {
    if (this.uiState.replacementCapturePhase !== CaptureUiPhase.IDLE) {
      this.update(await this.viewModel.cancelInsertedSegmentCapture());
    }
    this.update(this.viewModel.backTo(AppRoute.TRANSCRIPT_EDITOR));
  }

  private async adoptReplacementTake(takeId: string): Promise<void> {
    this.update(await this.viewModel.selectTake(this.uiState.selectedSegmentId, takeId));
  }

  private async deleteReplacementTake(takeId: string): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(await this.viewModel.deleteReplacementTake(takeId));
  }

  private async createManualSegment(startSeconds: number, endSeconds: number,
    text: string): Promise<void> {
    this.update(await this.viewModel.createManualSegment(startSeconds, endSeconds, text));
  }

  private async playOutput(): Promise<void> {
    this.update(await this.viewModel.playOutput());
  }

  private async playSource(): Promise<void> {
    this.update(await this.viewModel.playSource());
  }

  private async playSelectedContext(): Promise<void> {
    this.update(await this.viewModel.playSelectedContext());
  }

  private async playSelectedSegment(): Promise<void> {
    this.update(await this.viewModel.playSelectedSegment());
  }

  private async stopSegmentPlayback(): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
  }

  private async auditionTake(takeId: string): Promise<void> {
    this.update(await this.viewModel.auditionTake(takeId));
  }

  private async auditionTakeWithContext(takeId: string): Promise<void> {
    this.update(await this.viewModel.auditionTakeWithContext(takeId));
  }

  private async auditionSelectedSource(): Promise<void> {
    this.update(await this.viewModel.auditionSelectedSource());
  }

  private async leavePreview(): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(this.viewModel.backTo(AppRoute.TRANSCRIPT_EDITOR));
  }

  private async leaveReplacement(): Promise<void> {
    if (this.uiState.replacementCapturePhase !== CaptureUiPhase.IDLE) {
      this.update(await this.viewModel.cancelReplacementCapture());
    }
    this.update(await this.viewModel.stopPlayback());
    this.update(this.viewModel.backTo(AppRoute.TRANSCRIPT_EDITOR));
  }

  private async leaveTranscriptEditor(): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(this.viewModel.backTo(AppRoute.PROJECT_LIST));
  }

  private async leavePreviewForExport(): Promise<void> {
    this.update(await this.viewModel.stopPlayback());
    this.update(this.viewModel.navigate(AppRoute.EXPORT));
  }

  private async exportTimeline(): Promise<void> {
    const next: AudioPatchUiState = await this.viewModel.exportTimeline();
    this.update(next);
    if (next.exportPhase === ExportUiPhase.COMPLETED) {
      await this.showExportSuccessDialog();
    }
  }

  private async showExportSuccessDialog(): Promise<void> {
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.export_success_title'),
        message: $r('app.string.export_success_body'),
        buttons: [{
          text: $r('app.string.done'),
          color: $r('app.color.primary'),
          primary: true
        }]
      });
      if (result.index === 0) {
        this.update(await this.viewModel.stopPlayback());
        this.update(this.viewModel.backTo(AppRoute.PROJECT_LIST));
        this.update(await this.viewModel.loadProjects());
      }
    } catch (reason) {
    }
  }

  private handleBack(): void {
    this.exitConfirmStartedAtMs = 0;
    if (this.uiState.noticeKind !== UiNoticeKind.NONE) {
      this.update(this.viewModel.dismissNotice());
      return;
    }
    if (this.uiState.route === AppRoute.PROJECT_STORAGE ||
      this.uiState.route === AppRoute.PROJECT_CREATE) {
      this.update(this.viewModel.backTo(AppRoute.PROJECT_LIST));
    } else if (this.uiState.route === AppRoute.SOURCE_CAPTURE) {
      if (this.uiState.capturePhase === CaptureUiPhase.IDLE ||
        this.uiState.capturePhase === CaptureUiPhase.COUNTDOWN) {
        this.update(this.viewModel.cancelCaptureCountdown());
        this.update(this.viewModel.backTo(AppRoute.PROJECT_LIST));
      } else {
        this.cancelCapture();
      }
    } else if (this.uiState.route === AppRoute.SOURCE_IMPORT) {
      this.update(this.viewModel.backTo(AppRoute.PROJECT_CREATE));
    } else if (this.uiState.route === AppRoute.RECOGNITION) {
      this.cancelRecognition();
      this.update(this.viewModel.backTo(this.uiState.hasTimeline ?
        AppRoute.TRANSCRIPT_EDITOR : AppRoute.PROJECT_LIST));
    } else if (this.uiState.route === AppRoute.TRANSCRIPT_EDITOR) {
      this.leaveTranscriptEditor();
    } else if (this.uiState.route === AppRoute.REPLACEMENT_TAKE) {
      this.leaveReplacement();
    } else if (this.uiState.route === AppRoute.INSERT_SEGMENT) {
      this.leaveInsertSegment();
    } else if (this.uiState.route === AppRoute.PREVIEW) {
      this.leavePreview();
    } else if (this.uiState.route === AppRoute.EXPORT) {
      if (this.uiState.exportPhase === ExportUiPhase.RENDERING ||
        this.uiState.exportPhase === ExportUiPhase.CANCELLING) {
        this.update(this.viewModel.cancelExport());
      }
      this.update(this.viewModel.backTo(AppRoute.TRANSCRIPT_EDITOR));
    }
  }

  onBackPress(): boolean {
    if (this.uiState.route !== AppRoute.PROJECT_LIST ||
      this.uiState.noticeKind !== UiNoticeKind.NONE) {
      this.handleBack();
      return true;
    }
    const now: number = Date.now();
    if (now - this.exitConfirmStartedAtMs <= EXIT_CONFIRM_INTERVAL_MS) {
      this.exitConfirmStartedAtMs = 0;
      return false;
    }
    this.exitConfirmStartedAtMs = now;
    try {
      this.getUIContext().getPromptAction().showToast({
        message: $r('app.string.press_again_to_exit'),
        duration: EXIT_CONFIRM_INTERVAL_MS
      });
      return true;
    } catch (reason) {
      this.exitConfirmStartedAtMs = 0;
      return false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.uiState.route === AppRoute.PROJECT_LIST) {
        ProjectListPage({
          projects: this.uiState.projects,
          busy: this.uiState.operationBusy,
          onCreateProject: () => {
            this.update(this.viewModel.setProjectInputMode('CAPTURE'));
            this.update(this.viewModel.navigate(AppRoute.PROJECT_CREATE));
          },
          onOpenProject: (projectId: string) => {
            this.openProject(projectId);
          },
          onDeleteProject: (projectId: string) => {
            this.deleteProject(projectId);
          },
          onOpenStorage: () => {
            this.update(this.viewModel.navigate(AppRoute.PROJECT_STORAGE));
          }
        })
      } else if (this.uiState.route === AppRoute.PROJECT_STORAGE) {
        ProjectStoragePage({
          onBack: () => {
            this.handleBack();
          }
        })
      } else if (this.uiState.route === AppRoute.PROJECT_CREATE) {
        ProjectCreatePage({
          projectName: this.uiState.projectName,
          outlineText: this.uiState.outline,
          selectedInputMode: this.uiState.projectInputMode,
          busy: this.uiState.operationBusy,
          onBack: () => {
            this.handleBack();
          },
          onSelectCapture: () => {
            this.update(this.viewModel.setProjectInputMode('CAPTURE'));
          },
          onSelectImport: () => {
            this.update(this.viewModel.setProjectInputMode('IMPORT'));
          },
          onContinue: () => {
            this.continueProjectCreation();
          },
          onProjectNameChange: (value: string) => {
            this.update(this.viewModel.setProjectName(value));
          },
          onOutlineChange: (value: string) => {
            this.update(this.viewModel.setOutline(value));
          }
        })
      } else if (this.uiState.route === AppRoute.SOURCE_CAPTURE) {
        SourceCapturePage({
          phase: this.uiState.capturePhase,
          countdownValue: this.uiState.captureCountdown,
          durationText: this.uiState.captureDurationText,
          outlineText: this.uiState.outline,
          onBack: () => {
            this.handleBack();
          },
          onStart: () => {
            this.startCapture();
          },
          onPause: () => {
            this.pauseCapture();
          },
          onResume: () => {
            this.resumeCapture();
          },
          onFinish: () => {
            this.stopCapture();
          }
        })
      } else if (this.uiState.route === AppRoute.SOURCE_IMPORT) {
        SourceImportPage({
          onBack: () => {
            this.handleBack();
          },
          onChooseFile: () => {
            this.importSourceAudio();
          }
        })
      } else if (this.uiState.route === AppRoute.RECOGNITION) {
        RecognitionPage({
          phase: this.uiState.recognitionPhase,
          progressPercent: this.uiState.recognitionProgressPercent,
          recoveryIssueCount: this.uiState.recoveryIssueCount,
          errorCode: this.uiState.lastErrorCode,
          onBack: () => {
            this.handleBack();
          },
          onCancel: () => {
            this.cancelRecognition();
          },
          onRetry: () => {
            this.recognizeSource();
          }
        })
      } else if (this.uiState.route === AppRoute.TRANSCRIPT_EDITOR) {
        TranscriptEditorPage({
          segments: this.uiState.segments,
          selectedSegmentId: this.uiState.selectedSegmentId,
          selectedSegmentOrder: this.uiState.selectedSegmentOrder,
          playingSegmentId: this.uiState.playingSegmentId,
          recoveryIssueCount: this.uiState.recoveryIssueCount,
          onBack: () => {
            this.handleBack();
          },
          onSelectSegment: (segment) => {
            this.update(this.viewModel.selectSegment(segment));
          },
          onRetryRecognition: () => {
            this.recognizeSource();
          },
          onCreateManualSegment: (startSeconds: number, endSeconds: number, text: string) => {
            this.createManualSegment(startSeconds, endSeconds, text);
          },
          onSaveText: (segmentId: string, text: string) => {
            this.updateSegmentText(segmentId, text);
          },
          onPlaySelected: () => {
            this.playSelectedSegment();
          },
          onStopPlaying: () => {
            this.stopSegmentPlayback();
          },
          onUndoText: (segmentId: string) => {
            this.undoSegmentText(segmentId);
          },
          onDeleteSegment: (segmentId: string) => {
            this.deleteSegment(segmentId);
          },
          onInsertSegment: () => {
            this.update(this.viewModel.prepareInsertSegment());
          },
          onSetGap: async (leftId: string, rightId: string, tenths: number) => {
            this.update(await this.viewModel.setSentenceGap(leftId, rightId, tenths));
          },
          onRestoreSource: () => {
            this.restoreSelectedSource();
          },
          onRerecord: () => {
            this.update(this.viewModel.navigate(AppRoute.REPLACEMENT_TAKE));
          },
          onPreview: () => {
            this.update(this.viewModel.navigate(AppRoute.PREVIEW));
          },
          onExport: () => {
            this.update(this.viewModel.navigate(AppRoute.EXPORT));
          }
        })
      } else if (this.uiState.route === AppRoute.INSERT_SEGMENT) {
        InsertSegmentPage({
          selectedSegmentOrder: this.uiState.selectedSegmentOrder,
          selectedText: this.selectedSegmentText(),
          placement: this.uiState.insertionPlacement,
          phase: this.uiState.replacementCapturePhase,
          countdownValue: this.uiState.replacementCaptureCountdown,
          durationText: this.uiState.replacementCaptureDurationText,
          onBack: () => { this.handleBack(); },
          onPlacementChange: (value: InsertPlacement) => {
            this.update(this.viewModel.setInsertionPlacement(value));
          },
          onStart: () => { this.startInsertedSegmentCapture(); },
          onStop: () => { this.stopInsertedSegmentCapture(); },
          onCancel: () => { this.cancelInsertedSegmentCapture(); }
        })
      } else if (this.uiState.route === AppRoute.REPLACEMENT_TAKE) {
        ReplacementTakePage({
          segments: this.uiState.segments,
          candidates: this.uiState.replacementTakes,
          selectedSegmentId: this.uiState.selectedSegmentId,
          selectedSegmentOrder: this.uiState.selectedSegmentOrder,
          phase: this.uiState.replacementCapturePhase,
          countdownValue: this.uiState.replacementCaptureCountdown,
          durationText: this.uiState.replacementCaptureDurationText,
          onBack: () => {
            this.handleBack();
          },
          onListenPrevious: () => {
            this.playSelectedContext();
          },
          onStart: () => {
            this.startReplacementCapture();
          },
          onStop: () => {
            this.stopReplacementCapture();
          },
          onAdopt: (takeId: string) => {
            this.adoptReplacementTake(takeId);
          },
          onAudition: (takeId: string) => {
            this.auditionTake(takeId);
          },
          onAuditionContext: (takeId: string) => {
            this.auditionTakeWithContext(takeId);
          },
          onAuditionSource: () => {
            this.auditionSelectedSource();
          },
          onDelete: (takeId: string) => {
            this.deleteReplacementTake(takeId);
          },
          onCancelCapture: () => {
            this.cancelReplacementCapture();
          },
          onRestoreSource: () => {
            this.restoreSelectedSource();
          }
        })
      } else if (this.uiState.route === AppRoute.PREVIEW) {
        PreviewPage({
          playbackPhase: this.uiState.playbackPhase,
          segments: this.uiState.segments,
          playingSegmentId: this.uiState.playingSegmentId,
          onBack: () => {
            this.handleBack();
          },
          onPlayFilm: () => {
            this.playOutput();
          },
          onCompareSource: () => {
            this.playSource();
          },
          onExport: () => {
            this.leavePreviewForExport();
          }
        })
      } else {
        ExportPage({
          hasTimeline: this.uiState.hasTimeline,
          fileName: this.uiState.exportFileName,
          exportPhase: this.uiState.exportPhase,
          progressPercent: this.uiState.exportProgressPercent,
          exportedTargetUri: this.uiState.exportedTargetUri,
          onBack: () => {
            this.handleBack();
          },
          onFileNameChange: (value: string) => {
            this.update(this.viewModel.setExportFileName(value));
          },
          onExport: () => {
            this.exportTimeline();
          },
          onCancelExport: () => {
            this.update(this.viewModel.cancelExport());
          }
        })
      }

      if (this.uiState.noticeKind !== UiNoticeKind.NONE) {
        CapabilityNotice({
          kind: this.uiState.noticeKind,
          errorCode: this.uiState.lastErrorCode,
          onClose: () => {
            this.update(this.viewModel.dismissNotice());
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
