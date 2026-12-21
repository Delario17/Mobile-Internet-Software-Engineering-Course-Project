import { AppError } from '../../common';
import { AudioPatchServices } from '../../composition/ServiceRegistry';
import { ProjectSummary } from '../../application/port/PersistencePorts';
import { TimelineSegmentProjection } from '../../application/dto/UseCaseContracts';
import { PlaybackSession, PreviewRequest } from '../../application/port/MediaPorts';
import { OperationCancellationToken } from '../../application/cancellation/OperationCancellationToken';
import { ProjectEditRevision } from '../../domain/model/EditModels';
import { ProjectInputMode } from '../../domain/model/ProjectModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { AppRoute } from '../navigation/AppRoute';
import {
  AudioPatchUiState,
  CaptureUiPhase,
  ExportUiPhase,
  PlaybackUiPhase,
  ProjectSummaryUiModel,
  RecognitionUiPhase,
  ReplacementTakeUiModel,
  SegmentItemUiModel,
  InsertPlacement,
  UiNoticeKind
} from '../state/AudioPatchUiState';

/** 展示层只投影 application 结果，不构造识别成功或示例句段。 */
export class AudioPatchViewModel {
  private state: AudioPatchUiState = new AudioPatchUiState();
  private services?: AudioPatchServices;
  private latestRevision?: ProjectEditRevision;
  private operationSequence: number = 0;
  private recognitionCancellation?: OperationCancellationToken;
  private exportCancellation?: OperationCancellationToken;
  private playbackSession?: PlaybackSession;
  private timelineSegments: Array<TimelineSegmentProjection> = [];
  private timelineSampleRateHz: number = 0;
  private playingFullOutput: boolean = false;
  private stateListener?: (state: AudioPatchUiState) => void;
  private captureElapsedMs: number = 0;
  private captureActiveStartedAtMs: number = 0;
  private captureTimer?: number;
  private captureCountdownTimer?: number;
  private replacementCaptureStartedAtMs: number = 0;
  private replacementCaptureTimer?: number;
  private replacementCaptureCountdownTimer?: number;

  connect(services: AudioPatchServices): void {
    this.services = services;
  }

  onStateChanged(listener: (state: AudioPatchUiState) => void): void {
    this.stateListener = listener;
  }

  current(): AudioPatchUiState {
    return this.state.clone();
  }

  navigate(route: AppRoute): AudioPatchUiState {
    this.clearCountdownWhenLeavingCapture(route);
    this.state.previousRoute = this.state.route;
    this.state.route = route;
    this.state.noticeKind = UiNoticeKind.NONE;
    return this.current();
  }

  backTo(route: AppRoute): AudioPatchUiState {
    this.clearCountdownWhenLeavingCapture(route);
    this.state.route = route;
    this.state.noticeKind = UiNoticeKind.NONE;
    return this.current();
  }

  setProjectName(value: string): AudioPatchUiState {
    this.state.projectName = value;
    return this.current();
  }

  setOutline(value: string): AudioPatchUiState {
    this.state.outline = value;
    return this.current();
  }

  setScript(value: string): AudioPatchUiState {
    this.state.script = value;
    return this.current();
  }

  setTerms(value: string): AudioPatchUiState {
    this.state.terms = value;
    return this.current();
  }

  setProjectInputMode(value: ProjectInputMode): AudioPatchUiState {
    this.state.projectInputMode = value;
    return this.current();
  }

  setExportFileName(value: string): AudioPatchUiState {
    this.state.exportFileName = value;
    return this.current();
  }

  prepareInsertSegment(): AudioPatchUiState {
    this.resetReplacementCapture();
    this.state.insertionPlacement = 'AFTER';
    return this.navigate(AppRoute.INSERT_SEGMENT);
  }

  setInsertionPlacement(value: InsertPlacement): AudioPatchUiState {
    if (this.state.replacementCapturePhase === CaptureUiPhase.IDLE) {
      this.state.insertionPlacement = value;
    }
    return this.current();
  }

  private publish(): void {
    if (this.stateListener !== undefined) {
      this.stateListener(this.current());
    }
  }

  selectSegment(segment: SegmentItemUiModel): AudioPatchUiState {
    this.state.selectedSegmentId = segment.id;
    this.state.selectedSegmentOrder = segment.order;
    return this.current();
  }

  showCapabilityNotConnected(): AudioPatchUiState {
    this.state.noticeKind = UiNoticeKind.CAPABILITY_NOT_CONNECTED;
    return this.current();
  }

  dismissNotice(): AudioPatchUiState {
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    return this.current();
  }

  async loadProjects(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    this.state.operationBusy = true;
    const result = await services.listProjects.execute({});
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    this.state.projects = this.projectSummaries(result.value.projects);
    return this.current();
  }

  async deleteProject(projectId: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    this.publish();
    try {
      const result = await services.deleteProject.execute({ projectId: projectId });
      if (!result.ok) {
        return this.fail(result.error);
      }
      const remaining: ProjectSummaryUiModel[] = [];
      for (let index: number = 0; index < this.state.projects.length; index += 1) {
        if (this.state.projects[index].id !== projectId) {
          remaining.push(this.state.projects[index]);
        }
      }
      this.state.projects = remaining;
      if (this.state.activeProjectId === projectId) {
        this.state.activeProjectId = '';
        this.state.activeProjectName = '';
        this.state.activeHeadRevisionId = '';
        this.state.activeSourceAssetId = '';
        this.state.activeOperationId = '';
        this.state.activeCaptureSessionId = '';
        this.state.selectedSegmentId = '';
        this.state.selectedSegmentOrder = 0;
        this.state.segments = [];
        this.state.replacementTakes = [];
        this.latestRevision = undefined;
      }
    } catch (reason) {
      return this.failByCode('PROJECT_DELETE_FAILED');
    } finally {
      this.state.operationBusy = false;
    }
    return this.current();
  }

