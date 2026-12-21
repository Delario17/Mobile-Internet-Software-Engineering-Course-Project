import { AppResult } from '../../common';
import {
  CancellationToken,
  OperationId,
  OperationProgress,
  ProjectId
} from '../../domain/model/CoreTypes';
import { TimestampCapability, WordToken } from '../../domain/model/TranscriptModels';
import { PcmInputDescriptor } from './MediaPorts';
import { CommitReceipt, ProjectEditRevision } from '../../domain/model/EditModels';
import { AudioAsset } from '../../domain/model/ProjectModels';

export interface RecognitionRequest {
  operationId: OperationId;
  projectId: ProjectId;
  sourceContentHash: string;
  sourceAsset: AudioAsset;
  pcmInput: PcmInputDescriptor;
  locale: string;
  glossary: Array<string>;
}

export interface RecognitionResult {
  provider: string;
  modelId: string;
  modelVersion: string;
  timestampCapability: TimestampCapability;
  tokens: Array<WordToken>;
  fullText: string;
}

export interface TranscriptDraft {
  provider: string;
  modelId: string;
  modelVersion: string;
  fullText: string;
}

export interface RecognitionObserver {
  onProgress(progress: OperationProgress): void;
  onTranscriptDraft?(draft: TranscriptDraft): void;
}

export interface SpeechRecognitionPort {
  recognize(request: RecognitionRequest, observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<RecognitionResult>>;
}

export interface PlainTranscriptPort {
  transcribe(request: RecognitionRequest, observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<TranscriptDraft>>;
}

export interface TimedAlignmentPort {
  align(request: RecognitionRequest, transcript: TranscriptDraft,
    observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<RecognitionResult>>;
}

export interface RecognitionCommitRequest {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: string;
  sourceAssetId: string;
  sourceContentHash: string;
  result: RecognitionResult;
}

export interface RecognitionCommitResult {
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export interface RecognitionResultCommitPort {
  commit(request: RecognitionCommitRequest): Promise<AppResult<RecognitionCommitResult>>;
}
