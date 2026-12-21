import { fileIo } from '@kit.CoreFileKit';
import { AppResult, ResultFactory } from '../../../common';
import { CancellationToken, OperationProgress } from '../../../domain/model/CoreTypes';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  AudioRenderPort,
  RenderedAudio,
  RenderExportRequest
} from '../../../application/port/MediaPorts';
import { ContentHashPort } from '../../../application/port/RuntimePorts';
import { ProjectPathResolver } from '../../persistence/PersistenceSupport';
import { NativePcmTimelineRenderer } from './NativePcmTimelineRenderer';

/** P1-FR-016/P1-FR-018: deterministic offline WAV export from RenderManifest. */
export class HarmonyAudioRenderAdapter implements AudioRenderPort {
  private readonly timeline: NativePcmTimelineRenderer;
  private readonly paths: ProjectPathResolver;
  private readonly hashes: ContentHashPort;

  constructor(timeline: NativePcmTimelineRenderer, paths: ProjectPathResolver,
    hashes: ContentHashPort) {
    this.timeline = timeline;
    this.paths = paths;
    this.hashes = hashes;
  }

  async export(request: RenderExportRequest,
    observer: (progress: OperationProgress) => void,
    cancellation: CancellationToken): Promise<AppResult<RenderedAudio>> {
    if (cancellation.cancelled) {
      return this.cancelled(request.operationId);
    }
    if (request.format.sampleFormat !== 'S16LE' ||
      request.format.sampleRateHz !== request.manifest.sampleRateHz ||
      request.format.channelCount !== request.manifest.channelCount) {
      return applicationFailure<RenderedAudio>('RENDER_FORMAT_MISMATCH',
        'renderExport', 'error_render_format_mismatch', false, 'NONE', request.operationId);
    }
    const output = this.paths.privatePath(request.projectId,
      request.staging.privateRelativePath);
    if (!output.ok) {
      return ResultFactory.failure<RenderedAudio>(output.error);
    }
    observer({
      operationId: request.operationId,
      stage: 'NORMALIZE_AND_RENDER',
      completedUnits: 0,
      totalUnits: request.manifest.totalOutputFrames,
      messageKey: 'progress_audio_render'
    });
    const rendered = await this.timeline.render(request.manifest, output.value);
    if (!rendered.ok) {
      return ResultFactory.failure<RenderedAudio>(rendered.error);
    }
    if (cancellation.cancelled) {
      try {
        if (fileIo.accessSync(output.value)) {
          fileIo.unlinkSync(output.value);
        }
      } catch (reason) {
      }
      return this.cancelled(request.operationId);
    }
    const contentHash = await this.hashes.hashPrivateFile(request.projectId,
      request.staging.privateRelativePath, 'hashRenderedAudio');
    if (!contentHash.ok) {
      return ResultFactory.failure<RenderedAudio>(contentHash.error);
    }
    observer({
      operationId: request.operationId,
      stage: 'COMPLETED',
      completedUnits: rendered.value.frameCount,
      totalUnits: request.manifest.totalOutputFrames,
      messageKey: 'progress_audio_render_complete'
    });
    return ResultFactory.success<RenderedAudio>({
      stagedRelativePath: request.staging.privateRelativePath,
      outputFrameCount: rendered.value.frameCount,
      outputContentHash: contentHash.value,
      byteLength: rendered.value.byteLength
    });
  }

  private cancelled(operationId: string): AppResult<RenderedAudio> {
    return applicationFailure<RenderedAudio>('OPERATION_CANCELLED',
      'renderExport', 'error_operation_cancelled', true, 'RETRY', operationId);
  }
}