  async createProject(inputMode: ProjectInputMode): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    this.publish();
    try {
      const result = await services.createProject.execute({
        name: this.state.projectName,
        localizedDefaultName: 'AudioPatch',
        inputMode: inputMode,
        outline: this.state.outline,
        glossary: this.parseGlossary(this.state.terms)
      });
      if (!result.ok) {
        this.fail(result.error);
      } else {
        this.state.activeProjectId = result.value.project.projectId;
        this.state.activeProjectName = result.value.project.name;
        this.state.activeHeadRevisionId = result.value.project.headRevisionId ?? '';
        this.state.activeSourceAssetId = result.value.project.sourceAssetId ?? '';
        this.state.sourceDurationUs = 0;
        this.state.sourceNativeFrameCount = 0;
        this.state.exportFileName = result.value.project.name;
        this.state.recoveryIssueCount = 0;
        this.resetCaptureCountdown();
        this.resetCaptureTimer();
        this.state.capturePhase = CaptureUiPhase.IDLE;
        this.resetReplacementCapture();
        this.latestRevision = undefined;
        this.state.replacementTakes = [];
        this.setSegmentsFromProjection([], false);
        this.state.recognitionPhase = RecognitionUiPhase.IDLE;
        this.state.recognitionProgressPercent = 0;
        this.state.exportPhase = ExportUiPhase.IDLE;
        this.state.exportProgressPercent = 0;
        this.state.exportedTargetUri = '';
        this.state.playbackPhase = PlaybackUiPhase.IDLE;
        this.state.route = inputMode === 'CAPTURE' ?
          AppRoute.SOURCE_CAPTURE : AppRoute.SOURCE_IMPORT;
        await this.refreshProjectsWithoutFailureNotice();
      }
    } catch (reason) {
      this.failByCode('PROJECT_CREATE_FAILED');
    } finally {
      this.state.operationBusy = false;
    }
    return this.current();
  }

  async openProject(projectId: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    this.state.operationBusy = true;
    const result = await services.recoverProject.execute({ projectId: projectId });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    const project = result.value.project;
    this.state.activeProjectId = project.projectId;
    this.state.activeProjectName = project.name;
    this.state.activeHeadRevisionId = project.headRevisionId ?? '';
    this.state.activeSourceAssetId = project.sourceAssetId ?? '';
    this.state.exportFileName = project.name;
    this.state.recoveryIssueCount = result.value.issues.length;
    if (result.value.sourceAsset !== undefined) {
      this.state.sourceDurationUs = result.value.sourceAsset.durationUs;
      this.state.sourceNativeFrameCount = result.value.sourceAsset.nativeFrameCount;
    } else {
      this.state.sourceDurationUs = 0;
      this.state.sourceNativeFrameCount = 0;
    }
    this.resetReplacementCapture();
    this.state.recognitionProgressPercent = 0;
    this.state.exportPhase = ExportUiPhase.IDLE;
    this.state.exportProgressPercent = 0;
    this.state.exportedTargetUri = '';
    this.state.playbackPhase = PlaybackUiPhase.IDLE;
    this.state.playbackPositionFrame = 0;
    this.state.outline = project.outline ?? '';
    this.state.terms = project.glossary.join(',');
    if (result.value.revision !== undefined) {
      await this.applyRevision(result.value.revision);
    } else {
      this.latestRevision = undefined;
      this.state.replacementTakes = [];
      this.setSegmentsFromProjection([], false);
    }
    if (project.phase === 'EDITABLE') {
      this.state.recognitionPhase = RecognitionUiPhase.IDLE;
      this.state.route = AppRoute.TRANSCRIPT_EDITOR;
    } else if (project.phase === 'SOURCE_READY' || project.phase === 'RECOGNIZING' ||
      (project.phase === 'RECOVERY_REQUIRED' && project.sourceAssetId !== undefined)) {
      this.state.recognitionPhase = RecognitionUiPhase.IDLE;
      this.state.route = AppRoute.RECOGNITION;
    } else if (project.inputMode === 'IMPORT') {
      this.state.route = AppRoute.SOURCE_IMPORT;
    } else {
      this.state.route = AppRoute.SOURCE_CAPTURE;
    }
    return this.current();
  }

  async startCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.state.activeProjectId.length === 0) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    if (this.state.operationBusy || this.state.capturePhase !== CaptureUiPhase.IDLE) {
      return this.current();
    }
    this.stopCaptureCountdownTimer();
    this.state.captureCountdown = 3;
    this.state.capturePhase = CaptureUiPhase.COUNTDOWN;
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    this.captureCountdownTimer = setInterval((): void => {
      this.advanceCaptureCountdown();
    }, 1000);
    return this.current();
  }

  cancelCaptureCountdown(): AudioPatchUiState {
    if (this.state.capturePhase === CaptureUiPhase.COUNTDOWN) {
      this.resetCaptureCountdown();
      this.state.capturePhase = CaptureUiPhase.IDLE;
    }
    return this.current();
  }

  private async startCaptureAfterCountdown(): Promise<void> {
    const services = this.services;
    if (services === undefined || this.state.activeProjectId.length === 0 ||
      this.state.capturePhase !== CaptureUiPhase.COUNTDOWN) {
      this.resetCaptureCountdown();
      this.state.capturePhase = CaptureUiPhase.IDLE;
      this.publish();
      return;
    }
    this.state.operationBusy = true;
    this.state.captureCountdown = 0;
    this.state.capturePhase = CaptureUiPhase.STARTING;
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    this.publish();
    try {
      const result = await services.startSourceCapture.execute({
        projectId: this.state.activeProjectId,
        expectedHeadRevisionId: this.optionalHeadRevisionId(),
        sampleRateHz: 48000,
        channelCount: 1
      });
      if (!result.ok) {
        this.state.capturePhase = CaptureUiPhase.IDLE;
        this.fail(result.error);
      } else {
        this.state.activeOperationId = result.value.operationId;
        this.state.activeCaptureSessionId = result.value.sessionId;
        this.state.capturePhase = CaptureUiPhase.RECORDING;
        this.captureElapsedMs = 0;
        this.startCaptureTimer();
      }
    } catch (reason) {
      this.state.capturePhase = CaptureUiPhase.IDLE;
      this.failByCode('AUDIO_CAPTURE_FAILED');
    } finally {
      this.state.operationBusy = false;
      this.publish();
    }
  }

  async pauseCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || !this.hasCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    const result = await services.pauseSourceCapture.execute({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeOperationId,
      sessionId: this.state.activeCaptureSessionId
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    this.state.capturePhase = CaptureUiPhase.PAUSED;
    this.pauseCaptureTimer();
    return this.current();
  }

  async resumeCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || !this.hasCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    const result = await services.resumeSourceCapture.execute({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeOperationId,
      sessionId: this.state.activeCaptureSessionId
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    this.state.capturePhase = CaptureUiPhase.RECORDING;
    this.startCaptureTimer();
    return this.current();
  }

  async stopCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || !this.hasCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    const result = await services.stopSourceCapture.execute({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeOperationId,
      sessionId: this.state.activeCaptureSessionId,
      expectedHeadRevisionId: this.optionalHeadRevisionId()
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    this.state.activeHeadRevisionId = result.value.revision.revisionId;
    this.state.activeSourceAssetId = result.value.sourceAsset.assetId;
    this.state.sourceDurationUs = result.value.sourceAsset.durationUs;
    this.state.sourceNativeFrameCount = result.value.sourceAsset.nativeFrameCount;
    await this.applyRevision(result.value.revision);
    this.state.activeOperationId = '';
    this.state.activeCaptureSessionId = '';
    this.state.capturePhase = CaptureUiPhase.IDLE;
    this.resetCaptureTimer();
    this.state.recognitionPhase = RecognitionUiPhase.READING;
    this.state.route = AppRoute.RECOGNITION;
    await this.refreshProjectsWithoutFailureNotice();
    return this.current();
  }

  async cancelCapture(): Promise<AudioPatchUiState> {
    if (this.state.capturePhase === CaptureUiPhase.COUNTDOWN) {
      return this.cancelCaptureCountdown();
    }
    const services = this.services;
    if (services === undefined || !this.hasCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    this.state.operationBusy = true;
    this.publish();
    const result = await services.cancelSourceCapture.execute({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeOperationId,
      sessionId: this.state.activeCaptureSessionId
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    this.state.activeOperationId = '';
    this.state.activeCaptureSessionId = '';
    this.state.capturePhase = CaptureUiPhase.IDLE;
    this.resetCaptureTimer();
    this.state.route = AppRoute.PROJECT_LIST;
    await this.refreshProjectsWithoutFailureNotice();
    return this.current();
  }

  async importSourceAudio(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.state.activeProjectId.length === 0) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    const result = await services.importSourceAudio.execute({
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.optionalHeadRevisionId()
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    this.state.activeHeadRevisionId = result.value.revision.revisionId;
    this.state.activeSourceAssetId = result.value.sourceAsset.assetId;
    this.state.sourceDurationUs = result.value.sourceAsset.durationUs;
    this.state.sourceNativeFrameCount = result.value.sourceAsset.nativeFrameCount;
    await this.applyRevision(result.value.revision);
    this.state.recognitionPhase = RecognitionUiPhase.READING;
    this.state.route = AppRoute.RECOGNITION;
    await this.refreshProjectsWithoutFailureNotice();
    return this.current();
  }

  async recognizeSource(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.state.activeProjectId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0 || this.state.activeSourceAssetId.length === 0) {
      return this.failByCode('RECOGNITION_INPUT_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    const cancellation = new OperationCancellationToken();
    this.recognitionCancellation = cancellation;
    this.state.operationBusy = true;
    this.state.recognitionPhase = RecognitionUiPhase.READING;
    this.state.recognitionProgressPercent = 0;
    this.state.noticeKind = UiNoticeKind.NONE;
    this.publish();
    const result = await services.recognizeSourceAudio.execute({
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      sourceAssetId: this.state.activeSourceAssetId,
      locale: 'zh-CN',
      glossary: this.parseGlossary(this.state.terms),
      onProgress: (stage: string, completedUnits: number, totalUnits?: number): void => {
        if (this.recognitionCancellation !== cancellation) {
          return;
        }
        const phase = this.recognitionPhaseForStage(stage);
        this.state.recognitionPhase = phase;
        this.state.recognitionProgressPercent = this.recognitionOverallProgress(
          phase, completedUnits, totalUnits);
        this.publish();
      }
    }, cancellation);
    if (this.recognitionCancellation === cancellation) {
      this.recognitionCancellation = undefined;
    }
    this.state.operationBusy = false;
    if (!result.ok) {
      if (cancellation.cancelled) {
        this.state.recognitionPhase = RecognitionUiPhase.IDLE;
        this.state.recognitionProgressPercent = 0;
        this.state.noticeKind = UiNoticeKind.NONE;
        return this.current();
      }
      this.state.recognitionPhase = RecognitionUiPhase.FAILED;
      if (this.state.hasTimeline) {
        this.state.route = AppRoute.TRANSCRIPT_EDITOR;
      } else {
        this.state.route = AppRoute.RECOGNITION;
      }
      return this.fail(result.error);
    }
    this.state.activeHeadRevisionId = result.value.committedRevisionId;
    const recovered = await services.recoverProject.execute({ projectId: this.state.activeProjectId });
    if (!recovered.ok) {
      this.state.recognitionPhase = RecognitionUiPhase.FAILED;
      return this.fail(recovered.error);
    }
    if (recovered.value.revision !== undefined) {
      await this.applyRevision(recovered.value.revision);
    }
    this.state.recognitionPhase = RecognitionUiPhase.IDLE;
    this.state.recognitionProgressPercent = 100;
    this.state.route = AppRoute.TRANSCRIPT_EDITOR;
    await this.refreshProjectsWithoutFailureNotice();
    return this.current();
  }

  cancelRecognition(): AudioPatchUiState {
    if (this.recognitionCancellation !== undefined) {
      this.recognitionCancellation.cancel();
      this.state.recognitionPhase = RecognitionUiPhase.CANCELLING;
      this.publish();
    } else if (this.state.hasTimeline) {
      this.state.route = AppRoute.TRANSCRIPT_EDITOR;
      this.state.recognitionPhase = RecognitionUiPhase.IDLE;
    } else {
      this.state.route = AppRoute.PROJECT_LIST;
    }
    return this.current();
  }

  async updateSegmentText(segmentId: string, displayText: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.latestRevision === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0 ||
      this.findLatestSegment(segmentId) === undefined) {
      return this.failByCode('EDIT_TARGET_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    const operationId = this.nextUiOperationId('edit-text');
    this.state.operationBusy = true;
    const result = await services.editTranscript.execute({
      operationId: operationId,
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      command: {
        kind: 'UPDATE_TEXT',
        segmentId: segmentId,
        displayText: displayText
      }
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    return this.current();
  }

  async startReplacementCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    const segment = this.findLatestSegment(this.state.selectedSegmentId);
    if (services === undefined || segment === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('TAKE_TARGET_MISSING');
    }
    if (this.state.operationBusy ||
      this.state.replacementCapturePhase !== CaptureUiPhase.IDLE) {
      return this.current();
    }
    this.resetReplacementCaptureCountdown();
    this.state.replacementCaptureCountdown = 3;
    this.state.replacementCapturePhase = CaptureUiPhase.COUNTDOWN;
    this.state.replacementCaptureDurationText = '00:00.0';
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    this.replacementCaptureCountdownTimer = setInterval((): void => {
      this.advanceReplacementCaptureCountdown();
    }, 1000);
    return this.current();
  }

  private async startReplacementCaptureAfterCountdown(): Promise<void> {
    const services = this.services;
    const segment = this.findLatestSegment(this.state.selectedSegmentId);
    if (services === undefined || segment === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0 ||
      this.state.replacementCapturePhase !== CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCapture();
      this.publish();
      return;
    }
    this.state.operationBusy = true;
    this.state.replacementCaptureCountdown = 0;
    this.state.replacementCapturePhase = CaptureUiPhase.STARTING;
    this.publish();
    try {
      const result = await services.recordReplacementTake.start({
        projectId: this.state.activeProjectId,
        expectedHeadRevisionId: this.state.activeHeadRevisionId,
        targetSegmentId: segment.segmentId,
        expectedRangeRevision: segment.rangeRevision,
        sampleRateHz: 48000,
        channelCount: 1
      });
      if (!result.ok) {
        this.resetReplacementCapture();
        this.fail(result.error);
      } else {
        this.state.activeReplacementOperationId = result.value.operationId;
        this.state.activeReplacementSessionId = result.value.sessionId;
        this.state.replacementCapturePhase = CaptureUiPhase.RECORDING;
        this.startReplacementCaptureTimer();
      }
    } catch (reason) {
      this.resetReplacementCapture();
      this.failByCode('AUDIO_CAPTURE_FAILED');
    } finally {
      this.state.operationBusy = false;
      this.publish();
    }
  }

  async stopReplacementCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || !this.hasReplacementCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    this.state.operationBusy = true;
    const result = await services.recordReplacementTake.stop({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeReplacementOperationId,
      sessionId: this.state.activeReplacementSessionId
    });
    this.state.operationBusy = false;
    this.resetReplacementCapture();
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    return this.current();
  }

  async cancelReplacementCapture(): Promise<AudioPatchUiState> {
    if (this.state.replacementCapturePhase === CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCapture();
      return this.current();
    }
    const services = this.services;
    if (services === undefined || !this.hasReplacementCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    this.state.operationBusy = true;
    this.publish();
    const result = await services.recordReplacementTake.cancel({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeReplacementOperationId,
      sessionId: this.state.activeReplacementSessionId
    });
    this.state.operationBusy = false;
    this.resetReplacementCapture();
    if (!result.ok) {
      return this.fail(result.error);
    }
    return this.current();
  }

  async startInsertedSegmentCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    const segment = this.findLatestSegment(this.state.selectedSegmentId);
    if (services === undefined || segment === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('INSERT_SEGMENT_INPUT_INVALID');
    }
    if (this.state.operationBusy ||
      this.state.replacementCapturePhase !== CaptureUiPhase.IDLE) {
      return this.current();
    }
    this.resetReplacementCaptureCountdown();
    this.state.replacementCaptureCountdown = 3;
    this.state.replacementCapturePhase = CaptureUiPhase.COUNTDOWN;
    this.state.replacementCaptureDurationText = '00:00.0';
    this.state.noticeKind = UiNoticeKind.NONE;
    this.state.lastErrorCode = '';
    this.replacementCaptureCountdownTimer = setInterval((): void => {
      this.advanceReplacementCaptureCountdown();
    }, 1000);
    return this.current();
  }

  private async startInsertedSegmentCaptureAfterCountdown(): Promise<void> {
    const services = this.services;
    const segment = this.findLatestSegment(this.state.selectedSegmentId);
    if (services === undefined || segment === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0 ||
      this.state.replacementCapturePhase !== CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCapture();
      this.publish();
      return;
    }
    this.state.operationBusy = true;
    this.state.replacementCaptureCountdown = 0;
    this.state.replacementCapturePhase = CaptureUiPhase.STARTING;
    this.publish();
    try {
      const result = await services.recordInsertedSegment.start({
        projectId: this.state.activeProjectId,
        expectedHeadRevisionId: this.state.activeHeadRevisionId,
        anchorSegmentId: segment.segmentId,
        expectedRangeRevision: segment.rangeRevision,
        placement: this.state.insertionPlacement,
        sampleRateHz: 48000,
        channelCount: 1
      });
      if (!result.ok) {
        this.resetReplacementCapture();
        this.fail(result.error);
      } else {
        this.state.activeReplacementOperationId = result.value.operationId;
        this.state.activeReplacementSessionId = result.value.sessionId;
        this.state.replacementCapturePhase = CaptureUiPhase.RECORDING;
        this.startReplacementCaptureTimer();
      }
    } catch (reason) {
      this.resetReplacementCapture();
      this.failByCode('AUDIO_CAPTURE_FAILED');
    } finally {
      this.state.operationBusy = false;
      this.publish();
    }
  }

  async stopInsertedSegmentCapture(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || !this.hasReplacementCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    this.resetReplacementCaptureTimer();
    this.state.replacementCapturePhase = CaptureUiPhase.STARTING;
    this.state.operationBusy = true;
    this.publish();
    const result = await services.recordInsertedSegment.stop({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeReplacementOperationId,
      sessionId: this.state.activeReplacementSessionId
    });
    this.state.operationBusy = false;
    this.resetReplacementCapture();
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    this.state.selectedSegmentId = result.value.segment.segmentId;
    this.state.selectedSegmentOrder = result.value.segment.order + 1;
    this.state.route = AppRoute.TRANSCRIPT_EDITOR;
    return this.current();
  }

  async cancelInsertedSegmentCapture(): Promise<AudioPatchUiState> {
    if (this.state.replacementCapturePhase === CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCapture();
      return this.current();
    }
    const services = this.services;
    if (services === undefined || !this.hasReplacementCaptureSession()) {
      return this.failByCode('CAPTURE_SESSION_MISSING');
    }
    this.state.operationBusy = true;
    this.publish();
    const result = await services.recordInsertedSegment.cancel({
      projectId: this.state.activeProjectId,
      operationId: this.state.activeReplacementOperationId,
      sessionId: this.state.activeReplacementSessionId
    });
    this.state.operationBusy = false;
    this.resetReplacementCapture();
    if (!result.ok) {
      return this.fail(result.error);
    }
    return this.current();
  }

  async createManualSegment(startSeconds: number, endSeconds: number,
    displayText: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.latestRevision === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0 ||
      this.state.sourceDurationUs <= 0 || this.state.sourceNativeFrameCount <= 0 ||
      !Number.isFinite(startSeconds) || !Number.isFinite(endSeconds) ||
      startSeconds < 0 || endSeconds <= startSeconds || displayText.trim().length === 0) {
      return this.failByCode('MANUAL_SEGMENT_INPUT_INVALID');
    }
    const startUs = Math.round(startSeconds * 1000000);
    const endUs = Math.round(endSeconds * 1000000);
    if (endUs > this.state.sourceDurationUs) {
      return this.failByCode('MANUAL_SEGMENT_INPUT_INVALID');
    }
    const startFrame = Math.round(startUs * this.state.sourceNativeFrameCount /
      this.state.sourceDurationUs);
    const endFrame = Math.round(endUs * this.state.sourceNativeFrameCount /
      this.state.sourceDurationUs);
    this.state.operationBusy = true;
    this.publish();
    const result = await services.createManualSegment.execute({
      operationId: this.nextUiOperationId('manual-segment'),
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      sourceRange: {
        start: { timeUs: startUs, nativeFrame: startFrame },
        end: { timeUs: endUs, nativeFrame: endFrame }
      },
      displayText: displayText.trim()
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    const created = result.value.revision.segments.filter((segment: TranscriptSegment): boolean =>
      segment.segmentId.indexOf(result.value.receipt.operationId) >= 0);
    if (created.length > 0) {
      this.state.selectedSegmentId = created[0].segmentId;
      this.state.selectedSegmentOrder = created[0].order + 1;
    }
    return this.current();
  }

  async playOutput(): Promise<AudioPatchUiState> {
    if (this.playingFullOutput && this.state.playbackPhase === PlaybackUiPhase.PLAYING &&
      this.playbackSession !== undefined) {
      const paused = await this.playbackSession.pause();
      if (!paused.ok) {
        return this.failPlayback(paused.error);
      }
      this.state.playbackPhase = PlaybackUiPhase.PAUSED;
      return this.current();
    }
    if (this.playingFullOutput && this.state.playbackPhase === PlaybackUiPhase.PAUSED &&
      this.playbackSession !== undefined) {
      const resumed = await this.playbackSession.play();
      if (!resumed.ok) {
        return this.failPlayback(resumed.error);
      }
      this.state.playbackPhase = PlaybackUiPhase.PLAYING;
      return this.current();
    }
    if (this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    return this.openAndPlay({
      kind: 'OUTPUT',
      revisionId: this.state.activeHeadRevisionId
    });
  }

  async playSelectedContext(): Promise<AudioPatchUiState> {
    if (this.state.selectedSegmentId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0 || this.latestRevision === undefined) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    if (this.state.selectedSegmentOrder <= 1) {
      return this.current();
    }
    let selectedIndex: number = -1;
    for (let index: number = 0; index < this.latestRevision.segments.length; index += 1) {
      if (this.latestRevision.segments[index].segmentId === this.state.selectedSegmentId) {
        selectedIndex = index;
        break;
      }
    }
    if (selectedIndex <= 0) {
      return this.current();
    }
    return this.openAndPlay({
      kind: 'OUTPUT',
      revisionId: this.state.activeHeadRevisionId,
      segmentId: this.latestRevision.segments[selectedIndex - 1].segmentId,
      includePrevious: false,
      includeNext: false
    });
  }

  async playSelectedSegment(): Promise<AudioPatchUiState> {
    if (this.state.selectedSegmentId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    return this.openAndPlay({
      kind: 'OUTPUT',
      revisionId: this.state.activeHeadRevisionId,
      segmentId: this.state.selectedSegmentId,
      includePrevious: false,
      includeNext: false
    });
  }

  async auditionTake(takeId: string): Promise<AudioPatchUiState> {
    if (this.state.selectedSegmentId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0 || takeId.length === 0) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    return this.openAndPlay({
      kind: 'AUDITION',
      revisionId: this.state.activeHeadRevisionId,
      segmentId: this.state.selectedSegmentId,
      candidateKind: 'TAKE',
      takeId: takeId,
      includePrevious: false,
      includeNext: false
    });
  }

  async auditionTakeWithContext(takeId: string): Promise<AudioPatchUiState> {
    if (this.state.selectedSegmentId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0 || takeId.length === 0) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    return this.openAndPlay({
      kind: 'AUDITION',
      revisionId: this.state.activeHeadRevisionId,
      segmentId: this.state.selectedSegmentId,
      candidateKind: 'TAKE',
      takeId: takeId,
      includePrevious: true,
      includeNext: true
    });
  }

  async auditionSelectedSource(): Promise<AudioPatchUiState> {
    if (this.state.selectedSegmentId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    return this.openAndPlay({
      kind: 'AUDITION',
      revisionId: this.state.activeHeadRevisionId,
      segmentId: this.state.selectedSegmentId,
      candidateKind: 'SOURCE',
      includePrevious: false,
      includeNext: false
    });
  }

  async playSource(): Promise<AudioPatchUiState> {
    if (this.state.activeSourceAssetId.length === 0 ||
      this.state.sourceNativeFrameCount <= 0) {
      return this.failByCode('PREVIEW_INPUT_MISSING');
    }
    return this.openAndPlay({
      kind: 'SOURCE_RANGE',
      projectId: this.state.activeProjectId,
      assetId: this.state.activeSourceAssetId,
      range: { startFrame: 0, endFrame: this.state.sourceNativeFrameCount }
    });
  }

  async stopPlayback(): Promise<AudioPatchUiState> {
    this.playingFullOutput = false;
    const session = this.playbackSession;
    this.playbackSession = undefined;
    this.state.playbackPhase = PlaybackUiPhase.IDLE;
    this.state.playbackPositionFrame = 0;
    this.state.playingSegmentId = '';
    if (session !== undefined) {
      const stopped = await session.stop();
      if (!stopped.ok) {
        return this.failPlayback(stopped.error);
      }
    }
    return this.current();
  }

  async exportTimeline(): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.state.activeProjectId.length === 0 ||
      this.state.activeHeadRevisionId.length === 0 || !this.state.hasTimeline) {
      return this.failByCode('EXPORT_INPUT_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    const cancellation = new OperationCancellationToken();
    this.exportCancellation = cancellation;
    this.state.operationBusy = true;
    this.state.exportPhase = ExportUiPhase.RENDERING;
    this.state.exportProgressPercent = 0;
    this.state.exportedTargetUri = '';
    this.state.noticeKind = UiNoticeKind.NONE;
    this.publish();
    const result = await services.exportTimeline.execute({
      projectId: this.state.activeProjectId,
      revisionId: this.state.activeHeadRevisionId,
      format: { sampleRateHz: 48000, channelCount: 1, sampleFormat: 'S16LE' },
      suggestedFileName: this.normalizedExportFileName(),
      extension: 'wav',
      onProgress: (completedUnits: number, totalUnits?: number): void => {
        if (this.exportCancellation !== cancellation) {
          return;
        }
        this.state.exportProgressPercent = this.progressPercent(completedUnits, totalUnits);
        this.publish();
      }
    }, cancellation);
    if (this.exportCancellation === cancellation) {
      this.exportCancellation = undefined;
    }
    this.state.operationBusy = false;
    if (!result.ok) {
      if (cancellation.cancelled) {
        this.state.exportPhase = ExportUiPhase.IDLE;
        this.state.exportProgressPercent = 0;
        this.state.noticeKind = UiNoticeKind.NONE;
        return this.current();
      }
      this.state.exportPhase = ExportUiPhase.FAILED;
      return this.fail(result.error);
    }
    this.state.exportPhase = ExportUiPhase.COMPLETED;
    this.state.exportProgressPercent = 100;
    this.state.exportedTargetUri = result.value.record.targetUri ?? '';
    return this.current();
  }

  cancelExport(): AudioPatchUiState {
    if (this.exportCancellation !== undefined) {
      this.exportCancellation.cancel();
      this.state.exportPhase = ExportUiPhase.CANCELLING;
      this.publish();
    }
    return this.current();
  }

  async restoreSelectedSource(): Promise<AudioPatchUiState> {
    return this.selectTake(this.state.selectedSegmentId, undefined);
  }

  async selectTake(segmentId: string, takeId?: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.latestRevision === undefined || segmentId.length === 0 ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('TAKE_TARGET_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    const operationId = this.nextUiOperationId('select-take');
    this.state.operationBusy = true;
    const result = await services.selectTake.execute({
      operationId: operationId,
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      segmentId: segmentId,
      selectionKind: takeId === undefined ? 'SOURCE' : 'TAKE',
      takeId: takeId
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    return this.current();
  }

  async deleteReplacementTake(takeId: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.latestRevision === undefined || takeId.length === 0 ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('TAKE_TARGET_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    const result = await services.deleteReplacementTake.execute({
      operationId: this.nextUiOperationId('delete-take'),
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      takeId: takeId
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    return this.current();
  }

  async deleteSegment(segmentId: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.latestRevision === undefined || segmentId.length === 0 ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('EDIT_TARGET_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    let deletedIndex: number = -1;
    for (let index = 0; index < this.latestRevision.segments.length; index++) {
      if (this.latestRevision.segments[index].segmentId === segmentId) {
        deletedIndex = index;
        break;
      }
    }
    if (deletedIndex < 0) {
      return this.failByCode('EDIT_TARGET_MISSING');
    }
    this.state.operationBusy = true;
    const result = await services.deleteSegment.execute({
      operationId: this.nextUiOperationId('delete-segment'),
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      segmentId: segmentId
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    if (this.state.segments.length > 0) {
      const nextIndex = Math.min(deletedIndex, this.state.segments.length - 1);
      this.state.selectedSegmentId = this.state.segments[nextIndex].id;
      this.state.selectedSegmentOrder = this.state.segments[nextIndex].order;
    }
    return this.current();
  }

  async setSentenceGap(leftSegmentId: string, rightSegmentId: string,
    tenths: number): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.latestRevision === undefined) {
      return this.failByCode('EDIT_TARGET_MISSING');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    this.state.operationBusy = true;
    try {
      await this.stopPlayback();
      const result = await services.setSentenceGap.execute({
        operationId: this.nextUiOperationId('set-gap'),
        projectId: this.state.activeProjectId,
        expectedHeadRevisionId: this.state.activeHeadRevisionId,
        leftSegmentId: leftSegmentId,
        rightSegmentId: rightSegmentId,
        tenths: tenths
      });
      if (!result.ok) {
        return this.fail(result.error);
      }
      await this.applyCommittedRevision(result.value.revision);
    } finally {
      this.state.operationBusy = false;
    }
    return this.current();
  }

  async undoSegmentText(segmentId: string): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.findLatestSegment(segmentId) === undefined ||
      this.state.activeProjectId.length === 0 || this.state.activeHeadRevisionId.length === 0) {
      return this.failByCode('EDIT_HISTORY_EMPTY');
    }
    if (this.state.operationBusy) {
      return this.current();
    }
    const operationId = this.nextUiOperationId('undo-text');
    this.state.operationBusy = true;
    const result = await services.editTranscript.execute({
      operationId: operationId,
      projectId: this.state.activeProjectId,
      expectedHeadRevisionId: this.state.activeHeadRevisionId,
      command: {
        kind: 'UNDO_TEXT',
        segmentId: segmentId
      }
    });
    this.state.operationBusy = false;
    if (!result.ok) {
      return this.fail(result.error);
    }
    await this.applyCommittedRevision(result.value.revision);
    return this.current();
  }

  setCaptureProjection(phase: CaptureUiPhase, durationText: string): AudioPatchUiState {
    this.state.capturePhase = phase;
    this.state.captureDurationText = durationText;
    return this.current();
  }

  setRecognitionProjection(phase: RecognitionUiPhase): AudioPatchUiState {
    this.state.recognitionPhase = phase;
    return this.current();
  }

  setSegmentsFromProjection(segments: SegmentItemUiModel[], hasTimeline: boolean): AudioPatchUiState {
    this.state.segments = segments.slice();
    this.state.hasTimeline = hasTimeline;
    if (segments.length === 0) {
      this.state.selectedSegmentId = '';
      this.state.selectedSegmentOrder = 0;
      this.state.playingSegmentId = '';
    }
    return this.current();
  }

  private async applyRevision(revision: ProjectEditRevision): Promise<void> {
    this.latestRevision = revision;
    this.timelineSegments = [];
    this.timelineSampleRateHz = 0;
    let timeline: Array<TimelineSegmentProjection> = [];
    if (this.services !== undefined && revision.segments.length > 0) {
      const projected = await this.services.getTimelineProjection.execute({
        projectId: revision.projectId,
        revision: revision
      });
      if (projected.ok) {
        timeline = projected.value.segments;
        this.timelineSegments = timeline;
        this.timelineSampleRateHz = projected.value.sampleRateHz;
      }
    }
    const segments: SegmentItemUiModel[] = [];
    for (let index = 0; index < revision.segments.length; index += 1) {
      const segment: TranscriptSegment = revision.segments[index];
      segments.push(new SegmentItemUiModel(
        segment.segmentId,
        segment.order + 1,
        segment.displayText,
        this.projectedRangeText(segment, timeline),
        this.usesReplacement(revision, segment.segmentId),
        segment.textUndoStack !== undefined && segment.textUndoStack.length > 0,
        segment.boundaryOrigin !== 'INSERTED',
        this.gapAfterUs(revision, segment.segmentId)
      ));
    }
    this.state.segments = segments;
    let selectedFound = false;
    for (let selectedIndex = 0; selectedIndex < segments.length; selectedIndex += 1) {
      if (segments[selectedIndex].id === this.state.selectedSegmentId) {
        this.state.selectedSegmentOrder = segments[selectedIndex].order;
        selectedFound = true;
        break;
      }
    }
    if (!selectedFound) {
      this.state.selectedSegmentId = '';
      this.state.selectedSegmentOrder = 0;
      this.state.playingSegmentId = '';
    }
    const takes: ReplacementTakeUiModel[] = [];
    for (let takeIndex = 0; takeIndex < revision.takes.length; takeIndex += 1) {
      const take = revision.takes[takeIndex];
      let targetOrder = 1;
      for (let previousIndex = 0; previousIndex < takeIndex; previousIndex += 1) {
        if (revision.takes[previousIndex].targetSegmentId === take.targetSegmentId) {
          targetOrder += 1;
        }
      }
      let selected = false;
      for (let decisionIndex = 0;
        decisionIndex < revision.segmentDecisions.length; decisionIndex += 1) {
        const decision = revision.segmentDecisions[decisionIndex];
        if (decision.segmentId === take.targetSegmentId &&
          decision.selectedTakeId === take.takeId) {
          selected = true;
          break;
        }
      }
      takes.push(new ReplacementTakeUiModel(take.takeId, take.targetSegmentId,
        targetOrder, this.formatDateTime(take.createdAtMs), selected));
    }
    this.state.replacementTakes = takes;
    this.state.hasTimeline = segments.length > 0;
  }

  private usesReplacement(revision: ProjectEditRevision, segmentId: string): boolean {
    for (let index = 0; index < revision.segmentDecisions.length; index += 1) {
      const decision = revision.segmentDecisions[index];
      if (decision.segmentId === segmentId && decision.selectionKind === 'TAKE') {
        return true;
      }
    }
    return false;
  }

  private findLatestSegment(segmentId: string): TranscriptSegment | undefined {
    const revision = this.latestRevision;
    if (revision === undefined) {
      return undefined;
    }
    for (let index = 0; index < revision.segments.length; index += 1) {
      if (revision.segments[index].segmentId === segmentId) {
        return revision.segments[index];
      }
    }
    return undefined;
  }

  private async applyCommittedRevision(revision: ProjectEditRevision): Promise<void> {
    this.latestRevision = revision;
    this.state.activeHeadRevisionId = revision.revisionId;
    await this.applyRevision(revision);
    this.state.noticeKind = UiNoticeKind.NONE;
  }

  private projectedRangeText(segment: TranscriptSegment,
    timeline: Array<TimelineSegmentProjection>): string {
    for (let index: number = 0; index < timeline.length; index += 1) {
      if (timeline[index].segmentId === segment.segmentId) {
        return this.formatTimeRange(timeline[index].startUs, timeline[index].endUs);
      }
    }
    return this.formatTimeRange(segment.sourceRange.start.timeUs, segment.sourceRange.end.timeUs);
  }

  private gapAfterUs(revision: ProjectEditRevision, segmentId: string): number {
    for (let index: number = 0; index < revision.transitionDecisions.length; index += 1) {
      const transition = revision.transitionDecisions[index];
      if (transition.leftSegmentId === segmentId && transition.rightSegmentId !== undefined) {
        return transition.mode === 'FIXED_SILENCE' ? transition.fixedSilenceUs :
          transition.sourceGapRange.end.timeUs - transition.sourceGapRange.start.timeUs;
      }
    }
    return 0;
  }

  private nextUiOperationId(kind: string): string {
    this.operationSequence += 1;
    return 'ui-' + kind + '-' + Date.now().toString() + '-' + this.operationSequence.toString();
  }

  private parseGlossary(text: string): string[] {
    const values = text.split('，').join(',').split(',');
    const glossary: string[] = [];
    for (let index = 0; index < values.length; index += 1) {
      const value = values[index].trim();
      if (value.length > 0 && glossary.indexOf(value) < 0) {
        glossary.push(value);
      }
    }
    return glossary;
  }

  private optionalHeadRevisionId(): string | undefined {
    return this.state.activeHeadRevisionId.length > 0 ? this.state.activeHeadRevisionId : undefined;
  }

  private hasCaptureSession(): boolean {
    return this.state.activeProjectId.length > 0 && this.state.activeOperationId.length > 0 &&
      this.state.activeCaptureSessionId.length > 0;
  }

  private hasReplacementCaptureSession(): boolean {
    return this.state.activeProjectId.length > 0 &&
      this.state.activeReplacementOperationId.length > 0 &&
      this.state.activeReplacementSessionId.length > 0;
  }

  private resetReplacementCapture(): void {
    this.resetReplacementCaptureCountdown();
    this.resetReplacementCaptureTimer();
    this.state.activeReplacementOperationId = '';
    this.state.activeReplacementSessionId = '';
    this.state.replacementCapturePhase = CaptureUiPhase.IDLE;
  }

  private advanceReplacementCaptureCountdown(): void {
    if (this.state.replacementCapturePhase !== CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCaptureCountdown();
      return;
    }
    if (this.state.replacementCaptureCountdown > 1) {
      this.state.replacementCaptureCountdown -= 1;
      this.publish();
      return;
    }
    this.state.replacementCaptureCountdown = 0;
    this.resetReplacementCaptureCountdown();
    if (this.state.route === AppRoute.INSERT_SEGMENT) {
      this.startInsertedSegmentCaptureAfterCountdown();
    } else {
      this.startReplacementCaptureAfterCountdown();
    }
  }

  private resetReplacementCaptureCountdown(): void {
    if (this.replacementCaptureCountdownTimer !== undefined) {
      clearInterval(this.replacementCaptureCountdownTimer);
      this.replacementCaptureCountdownTimer = undefined;
    }
    this.state.replacementCaptureCountdown = 0;
  }

  private startReplacementCaptureTimer(): void {
    this.resetReplacementCaptureTimer();
    this.replacementCaptureStartedAtMs = Date.now();
    this.replacementCaptureTimer = setInterval((): void => {
      this.updateReplacementCaptureDuration();
      this.publish();
    }, 100);
    this.updateReplacementCaptureDuration();
  }

  private resetReplacementCaptureTimer(): void {
    if (this.replacementCaptureTimer !== undefined) {
      clearInterval(this.replacementCaptureTimer);
      this.replacementCaptureTimer = undefined;
    }
    this.replacementCaptureStartedAtMs = 0;
    this.state.replacementCaptureDurationText = '00:00.0';
  }

  private updateReplacementCaptureDuration(): void {
    const totalMs: number = this.replacementCaptureStartedAtMs > 0 ?
      Math.max(0, Date.now() - this.replacementCaptureStartedAtMs) : 0;
    const totalTenths: number = Math.floor(totalMs / 100);
    const minutes: number = Math.floor(totalTenths / 600);
    const seconds: number = Math.floor(totalTenths / 10) % 60;
    const tenths: number = totalTenths % 10;
    this.state.replacementCaptureDurationText = this.padTwo(minutes) + ':' +
      this.padTwo(seconds) + '.' + tenths.toString();
  }

  private advanceCaptureCountdown(): void {
    if (this.state.capturePhase !== CaptureUiPhase.COUNTDOWN) {
      this.stopCaptureCountdownTimer();
      return;
    }
    if (this.state.captureCountdown > 1) {
      this.state.captureCountdown -= 1;
      this.publish();
      return;
    }
    this.state.captureCountdown = 0;
    this.stopCaptureCountdownTimer();
    this.startCaptureAfterCountdown();
  }

  private resetCaptureCountdown(): void {
    this.stopCaptureCountdownTimer();
    this.state.captureCountdown = 0;
  }

  private stopCaptureCountdownTimer(): void {
    if (this.captureCountdownTimer !== undefined) {
      clearInterval(this.captureCountdownTimer);
      this.captureCountdownTimer = undefined;
    }
  }

  private clearCountdownWhenLeavingCapture(route: AppRoute): void {
    if (this.state.route === AppRoute.SOURCE_CAPTURE && route !== AppRoute.SOURCE_CAPTURE &&
      this.state.capturePhase === CaptureUiPhase.COUNTDOWN) {
      this.resetCaptureCountdown();
      this.state.capturePhase = CaptureUiPhase.IDLE;
    }
    if (this.state.route === AppRoute.REPLACEMENT_TAKE && route !== AppRoute.REPLACEMENT_TAKE &&
      this.state.replacementCapturePhase === CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCapture();
    }
    if (this.state.route === AppRoute.INSERT_SEGMENT && route !== AppRoute.INSERT_SEGMENT &&
      this.state.replacementCapturePhase === CaptureUiPhase.COUNTDOWN) {
      this.resetReplacementCapture();
    }
  }

  private startCaptureTimer(): void {
    this.stopCaptureTimerInterval();
    this.captureActiveStartedAtMs = Date.now();
    this.captureTimer = setInterval((): void => {
      this.updateCaptureDuration();
      this.publish();
    }, 100);
    this.updateCaptureDuration();
  }

  private pauseCaptureTimer(): void {
    if (this.captureActiveStartedAtMs > 0) {
      this.captureElapsedMs += Math.max(0, Date.now() - this.captureActiveStartedAtMs);
      this.captureActiveStartedAtMs = 0;
    }
    this.stopCaptureTimerInterval();
    this.updateCaptureDuration();
  }

  private resetCaptureTimer(): void {
    this.stopCaptureTimerInterval();
    this.captureElapsedMs = 0;
    this.captureActiveStartedAtMs = 0;
    this.state.captureDurationText = '00:00.0';
  }

  private stopCaptureTimerInterval(): void {
    if (this.captureTimer !== undefined) {
      clearInterval(this.captureTimer);
      this.captureTimer = undefined;
    }
  }

  private updateCaptureDuration(): void {
    let totalMs: number = this.captureElapsedMs;
    if (this.captureActiveStartedAtMs > 0) {
      totalMs += Math.max(0, Date.now() - this.captureActiveStartedAtMs);
    }
    const totalTenths: number = Math.floor(totalMs / 100);
    const minutes: number = Math.floor(totalTenths / 600);
    const seconds: number = Math.floor(totalTenths / 10) % 60;
    const tenths: number = totalTenths % 10;
    this.state.captureDurationText = this.padTwo(minutes) + ':' +
      this.padTwo(seconds) + '.' + tenths.toString();
  }

  private async openAndPlay(request: PreviewRequest): Promise<AudioPatchUiState> {
    const services = this.services;
    if (services === undefined || this.state.activeProjectId.length === 0) {
      return this.failByCode('SERVICE_REGISTRY_NOT_INSTALLED');
    }
    const previous = this.playbackSession;
    this.playbackSession = undefined;
    this.playingFullOutput = request.kind === 'OUTPUT' && request.segmentId === undefined;
    this.state.playingSegmentId = '';
    if (previous !== undefined) {
      await previous.stop();
    }
    this.state.operationBusy = true;
    this.state.playbackPhase = PlaybackUiPhase.OPENING;
    this.state.playbackPositionFrame = 0;
    this.state.noticeKind = UiNoticeKind.NONE;
    this.publish();
    const opened = await services.previewTimeline.execute({
      projectId: this.state.activeProjectId,
      request: request
    });
    this.state.operationBusy = false;
    if (!opened.ok) {
      return this.failPlayback(opened.error);
    }
    const session = opened.value.session;
    this.playbackSession = session;
    session.onProgress((positionFrame: number): void => {
      if (this.playbackSession === session) {
        this.state.playbackPositionFrame = positionFrame;
        if (this.playingFullOutput) {
          this.state.playingSegmentId = this.segmentAtOutputFrame(positionFrame);
        }
        this.publish();
      }
    });
    session.onEnded((): void => {
      if (this.playbackSession === session) {
        this.playbackSession = undefined;
        this.state.playbackPhase = PlaybackUiPhase.IDLE;
        this.state.playbackPositionFrame = 0;
        this.state.playingSegmentId = '';
        this.publish();
      }
    });
    session.onError((error: AppError): void => {
      if (this.playbackSession === session) {
        this.playbackSession = undefined;
        this.failPlayback(error);
        this.publish();
      }
    });
    const played = await session.play();
    if (!played.ok) {
      this.playbackSession = undefined;
      return this.failPlayback(played.error);
    }
    this.state.playbackPhase = PlaybackUiPhase.PLAYING;
    this.state.playingSegmentId = this.playingFullOutput ? this.segmentAtOutputFrame(0) :
      (request.kind === 'SOURCE_RANGE' ? '' : request.segmentId ?? '');
    return this.current();
  }

  /** P1-FR-008: match the playback clock against the current rendered timeline. */
  private segmentAtOutputFrame(positionFrame: number): string {
    if (this.timelineSampleRateHz <= 0) {
      return '';
    }
    const positionUs: number = positionFrame * 1000000 / this.timelineSampleRateHz;
    for (let index: number = 0; index < this.timelineSegments.length; index += 1) {
      const segment = this.timelineSegments[index];
      if (positionUs >= segment.startUs && positionUs < segment.endUs) {
        return segment.segmentId;
      }
    }
    return '';
  }

  private failPlayback(error: AppError): AudioPatchUiState {
    this.state.operationBusy = false;
    this.state.playbackPhase = PlaybackUiPhase.FAILED;
    this.state.playingSegmentId = '';
    return this.fail(error);
  }

  private recognitionPhaseForStage(stage: string): RecognitionUiPhase {
    const normalized = stage.toUpperCase();
    if (normalized.indexOf('READ') >= 0 || normalized.indexOf('DECODE') >= 0 ||
      normalized.indexOf('NORMALIZE') >= 0 || normalized.indexOf('DETECT') >= 0) {
      return RecognitionUiPhase.READING;
    }
    if (normalized.indexOf('ALIGN') >= 0 || normalized.indexOf('TIME') >= 0) {
      return RecognitionUiPhase.ALIGNING;
    }
    if (normalized.indexOf('SEGMENT') >= 0) {
      return RecognitionUiPhase.SEGMENTING;
    }
    if (normalized.indexOf('SAVE') >= 0 || normalized.indexOf('COMMIT') >= 0) {
      return RecognitionUiPhase.SAVING;
    }
    return RecognitionUiPhase.TRANSCRIBING;
  }

  private progressPercent(completedUnits: number, totalUnits?: number): number {
    if (totalUnits === undefined || totalUnits <= 0 || completedUnits <= 0) {
      return 0;
    }
    const percent = Math.round(completedUnits * 100 / totalUnits);
    return Math.max(0, Math.min(100, percent));
  }

  private recognitionOverallProgress(phase: RecognitionUiPhase, completedUnits: number,
    totalUnits?: number): number {
    const localPercent = this.progressPercent(completedUnits, totalUnits);
    if (phase === RecognitionUiPhase.READING) {
      return Math.round(localPercent * 20 / 100);
    }
    if (phase === RecognitionUiPhase.TRANSCRIBING) {
      return 20 + Math.round(localPercent * 40 / 100);
    }
    if (phase === RecognitionUiPhase.ALIGNING) {
      return 40 + Math.round(localPercent * 20 / 100);
    }
    if (phase === RecognitionUiPhase.SEGMENTING) {
      return 60 + Math.round(localPercent * 20 / 100);
    }
    if (phase === RecognitionUiPhase.SAVING) {
      return 80 + Math.round(localPercent * 20 / 100);
    }
    return localPercent;
  }

  private normalizedExportFileName(): string {
    let value = this.state.exportFileName.trim();
    if (value.length === 0) {
      value = this.state.activeProjectName.trim();
    }
    if (value.length === 0) {
      value = 'AudioPatch';
    }
    value = value.split('/').join('_').split('\\').join('_');
    if (value.toLowerCase().endsWith('.wav')) {
      value = value.substring(0, value.length - 4);
    }
    return value;
  }

  private fail(error: AppError): AudioPatchUiState {
    return this.failByCode(error.code);
  }

  private failByCode(code: string): AudioPatchUiState {
    this.state.operationBusy = false;
    this.state.lastErrorCode = code;
    if (code.indexOf('_NOT_CONNECTED') >= 0 || code.indexOf('NOT_AVAILABLE') >= 0 ||
      code === 'SERVICE_REGISTRY_NOT_INSTALLED') {
      this.state.noticeKind = UiNoticeKind.CAPABILITY_NOT_CONNECTED;
    } else {
      this.state.noticeKind = UiNoticeKind.OPERATION_FAILED;
    }
    return this.current();
  }

  private async refreshProjectsWithoutFailureNotice(): Promise<void> {
    const services = this.services;
    if (services === undefined) {
      return;
    }
    const result = await services.listProjects.execute({});
    if (result.ok) {
      this.state.projects = this.projectSummaries(result.value.projects);
    }
  }

  private projectSummaries(projects: Array<ProjectSummary>):
    ProjectSummaryUiModel[] {
    const projected: ProjectSummaryUiModel[] = [];
    for (let index = 0; index < projects.length; index += 1) {
      const project = projects[index];
      projected.push(new ProjectSummaryUiModel(project.projectId, project.name, project.phase,
        this.formatDateTime(project.updatedAtMs)));
    }
    return projected;
  }

  private formatDateTime(timeMs: number): string {
    const date = new Date(timeMs);
    return date.getFullYear().toString() + '-' + this.padTwo(date.getMonth() + 1) + '-' +
      this.padTwo(date.getDate()) + ' ' + this.padTwo(date.getHours()) + ':' +
      this.padTwo(date.getMinutes());
  }

  private formatTimeRange(startUs: number, endUs: number): string {
    return this.formatTime(startUs) + ' → ' + this.formatTime(endUs);
  }

  private formatTime(timeUs: number): string {
    const totalTenths = Math.floor(timeUs / 100000);
    const minutes = Math.floor(totalTenths / 600);
    const seconds = Math.floor(totalTenths / 10) % 60;
    const tenths = totalTenths % 10;
    return this.padTwo(minutes) + ':' + this.padTwo(seconds) + '.' + tenths.toString();
  }

  private padTwo(value: number): string {
    return value < 10 ? '0' + value.toString() : value.toString();
  }
}
