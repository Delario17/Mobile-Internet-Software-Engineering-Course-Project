import { ProjectInputMode } from '../../domain/model/ProjectModels';
import { AppRoute } from '../navigation/AppRoute';

export enum UiNoticeKind {
  NONE = 'NONE',
  CAPABILITY_NOT_CONNECTED = 'CAPABILITY_NOT_CONNECTED',
  OPERATION_FAILED = 'OPERATION_FAILED'
}

export enum CaptureUiPhase {
  IDLE = 'IDLE',
  COUNTDOWN = 'COUNTDOWN',
  STARTING = 'STARTING',
  RECORDING = 'RECORDING',
  PAUSED = 'PAUSED',
  INTERRUPTED = 'INTERRUPTED'
}

export type InsertPlacement = 'BEFORE' | 'AFTER';

export enum RecognitionUiPhase {
  IDLE = 'IDLE',
  READING = 'READING',
  TRANSCRIBING = 'TRANSCRIBING',
  ALIGNING = 'ALIGNING',
  SEGMENTING = 'SEGMENTING',
  SAVING = 'SAVING',
  CANCELLING = 'CANCELLING',
  FAILED = 'FAILED'
}

export enum PlaybackUiPhase {
  IDLE = 'IDLE',
  OPENING = 'OPENING',
  PLAYING = 'PLAYING',
  PAUSED = 'PAUSED',
  FAILED = 'FAILED'
}

export enum ExportUiPhase {
  IDLE = 'IDLE',
  RENDERING = 'RENDERING',
  CANCELLING = 'CANCELLING',
  COMPLETED = 'COMPLETED',
  FAILED = 'FAILED'
}

export class ProjectSummaryUiModel {
  id: string;
  name: string;
  phase: string;
  updatedAtText: string;
  constructor(id: string, name: string, phase: string, updatedAtText: string) {
    this.id = id;
    this.name = name;
    this.phase = phase;
    this.updatedAtText = updatedAtText;
  }
}

export class SegmentItemUiModel {
  id: string;
  order: number;
  text: string;
  rangeText: string;
  usesReplacement: boolean;
  canUndoText: boolean;
  hasSourceAudio: boolean;
  gapAfterUs: number;

  constructor(id: string, order: number, text: string, rangeText: string, usesReplacement: boolean,
    canUndoText: boolean, hasSourceAudio: boolean = true, gapAfterUs: number = 0) {
    this.id = id;
    this.order = order;
    this.text = text;
    this.rangeText = rangeText;
    this.usesReplacement = usesReplacement;
    this.canUndoText = canUndoText;
    this.hasSourceAudio = hasSourceAudio;
    this.gapAfterUs = gapAfterUs;
  }
}

export class ReplacementTakeUiModel {
  id: string;
  targetSegmentId: string;
  order: number;
  createdAtText: string;
  selected: boolean;

  constructor(id: string, targetSegmentId: string, order: number,
    createdAtText: string, selected: boolean) {
    this.id = id;
    this.targetSegmentId = targetSegmentId;
    this.order = order;
    this.createdAtText = createdAtText;
    this.selected = selected;
  }
}

export class AudioPatchUiState {
  route: AppRoute = AppRoute.PROJECT_LIST;
  previousRoute: AppRoute = AppRoute.PROJECT_LIST;
  projects: ProjectSummaryUiModel[] = [];
  segments: SegmentItemUiModel[] = [];
  selectedSegmentId: string = '';
  selectedSegmentOrder: number = 0;
  playingSegmentId: string = '';
  outline: string = '';
  script: string = '';
  terms: string = '';
  projectName: string = '';
  projectInputMode: ProjectInputMode = 'CAPTURE';
  activeProjectId: string = '';
  activeHeadRevisionId: string = '';
  activeSourceAssetId: string = '';
  activeProjectName: string = '';
  sourceDurationUs: number = 0;
  sourceNativeFrameCount: number = 0;
  activeOperationId: string = '';
  activeCaptureSessionId: string = '';
  activeReplacementOperationId: string = '';
  activeReplacementSessionId: string = '';
  operationBusy: boolean = false;
  capturePhase: CaptureUiPhase = CaptureUiPhase.IDLE;
  captureCountdown: number = 0;
  replacementCapturePhase: CaptureUiPhase = CaptureUiPhase.IDLE;
  replacementCaptureCountdown: number = 0;
  captureDurationText: string = '00:00.0';
  replacementCaptureDurationText: string = '00:00.0';
  insertionPlacement: InsertPlacement = 'AFTER';
  recognitionPhase: RecognitionUiPhase = RecognitionUiPhase.IDLE;
  recognitionProgressPercent: number = 0;
  hasTimeline: boolean = false;
  replacementTakes: ReplacementTakeUiModel[] = [];
  exportFileName: string = '';
  exportPhase: ExportUiPhase = ExportUiPhase.IDLE;
  exportProgressPercent: number = 0;
  exportedTargetUri: string = '';
  playbackPhase: PlaybackUiPhase = PlaybackUiPhase.IDLE;
  playbackPositionFrame: number = 0;
  recoveryIssueCount: number = 0;
  noticeKind: UiNoticeKind = UiNoticeKind.NONE;
  lastErrorCode: string = '';

  clone(): AudioPatchUiState {
    const next = new AudioPatchUiState();
    next.route = this.route;
    next.previousRoute = this.previousRoute;
    next.projects = this.projects.slice();
    next.segments = this.segments.slice();
    next.selectedSegmentId = this.selectedSegmentId;
    next.selectedSegmentOrder = this.selectedSegmentOrder;
    next.playingSegmentId = this.playingSegmentId;
    next.outline = this.outline;
    next.script = this.script;
    next.terms = this.terms;
    next.projectName = this.projectName;
    next.projectInputMode = this.projectInputMode;
    next.activeProjectId = this.activeProjectId;
    next.activeHeadRevisionId = this.activeHeadRevisionId;
    next.activeSourceAssetId = this.activeSourceAssetId;
    next.activeProjectName = this.activeProjectName;
    next.sourceDurationUs = this.sourceDurationUs;
    next.sourceNativeFrameCount = this.sourceNativeFrameCount;
    next.activeOperationId = this.activeOperationId;
    next.activeCaptureSessionId = this.activeCaptureSessionId;
    next.activeReplacementOperationId = this.activeReplacementOperationId;
    next.activeReplacementSessionId = this.activeReplacementSessionId;
    next.operationBusy = this.operationBusy;
    next.capturePhase = this.capturePhase;
    next.captureCountdown = this.captureCountdown;
    next.replacementCapturePhase = this.replacementCapturePhase;
    next.replacementCaptureCountdown = this.replacementCaptureCountdown;
    next.captureDurationText = this.captureDurationText;
    next.replacementCaptureDurationText = this.replacementCaptureDurationText;
    next.insertionPlacement = this.insertionPlacement;
    next.recognitionPhase = this.recognitionPhase;
    next.recognitionProgressPercent = this.recognitionProgressPercent;
    next.hasTimeline = this.hasTimeline;
    next.replacementTakes = this.replacementTakes.slice();
    next.exportFileName = this.exportFileName;
    next.exportPhase = this.exportPhase;
    next.exportProgressPercent = this.exportProgressPercent;
    next.exportedTargetUri = this.exportedTargetUri;
    next.playbackPhase = this.playbackPhase;
    next.playbackPositionFrame = this.playbackPositionFrame;
    next.recoveryIssueCount = this.recoveryIssueCount;
    next.noticeKind = this.noticeKind;
    next.lastErrorCode = this.lastErrorCode;
    return next;
  }
}
