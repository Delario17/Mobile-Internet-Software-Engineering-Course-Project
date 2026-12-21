import { audio } from '@kit.AudioKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppError, AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  AssetCatalogPort,
  PlaybackSession,
  PreviewPort,
  PreviewRequest,
  SourceRangePreviewRequest
} from '../../../application/port/MediaPorts';
import { RenderAtom, RenderManifest } from '../../../domain/model/RenderModels';
import { ProjectPathResolver } from '../../persistence/PersistenceSupport';
import { NativePcmTimelineRenderer } from './NativePcmTimelineRenderer';

class AudioRendererPlaybackSession implements PlaybackSession {
  readonly sessionId: string;
  readonly revisionId?: string;

  private readonly renderer: audio.AudioRenderer;
  private readonly file: fileIo.File;
  private readonly totalFrames: number;
  private readonly sampleRateHz: number;
  private readonly channelCount: number;
  private positionBase: number = 0;
  private lastPosition: number = 0;
  private released: boolean = false;
  private endScheduled: boolean = false;
  private endTimer?: number;
  private progressTimer?: number;
  private progressObserver?: (positionFrame: number) => void;
  private endedObserver?: () => void;
  private errorObserver?: (error: AppError) => void;

  constructor(renderer: audio.AudioRenderer, file: fileIo.File, manifest: RenderManifest) {
    this.sessionId = 'playback-' + util.generateRandomUUID(true);
    this.revisionId = manifest.editRevisionId;
    this.renderer = renderer;
    this.file = file;
    this.totalFrames = manifest.totalOutputFrames;
    this.sampleRateHz = manifest.sampleRateHz;
    this.channelCount = manifest.channelCount;
    fileIo.lseek(this.file.fd, 44, fileIo.WhenceType.SEEK_SET);
    this.renderer.on('writeData', (data: ArrayBuffer): audio.AudioDataCallbackResult => {
      return this.writeData(data);
    });
    this.renderer.on('audioInterrupt', (event: audio.InterruptEvent): void => {
      this.handleInterrupt(event);
    });
  }

  currentPositionFrame(): number {
    if (this.released) {
      return this.lastPosition;
    }
    try {
      const timestamp: audio.AudioTimestampInfo = this.renderer.getAudioTimestampInfoSync();
      this.lastPosition = Math.min(this.totalFrames,
        this.positionBase + Math.max(0, timestamp.framePos));
    } catch (reason) {
    }
    return this.lastPosition;
  }

  async play(): Promise<AppResult<void>> {
    if (this.released) {
      return this.failure('PLAYBACK_SESSION_RELEASED', 'playPreview', false, 'NONE');
    }
    try {
      if (this.renderer.state === audio.AudioState.STATE_PREPARED ||
        this.renderer.state === audio.AudioState.STATE_PAUSED ||
        this.renderer.state === audio.AudioState.STATE_STOPPED) {
        await this.renderer.start();
      }
      this.startProgress();
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.systemFailure('playPreview', reason);
    }
  }

  async pause(): Promise<AppResult<void>> {
    if (this.released) {
      return this.failure('PLAYBACK_SESSION_RELEASED', 'pausePreview', false, 'NONE');
    }
    try {
      if (this.renderer.state === audio.AudioState.STATE_RUNNING) {
        await this.renderer.pause();
      }
      this.lastPosition = this.currentPositionFrame();
      this.stopProgress();
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.systemFailure('pausePreview', reason);
    }
  }

  async seek(positionFrame: number): Promise<AppResult<void>> {
    if (this.released) {
      return this.failure('PLAYBACK_SESSION_RELEASED', 'seekPreview', false, 'NONE');
    }
    if (!Number.isSafeInteger(positionFrame) || positionFrame < 0 ||
      positionFrame >= this.totalFrames) {
      return this.failure('PLAYBACK_SEEK_INVALID', 'seekPreview', false, 'NONE');
    }
    const resume: boolean = this.renderer.state === audio.AudioState.STATE_RUNNING;
    try {
      if (resume) {
        await this.renderer.pause();
      }
      if (this.renderer.state !== audio.AudioState.STATE_PREPARED) {
        await this.renderer.flush();
      }
      this.clearScheduledEnd();
      fileIo.lseek(this.file.fd, 44 + positionFrame * this.channelCount * 2,
        fileIo.WhenceType.SEEK_SET);
      this.positionBase = positionFrame;
      this.lastPosition = positionFrame;
      this.endScheduled = false;
      if (resume) {
        await this.renderer.start();
      }
      this.notifyProgress();
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.systemFailure('seekPreview', reason);
    }
  }

