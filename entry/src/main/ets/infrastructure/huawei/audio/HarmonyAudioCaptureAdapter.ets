import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import { AudioCapturePort, CapturedDraft, CaptureRequest, CaptureSession } from '../../../application/port/MediaPorts';
import { MicrophonePermissionPort } from '../../../application/port/RuntimePorts';
import { ProjectPathResolver } from '../../persistence/PersistenceSupport';

const LOG_DOMAIN: number = 0xA0D1;
const LOG_TAG: string = 'AudioPatchCapture';
const PERMISSION_TIMEOUT_MS: number = 30000;
const CREATE_TIMEOUT_MS: number = 10000;
const PREPARE_TIMEOUT_MS: number = 15000;
const START_TIMEOUT_MS: number = 10000;
const RELEASE_TIMEOUT_MS: number = 5000;

interface RecorderRuntime {
  sessionId: string;
  request: CaptureRequest;
  recorder: media.AVRecorder;
  file: fileIo.File;
  capturedMs: number;
  activeStartedAtMs: number;
  lastErrorCode?: number;
}

export class HarmonyAudioCaptureAdapter implements AudioCapturePort {
  private readonly permission: MicrophonePermissionPort;
  private readonly paths: ProjectPathResolver;
  private runtime?: RecorderRuntime;

  constructor(permission: MicrophonePermissionPort, paths: ProjectPathResolver) {
    this.permission = permission;
    this.paths = paths;
  }

