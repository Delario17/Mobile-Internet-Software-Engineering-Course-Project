import { fileIo } from '@kit.CoreFileKit';
import {
  decodeToPcm,
  DecodePcmResult
} from 'libaudiopatch_media.so';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import { AudioAsset } from '../../../domain/model/ProjectModels';
import { ProjectPathResolver } from '../../persistence/PersistenceSupport';

export interface NormalizedPcmAsset {
  projectId: string;
  sourceAssetId: string;
  absolutePath: string;
  privateRelativePath: string;
  sampleRateHz: number;
  channelCount: number;
  sampleFormat: 'S16LE';
  frameCount: number;
  byteLength: number;
  sourceSampleRateHz: number;
}

export interface PcmFrameChunk {
  data: ArrayBuffer;
  startFrame: number;
  frameCount: number;
  endOfStream: boolean;
}

interface PcmNormalizationJob {
  key: string;
  promise: Promise<AppResult<NormalizedPcmAsset>>;
}

/**
 * Shared API 20 media foundation for speech, preview and export.
 *
 * Compressed assets are decoded with AVSource, AVDemuxer and AudioCodec in the
 * native worker. The committed cache is immutable S16LE PCM and is addressed by
 * the source content hash plus its target format.
 */
export class NativePcmNormalizer {
  private readonly paths: ProjectPathResolver;
  private readonly jobs: Array<PcmNormalizationJob> = [];

  constructor(paths: ProjectPathResolver) {
    this.paths = paths;
  }

  normalize(projectId: string, asset: AudioAsset, targetSampleRateHz: number,
    targetChannelCount: number): Promise<AppResult<NormalizedPcmAsset>> {
    const key: string = projectId + '|' + asset.contentHash + '|' +
      targetSampleRateHz.toString() + '|' + targetChannelCount.toString();
    const active: PcmNormalizationJob | undefined = this.findJob(key);
    if (active !== undefined) {
      return active.promise;
    }
    const promise: Promise<AppResult<NormalizedPcmAsset>> = this.normalizeOnce(projectId,
      asset, targetSampleRateHz, targetChannelCount);
    const job: PcmNormalizationJob = { key: key, promise: promise };
    this.jobs.push(job);
    promise.finally((): void => {
      const index: number = this.jobs.indexOf(job);
      if (index >= 0) {
        this.jobs.splice(index, 1);
      }
    });
    return promise;
  }

  readFrames(asset: NormalizedPcmAsset, startFrame: number,
    maximumFrameCount: number): AppResult<PcmFrameChunk> {
    if (!Number.isSafeInteger(startFrame) || !Number.isSafeInteger(maximumFrameCount) ||
      startFrame < 0 || startFrame > asset.frameCount || maximumFrameCount <= 0) {
      return applicationFailure<PcmFrameChunk>('PCM_RANGE_INVALID', 'readPcmFrames',
        'error_pcm_range_invalid', false, 'NONE');
    }
    const frameCount: number = Math.min(maximumFrameCount, asset.frameCount - startFrame);
    const byteCount: number = frameCount * asset.channelCount * 2;
    const buffer: ArrayBuffer = new ArrayBuffer(byteCount);
    let input: fileIo.File | undefined = undefined;
    try {
      input = fileIo.openSync(asset.absolutePath, fileIo.OpenMode.READ_ONLY);
      const count: number = byteCount === 0 ? 0 : fileIo.readSync(input.fd, buffer, {
        offset: startFrame * asset.channelCount * 2,
        length: byteCount
      });
      if (count !== byteCount) {
        return applicationFailure<PcmFrameChunk>('PCM_CACHE_TRUNCATED', 'readPcmFrames',
          'error_pcm_cache_truncated', true, 'RETRY');
      }
      return ResultFactory.success<PcmFrameChunk>({
        data: buffer,
        startFrame: startFrame,
        frameCount: frameCount,
        endOfStream: startFrame + frameCount >= asset.frameCount
      });
    } catch (reason) {
      return this.failure<PcmFrameChunk>('PCM_READ_FAILED', 'readPcmFrames', reason);
    } finally {
      if (input !== undefined) {
        fileIo.closeSync(input);
      }
    }
  }