  async stop(): Promise<AppResult<void>> {
    if (this.released) {
      return ResultFactory.success<void>(undefined);
    }
    try {
      this.lastPosition = this.currentPositionFrame();
      this.stopProgress();
      this.clearScheduledEnd();
      this.renderer.off('writeData');
      this.renderer.off('audioInterrupt');
      if (this.renderer.state === audio.AudioState.STATE_RUNNING ||
        this.renderer.state === audio.AudioState.STATE_PAUSED) {
        await this.renderer.stop();
      }
      await this.renderer.release();
      fileIo.closeSync(this.file);
      this.released = true;
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      this.released = true;
      try {
        fileIo.closeSync(this.file);
      } catch (closeReason) {
      }
      return this.systemFailure('stopPreview', reason);
    }
  }

  onProgress(observer: (positionFrame: number) => void): void {
    this.progressObserver = observer;
  }

  onEnded(observer: () => void): void {
    this.endedObserver = observer;
  }

  onError(observer: (error: AppError) => void): void {
    this.errorObserver = observer;
  }

  private writeData(data: ArrayBuffer): audio.AudioDataCallbackResult {
    if (this.released || this.endScheduled) {
      return audio.AudioDataCallbackResult.INVALID;
    }
    try {
      const bytesPerFrame: number = this.channelCount * 2;
      const position: number = fileIo.lseek(this.file.fd, 0, fileIo.WhenceType.SEEK_CUR);
      const currentFrame: number = Math.floor((position - 44) / bytesPerFrame);
      const remainingFrames: number = Math.max(0, this.totalFrames - currentFrame);
      const requestedFrames: number = Math.floor(data.byteLength / bytesPerFrame);
      const readFrames: number = Math.min(remainingFrames, requestedFrames);
      new Uint8Array(data).fill(0);
      if (readFrames > 0) {
        const expectedBytes: number = readFrames * bytesPerFrame;
        const count: number = fileIo.readSync(this.file.fd, data, { length: expectedBytes });
        if (count !== expectedBytes) {
          this.scheduleFailure('PLAYBACK_PCM_TRUNCATED');
          return audio.AudioDataCallbackResult.INVALID;
        }
      }
      if (readFrames < requestedFrames || currentFrame + readFrames >= this.totalFrames) {
        this.scheduleNaturalEnd();
      }
      return audio.AudioDataCallbackResult.VALID;
    } catch (reason) {
      this.scheduleFailure('PLAYBACK_PCM_READ_FAILED');
      return audio.AudioDataCallbackResult.INVALID;
    }
  }

  private scheduleNaturalEnd(): void {
    if (this.endScheduled) {
      return;
    }
    this.endScheduled = true;
    this.endTimer = setTimeout((): void => {
      this.finishNaturally();
    }, 0);
  }

  private async finishNaturally(): Promise<void> {
    if (this.released) {
      return;
    }
    try {
      if (this.renderer.state === audio.AudioState.STATE_RUNNING) {
        await this.renderer.drain();
      }
    } catch (reason) {
      const failed = this.systemFailure('drainPreview', reason);
      if (!failed.ok && this.errorObserver !== undefined) {
        this.errorObserver(failed.error);
      }
      await this.stop();
      return;
    }
    const stopped = await this.stop();
    if (stopped.ok) {
      this.lastPosition = this.totalFrames;
      if (this.progressObserver !== undefined) {
        this.progressObserver(this.totalFrames);
      }
      if (this.endedObserver !== undefined) {
        this.endedObserver();
      }
    }
  }

  private scheduleFailure(code: string): void {
    if (this.endScheduled) {
      return;
    }
    this.endScheduled = true;
    setTimeout((): void => {
      const failed = this.failure(code, 'playPreview', true, 'RETRY');
      if (!failed.ok && this.errorObserver !== undefined) {
        this.errorObserver(failed.error);
      }
      this.stop();
    }, 0);
  }

  private handleInterrupt(event: audio.InterruptEvent): void {
    if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
      this.stopProgress();
    } else if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
      this.stop();
    }
  }

  private startProgress(): void {
    if (this.progressTimer !== undefined) {
      return;
    }
    this.progressTimer = setInterval((): void => {
      this.notifyProgress();
    }, 50);
  }

  private stopProgress(): void {
    if (this.progressTimer !== undefined) {
      clearInterval(this.progressTimer);
      this.progressTimer = undefined;
    }
  }

  private clearScheduledEnd(): void {
    if (this.endTimer !== undefined) {
      clearTimeout(this.endTimer);
      this.endTimer = undefined;
    }
    this.endScheduled = false;
  }

  private notifyProgress(): void {
    if (this.progressObserver !== undefined) {
      this.progressObserver(this.currentPositionFrame());
    }
  }

  private systemFailure(operation: string, reason: Object): AppResult<void> {
    const detail: string = reason instanceof Error ? reason.message : 'audio_renderer_error';
    return applicationFailure<void>('PCM_PLAYBACK_FAILED', operation,
      'error_pcm_playback_failed', true, 'RETRY', undefined, detail);
  }

  private failure(code: string, operation: string, recoverable: boolean,
    action: 'NONE' | 'RETRY'): AppResult<void> {
    return applicationFailure<void>(code, operation, 'error_' + code.toLowerCase(),
      recoverable, action);
  }
}