  async prepare(request: CaptureRequest): Promise<AppResult<CaptureSession>> {
    if (this.runtime !== undefined) {
      return applicationFailure<CaptureSession>('MICROPHONE_IN_USE', 'prepareAudioCapture',
        'error_microphone_in_use', true, 'RETRY', request.operationId);
    }
    let file: fileIo.File | undefined = undefined;
    let recorder: media.AVRecorder | undefined = undefined;
    let stage: string = 'permission';
    try {
      this.logStage(request.operationId, 'permission-requested');
      const permission = await this.withTimeout(this.permission.request(),
        PERMISSION_TIMEOUT_MS, stage);
      if (!permission.ok) {
        this.logFailure(request.operationId, stage, permission.error.code);
        return ResultFactory.failure<CaptureSession>(permission.error);
      }
      if (permission.value !== 'GRANTED') {
        this.logFailure(request.operationId, stage, 'denied');
        return applicationFailure<CaptureSession>('MICROPHONE_PERMISSION_DENIED',
          'prepareAudioCapture', 'error_microphone_permission_denied', true,
          'OPEN_SETTINGS', request.operationId);
      }
      this.logStage(request.operationId, 'permission-granted');

      stage = 'resolve-output';
      const outputPath = this.paths.privatePath(request.projectId,
        request.staging.privateRelativePath);
      if (!outputPath.ok) {
        this.logFailure(request.operationId, stage, outputPath.error.code);
        return ResultFactory.failure<CaptureSession>(outputPath.error);
      }
      stage = 'open-output';
      file = fileIo.openSync(outputPath.value, fileIo.OpenMode.CREATE |
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      this.logStage(request.operationId, 'output-opened');

      stage = 'create-recorder';
      recorder = await this.withTimeout(media.createAVRecorder(), CREATE_TIMEOUT_MS, stage);
      this.logStage(request.operationId, 'recorder-created');
      const sessionId: string = 'capture-' + request.operationId;
      const runtime: RecorderRuntime = {
        sessionId: sessionId, request: request, recorder: recorder, file: file,
        capturedMs: 0, activeStartedAtMs: 0
      };
      recorder.on('stateChange', (state: media.AVRecorderState,
        reason: media.StateChangeReason): void => {
        hilog.info(LOG_DOMAIN, LOG_TAG,
          'op=%{public}s event=state state=%{public}s reason=%{public}d',
          request.operationId, state, reason);
      });
      recorder.on('error', (error: BusinessError): void => {
        runtime.lastErrorCode = error.code;
        hilog.error(LOG_DOMAIN, LOG_TAG,
          'op=%{public}s event=error code=%{public}d message=%{public}s',
          request.operationId, error.code, error.message);
      });
      const profile: media.AVRecorderProfile = {
        audioBitrate: 112000,
        audioChannels: request.channelCount,
        audioCodec: media.CodecMimeType.AUDIO_AAC,
        audioSampleRate: request.sampleRateHz,
        fileFormat: media.ContainerFormatType.CFT_MPEG_4A
      };
      const config: media.AVRecorderConfig = {
        audioSourceType: media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC,
        profile: profile,
        url: 'fd://' + file.fd.toString()
      };
      stage = 'prepare-recorder';
      this.logStage(request.operationId, 'prepare-requested');
      await this.withTimeout(recorder.prepare(config), PREPARE_TIMEOUT_MS, stage);
      this.logStage(request.operationId, 'prepare-completed');
      const prepareError: number | undefined = this.recorderError(runtime);
      if (prepareError !== undefined) {
        throw new Error('AVRecorder error after prepare: ' + prepareError.toString());
      }
      stage = 'start-recorder';
      this.logStage(request.operationId, 'start-requested');
      await this.withTimeout(recorder.start(), START_TIMEOUT_MS, stage);
      this.logStage(request.operationId, 'start-completed');
      const startError: number | undefined = this.recorderError(runtime);
      if (startError !== undefined) {
        throw new Error('AVRecorder error after start: ' + startError.toString());
      }
      runtime.activeStartedAtMs = Date.now();
      this.runtime = runtime;
      return ResultFactory.success<CaptureSession>({
        sessionId: sessionId,
        operationId: request.operationId,
        startedAtMs: runtime.activeStartedAtMs
      });
    } catch (reason) {
      this.logFailure(request.operationId, stage, this.errorDetail(reason));
      await this.discard(recorder, file);
      return this.failure<CaptureSession>('prepareAudioCapture', request.operationId, reason);
    }
  }

  async pause(sessionId: string): Promise<AppResult<void>> {
    const runtime = this.session(sessionId);
    if (!runtime.ok) {
      return ResultFactory.failure<void>(runtime.error);
    }
    try {
      if (runtime.value.recorder.state !== 'started') {
        return this.invalidState<void>('pauseAudioCapture', runtime.value.request.operationId);
      }
      runtime.value.capturedMs += Date.now() - runtime.value.activeStartedAtMs;
      await runtime.value.recorder.pause();
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('pauseAudioCapture', runtime.value.request.operationId, reason);
    }
  }

  async resume(sessionId: string): Promise<AppResult<void>> {
    const runtime = this.session(sessionId);
    if (!runtime.ok) {
      return ResultFactory.failure<void>(runtime.error);
    }
    try {
      if (runtime.value.recorder.state !== 'paused') {
        return this.invalidState<void>('resumeAudioCapture', runtime.value.request.operationId);
      }
      await runtime.value.recorder.resume();
      runtime.value.activeStartedAtMs = Date.now();
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('resumeAudioCapture', runtime.value.request.operationId, reason);
    }
  }

  async flush(sessionId: string): Promise<AppResult<number>> {
    const runtime = this.session(sessionId);
    if (!runtime.ok) {
      return ResultFactory.failure<number>(runtime.error);
    }
    try {
      fileIo.fsyncSync(runtime.value.file.fd);
      return ResultFactory.success<number>(this.estimatedFrames(runtime.value));
    } catch (reason) {
      return this.failure<number>('flushAudioCapture', runtime.value.request.operationId, reason);
    }
  }

  async stop(sessionId: string): Promise<AppResult<CapturedDraft>> {
    const runtime = this.session(sessionId);
    if (!runtime.ok) {
      return ResultFactory.failure<CapturedDraft>(runtime.error);
    }
    try {
      if (runtime.value.recorder.state === 'started') {
        runtime.value.capturedMs += Date.now() - runtime.value.activeStartedAtMs;
      }
      if (runtime.value.recorder.state !== 'started' &&
        runtime.value.recorder.state !== 'paused') {
        return this.invalidState<CapturedDraft>('stopAudioCapture',
          runtime.value.request.operationId);
      }
      await runtime.value.recorder.stop();
      fileIo.fsyncSync(runtime.value.file.fd);
      const frames: number = this.estimatedFrames(runtime.value);
      await this.release(runtime.value);
      const path = this.paths.privatePath(runtime.value.request.projectId,
        runtime.value.request.staging.privateRelativePath);
      if (!path.ok) {
        return ResultFactory.failure<CapturedDraft>(path.error);
      }
      const stat = fileIo.statSync(path.value);
      this.runtime = undefined;
      return ResultFactory.success<CapturedDraft>({
        operationId: runtime.value.request.operationId,
        sessionId: runtime.value.sessionId,
        stagedRelativePath: runtime.value.request.staging.privateRelativePath,
        validFrameCount: frames,
        decodable: stat.size > 0 && runtime.value.lastErrorCode === undefined,
        interrupted: false
      });
    } catch (reason) {
      await this.discard(runtime.value.recorder, runtime.value.file);
      this.runtime = undefined;
      return this.failure<CapturedDraft>('stopAudioCapture',
        runtime.value.request.operationId, reason);
    }
  }

  async cancel(sessionId: string): Promise<AppResult<void>> {
    const runtime = this.session(sessionId);
    if (!runtime.ok) {
      return ResultFactory.failure<void>(runtime.error);
    }
    try {
      if (runtime.value.recorder.state === 'started' ||
        runtime.value.recorder.state === 'paused') {
        await runtime.value.recorder.stop();
      }
      await this.release(runtime.value);
      this.runtime = undefined;
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      await this.discard(runtime.value.recorder, runtime.value.file);
      this.runtime = undefined;
      return this.failure<void>('cancelAudioCapture', runtime.value.request.operationId, reason);
    }
  }

  private session(sessionId: string): AppResult<RecorderRuntime> {
    if (this.runtime === undefined || this.runtime.sessionId !== sessionId) {
      return applicationFailure<RecorderRuntime>('CAPTURE_SESSION_NOT_FOUND',
        'findCaptureSession', 'error_capture_session_not_found', true, 'RETRY');
    }
    return ResultFactory.success<RecorderRuntime>(this.runtime);
  }

  private estimatedFrames(runtime: RecorderRuntime): number {
    let durationMs: number = runtime.capturedMs;
    if (runtime.recorder.state === 'started') {
      durationMs += Date.now() - runtime.activeStartedAtMs;
    }
    return Math.floor(durationMs * runtime.request.sampleRateHz / 1000);
  }

  private async release(runtime: RecorderRuntime): Promise<void> {
    try {
      runtime.recorder.off('stateChange');
      runtime.recorder.off('error');
      await this.withTimeout(runtime.recorder.release(), RELEASE_TIMEOUT_MS,
        'release-recorder');
    } finally {
      fileIo.closeSync(runtime.file);
    }
  }

  private async discard(recorder?: media.AVRecorder, file?: fileIo.File): Promise<void> {
    if (recorder !== undefined) {
      try {
        recorder.off('stateChange');
        recorder.off('error');
      } catch (reason) {
      }
      try {
        await this.withTimeout(recorder.release(), RELEASE_TIMEOUT_MS, 'release-recorder');
      } catch (reason) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'cleanup=release detail=%{public}s',
          this.errorDetail(reason));
      }
    }
    if (file !== undefined) {
      try {
        fileIo.closeSync(file);
      } catch (reason) {
      }
    }
  }

  private withTimeout<T>(operation: Promise<T>, timeoutMs: number,
    stage: string): Promise<T> {
    return new Promise<T>((resolve: (value: T) => void,
      reject: (reason?: Object) => void): void => {
      let settled: boolean = false;
      const timer: number = setTimeout((): void => {
        if (!settled) {
          settled = true;
          reject(new Error('AVRecorder stage timed out: ' + stage));
        }
      }, timeoutMs);
      operation.then((value: T): void => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          resolve(value);
        }
      }).catch((reason: Object): void => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          reject(reason);
        }
      });
    });
  }

  private logStage(operationId: string, stage: string): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'op=%{public}s stage=%{public}s',
      operationId, stage);
  }

  private logFailure(operationId: string, stage: string, detail: string): void {
    hilog.error(LOG_DOMAIN, LOG_TAG,
      'op=%{public}s stage=%{public}s detail=%{public}s', operationId, stage, detail);
  }

  private recorderError(runtime: RecorderRuntime): number | undefined {
    return runtime.lastErrorCode;
  }

  private errorDetail(reason: Object): string {
    const error = reason as BusinessError;
    return Number.isSafeInteger(error.code) ? error.code.toString() :
      (reason instanceof Error ? reason.message : 'unknown_audio_capture_error');
  }

  private invalidState<T>(operation: string, operationId: string): AppResult<T> {
    return applicationFailure<T>('CAPTURE_STATE_INVALID', operation,
      'error_capture_state_invalid', true, 'RETRY', operationId);
  }

  private failure<T>(operation: string, operationId: string,
    reason: Object): AppResult<T> {
    return applicationFailure<T>('AUDIO_CAPTURE_FAILED', operation,
      'error_audio_capture_failed', true, 'RETRY', operationId,
      this.errorDetail(reason));
  }
}