  private async normalizeOnce(projectId: string, asset: AudioAsset,
    targetSampleRateHz: number,
    targetChannelCount: number): Promise<AppResult<NormalizedPcmAsset>> {
    if (!Number.isSafeInteger(targetSampleRateHz) || targetSampleRateHz < 8000 ||
      targetSampleRateHz > 384000 ||
      (targetChannelCount !== 1 && targetChannelCount !== 2) ||
      !/^[a-fA-F0-9]+$/.test(asset.contentHash)) {
      return applicationFailure<NormalizedPcmAsset>('PCM_FORMAT_INVALID',
        'normalizePcm', 'error_pcm_format_invalid', false, 'NONE');
    }
    const input = this.paths.privatePath(projectId, asset.privateRelativePath);
    if (!input.ok) {
      return ResultFactory.failure<NormalizedPcmAsset>(input.error);
    }
    const relativePath: string = 'cache/pcm/' + asset.contentHash.toLowerCase() + '-' +
      targetSampleRateHz.toString() + '-' + targetChannelCount.toString() + '.s16le';
    const output = this.paths.privatePath(projectId, relativePath);
    if (!output.ok) {
      return ResultFactory.failure<NormalizedPcmAsset>(output.error);
    }
    try {
      const cacheDirectory: string = this.paths.projectRoot(projectId) + '/cache/pcm';
      if (!fileIo.accessSync(cacheDirectory)) {
        fileIo.mkdirSync(cacheDirectory, true);
      }
      if (fileIo.accessSync(output.value)) {
        const stat = fileIo.statSync(output.value);
        const frameBytes: number = targetChannelCount * 2;
        if (stat.size > 0 && stat.size % frameBytes === 0) {
          return ResultFactory.success<NormalizedPcmAsset>(this.descriptor(projectId,
            asset, output.value, relativePath, targetSampleRateHz,
            targetChannelCount, stat.size / frameBytes, stat.size));
        }
        fileIo.unlinkSync(output.value);
      }
      const decoded: DecodePcmResult = await decodeToPcm(input.value, output.value,
        targetSampleRateHz, targetChannelCount);
      if (decoded.sampleRateHz !== targetSampleRateHz ||
        decoded.channelCount !== targetChannelCount || decoded.frameCount <= 0 ||
        decoded.byteLength !== decoded.frameCount * decoded.channelCount * 2) {
        return applicationFailure<NormalizedPcmAsset>('PCM_DECODE_RESULT_INVALID',
          'normalizePcm', 'error_pcm_decode_result_invalid', true, 'RETRY');
      }
      return ResultFactory.success<NormalizedPcmAsset>(this.descriptor(projectId,
        asset, output.value, relativePath, decoded.sampleRateHz, decoded.channelCount,
        decoded.frameCount, decoded.byteLength));
    } catch (reason) {
      return this.failure<NormalizedPcmAsset>('PCM_DECODE_FAILED', 'normalizePcm', reason);
    }
  }

  private descriptor(projectId: string, asset: AudioAsset, absolutePath: string,
    relativePath: string, sampleRateHz: number, channelCount: number,
    frameCount: number, byteLength: number): NormalizedPcmAsset {
    return {
      projectId: projectId,
      sourceAssetId: asset.assetId,
      absolutePath: absolutePath,
      privateRelativePath: relativePath,
      sampleRateHz: sampleRateHz,
      channelCount: channelCount,
      sampleFormat: 'S16LE',
      frameCount: frameCount,
      byteLength: byteLength,
      sourceSampleRateHz: asset.sampleRateHz
    };
  }

  private findJob(key: string): PcmNormalizationJob | undefined {
    for (let index: number = 0; index < this.jobs.length; index++) {
      if (this.jobs[index].key === key) {
        return this.jobs[index];
      }
    }
    return undefined;
  }

  private failure<T>(code: string, operation: string, reason: Object): AppResult<T> {
    const detail: string = reason instanceof Error ? reason.message : 'native_media_error';
    return applicationFailure<T>(code, operation, 'error_' + code.toLowerCase(),
      true, 'RETRY', undefined, detail);
  }
}