/** P1-FR-008/P1-FR-017: RenderManifest preview through API 20 AudioRenderer. */
export class HarmonyPcmPlaybackAdapter implements PreviewPort {
  private readonly assets: AssetCatalogPort;
  private readonly timeline: NativePcmTimelineRenderer;
  private readonly paths: ProjectPathResolver;

  constructor(assets: AssetCatalogPort, timeline: NativePcmTimelineRenderer,
    paths: ProjectPathResolver) {
    this.assets = assets;
    this.timeline = timeline;
    this.paths = paths;
  }

  async open(request: PreviewRequest,
    manifest?: RenderManifest): Promise<AppResult<PlaybackSession>> {
    const resolvedManifest = request.kind === 'SOURCE_RANGE' ?
      await this.sourceRangeManifest(request) : this.requireManifest(manifest);
    if (!resolvedManifest.ok) {
      return ResultFactory.failure<PlaybackSession>(resolvedManifest.error);
    }
    const selectedManifest = this.selectRequestedRange(request, resolvedManifest.value);
    if (!selectedManifest.ok) {
      return ResultFactory.failure<PlaybackSession>(selectedManifest.error);
    }
    const previewDirectory: string = this.paths.projectRoot(selectedManifest.value.projectId) +
      '/cache/preview';
    const relativePath: string = 'cache/preview/' +
      selectedManifest.value.manifestHash + '.wav';
    const output = this.paths.privatePath(selectedManifest.value.projectId, relativePath);
    if (!output.ok) {
      return ResultFactory.failure<PlaybackSession>(output.error);
    }

    try {
      if (!fileIo.accessSync(previewDirectory)) {
        fileIo.mkdirSync(previewDirectory, true);
      }
      const expectedBytes: number = 44 + selectedManifest.value.totalOutputFrames *
        selectedManifest.value.channelCount * 2;
      if (!fileIo.accessSync(output.value) || fileIo.statSync(output.value).size !== expectedBytes) {
        const rendered = await this.timeline.render(selectedManifest.value, output.value);
        if (!rendered.ok) {
          return ResultFactory.failure<PlaybackSession>(rendered.error);
        }
      }
      const file: fileIo.File = fileIo.openSync(output.value, fileIo.OpenMode.READ_ONLY);
      try {
        const renderer: audio.AudioRenderer = await audio.createAudioRenderer({
          streamInfo: {
            samplingRate: selectedManifest.value.sampleRateHz,
            channels: selectedManifest.value.channelCount === 1 ?
              audio.AudioChannel.CHANNEL_1 : audio.AudioChannel.CHANNEL_2,
            sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
            encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
          },
          rendererInfo: {
            usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK,
            rendererFlags: 0
          }
        });
        return ResultFactory.success<PlaybackSession>(
          new AudioRendererPlaybackSession(renderer, file, selectedManifest.value));
      } catch (reason) {
        fileIo.closeSync(file);
        const detail: string = reason instanceof Error ? reason.message :
          'audio_renderer_create_error';
        return applicationFailure<PlaybackSession>('PCM_PLAYBACK_OPEN_FAILED',
          'createAudioRenderer', 'error_pcm_playback_open_failed', true, 'RETRY',
          undefined, detail);
      }
    } catch (reason) {
      const detail: string = reason instanceof Error ? reason.message : 'audio_renderer_error';
      return applicationFailure<PlaybackSession>('PCM_PLAYBACK_OPEN_FAILED',
        'openPreview', 'error_pcm_playback_open_failed', true, 'RETRY', undefined, detail);
    }
  }

  private requireManifest(manifest?: RenderManifest): AppResult<RenderManifest> {
    return manifest === undefined ? applicationFailure<RenderManifest>(
      'RENDER_MANIFEST_REQUIRED', 'openPreview', 'error_render_manifest_required',
      false, 'NONE') : ResultFactory.success<RenderManifest>(manifest);
  }

  private selectRequestedRange(request: PreviewRequest,
    manifest: RenderManifest): AppResult<RenderManifest> {
    if (request.kind === 'SOURCE_RANGE' ||
      (request.kind === 'OUTPUT' && request.segmentId === undefined)) {
      return ResultFactory.success<RenderManifest>(manifest);
    }
    const targetId: string | undefined = request.segmentId;
    if (targetId === undefined) {
      return ResultFactory.success<RenderManifest>(manifest);
    }
    const owners: Array<string> = [];
    for (let index: number = 0; index < manifest.atoms.length; index++) {
      const owner: string | undefined = manifest.atoms[index].ownerSegmentId;
      if (owner !== undefined && owners.indexOf(owner) < 0) {
        owners.push(owner);
      }
    }
    const targetIndex: number = owners.indexOf(targetId);
    if (targetIndex < 0) {
      return applicationFailure<RenderManifest>('PLAYBACK_SEGMENT_NOT_FOUND',
        'selectPreviewRange', 'error_playback_segment_not_found', true, 'RETRY');
    }
    const startOwnerIndex: number = request.includePrevious ?
      Math.max(0, targetIndex - 1) : targetIndex;
    const endOwnerIndex: number = request.includeNext ?
      Math.min(owners.length - 1, targetIndex + 1) : targetIndex;
    const includedOwners: Array<string> = owners.slice(startOwnerIndex, endOwnerIndex + 1);
    let firstAtom: number = -1;
    let lastAtom: number = -1;
    for (let index: number = 0; index < manifest.atoms.length; index++) {
      const owner: string | undefined = manifest.atoms[index].ownerSegmentId;
      if (owner !== undefined && includedOwners.indexOf(owner) >= 0) {
        if (firstAtom < 0) {
          firstAtom = index;
        }
        lastAtom = index;
      }
    }
    if (firstAtom < 0 || lastAtom < firstAtom) {
      return applicationFailure<RenderManifest>('PLAYBACK_RANGE_EMPTY',
        'selectPreviewRange', 'error_playback_range_empty', true, 'RETRY');
    }
    const atoms: Array<RenderAtom> = [];
    let outputStart: number = 0;
    for (let index: number = firstAtom; index <= lastAtom; index++) {
      const source: RenderAtom = manifest.atoms[index];
      atoms.push({
        atomId: source.atomId,
        kind: source.kind,
        assetId: source.assetId,
        assetFrameRange: source.assetFrameRange,
        ownerSegmentId: source.ownerSegmentId,
        outputStartFrame: outputStart,
        outputFrameCount: source.outputFrameCount,
        gainDb: source.gainDb,
        fadeInFrames: source.fadeInFrames,
        fadeOutFrames: source.fadeOutFrames
      });
      outputStart += source.outputFrameCount;
    }
    return ResultFactory.success<RenderManifest>({
      projectId: manifest.projectId,
      editRevisionId: manifest.editRevisionId,
      sourceContentHash: manifest.sourceContentHash,
      compilerVersion: manifest.compilerVersion,
      dspProfileVersion: manifest.dspProfileVersion,
      sampleRateHz: manifest.sampleRateHz,
      channelCount: manifest.channelCount,
      sampleFormat: manifest.sampleFormat,
      atoms: atoms,
      totalOutputFrames: outputStart,
      manifestHash: manifest.manifestHash + '-slice-' + firstAtom.toString() + '-' +
        lastAtom.toString()
    });
  }

  private async sourceRangeManifest(
    request: SourceRangePreviewRequest): Promise<AppResult<RenderManifest>> {
    const loaded = await this.assets.getAsset(request.projectId, request.assetId);
    if (!loaded.ok) {
      return ResultFactory.failure<RenderManifest>(loaded.error);
    }
    if (!Number.isSafeInteger(request.range.startFrame) ||
      !Number.isSafeInteger(request.range.endFrame) || request.range.startFrame < 0 ||
      request.range.endFrame <= request.range.startFrame ||
      request.range.endFrame > loaded.value.nativeFrameCount) {
      return applicationFailure<RenderManifest>('PLAYBACK_RANGE_INVALID',
        'openSourceRangePreview', 'error_playback_range_invalid', false, 'NONE');
    }
    const frameCount: number = request.range.endFrame - request.range.startFrame;
    const hash: string = loaded.value.contentHash + '-' + request.range.startFrame.toString() +
      '-' + request.range.endFrame.toString();
    return ResultFactory.success<RenderManifest>({
      projectId: request.projectId,
      editRevisionId: 'source-range',
      sourceContentHash: loaded.value.contentHash,
      compilerVersion: 1,
      dspProfileVersion: 1,
      sampleRateHz: loaded.value.sampleRateHz,
      channelCount: loaded.value.channelCount === 2 ? 2 : 1,
      sampleFormat: 'S16LE',
      atoms: [{
        atomId: 'source-range',
        kind: 'AUDIO',
        assetId: loaded.value.assetId,
        assetFrameRange: request.range,
        outputStartFrame: 0,
        outputFrameCount: frameCount,
        gainDb: 0,
        fadeInFrames: 0,
        fadeOutFrames: 0
      }],
      totalOutputFrames: frameCount,
      manifestHash: hash
    });
  }
}
