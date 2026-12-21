import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { AppResult, ResultFactory } from '../../../common';
import { ProjectId } from '../../../domain/model/CoreTypes';
import { applicationFailure } from '../../../application/ApplicationError';
import { AudioProbePort, AudioProbeResult } from '../../../application/port/MediaPorts';
import { ProjectPathResolver } from '../../persistence/PersistenceSupport';

/** Uses the API 20 AVMetadataExtractor contract to validate a private audio asset. */
export class HarmonyAudioProbeAdapter implements AudioProbePort {
  private readonly paths: ProjectPathResolver;

  constructor(paths: ProjectPathResolver) {
    this.paths = paths;
  }

  async probe(projectId: ProjectId,
    privateRelativePath: string): Promise<AppResult<AudioProbeResult>> {
    const resolved = this.paths.privatePath(projectId, privateRelativePath);
    if (!resolved.ok) {
      return ResultFactory.failure<AudioProbeResult>(resolved.error);
    }

    let input: fileIo.File | undefined = undefined;
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      input = fileIo.openSync(resolved.value, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(resolved.value);
      if (stat.size <= 0) {
        return this.invalid('AUDIO_FILE_EMPTY');
      }

      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: input.fd, offset: 0, length: stat.size };
      const metadata: media.AVMetadata = await extractor.fetchMetadata();
      const audioTrack: media.MediaDescription | undefined = this.findAudioTrack(metadata);
      if (audioTrack === undefined) {
        return this.invalid('AUDIO_TRACK_MISSING');
      }

      const sampleRate: number | undefined = this.numberValue(audioTrack,
        media.MediaDescriptionKey.MD_KEY_AUD_SAMPLE_RATE);
      const channelCount: number | undefined = this.numberValue(audioTrack,
        media.MediaDescriptionKey.MD_KEY_AUD_CHANNEL_COUNT);
      const durationMs: number | undefined = this.durationMs(metadata, audioTrack);
      const codec: string | undefined = this.stringValue(audioTrack,
        media.MediaDescriptionKey.MD_KEY_CODEC_MIME);
      if (sampleRate === undefined || sampleRate <= 0 ||
        channelCount === undefined || channelCount <= 0 ||
        durationMs === undefined || durationMs <= 0 ||
        codec === undefined || codec.length === 0) {
        return this.invalid('AUDIO_METADATA_INCOMPLETE');
      }

      const durationUs: number = Math.floor(durationMs * 1000);
      const nativeFrameCount: number = Math.floor(durationUs * sampleRate / 1000000);
      if (!Number.isSafeInteger(durationUs) || !Number.isSafeInteger(nativeFrameCount) ||
        nativeFrameCount <= 0) {
        return this.invalid('AUDIO_DURATION_INVALID');
      }
      return ResultFactory.success<AudioProbeResult>({
        durationUs: durationUs,
        nativeFrameCount: nativeFrameCount,
        sampleRateHz: sampleRate,
        channelCount: channelCount,
        codec: codec,
        container: metadata.mimeType === undefined ? codec : metadata.mimeType,
        byteLength: stat.size,
        hasAudioTrack: true,
        decodable: true
      });
    } catch (reason) {
      const error = reason as BusinessError;
      return applicationFailure<AudioProbeResult>('AUDIO_PROBE_FAILED', 'probeAudio',
        'error_audio_probe_failed', true, 'RESELECT', undefined, error.code.toString());
    } finally {
      if (extractor !== undefined) {
        await extractor.release();
      }
      if (input !== undefined) {
        fileIo.closeSync(input);
      }
    }
  }

  private findAudioTrack(metadata: media.AVMetadata): media.MediaDescription | undefined {
    const tracks: Array<media.MediaDescription> = metadata.tracks === undefined ? [] :
      metadata.tracks;
    for (let index: number = 0; index < tracks.length; index++) {
      const type: number | undefined = this.numberValue(tracks[index],
        media.MediaDescriptionKey.MD_KEY_TRACK_TYPE);
      if (type === media.MediaType.MEDIA_TYPE_AUD) {
        return tracks[index];
      }
      const codec: string | undefined = this.stringValue(tracks[index],
        media.MediaDescriptionKey.MD_KEY_CODEC_MIME);
      if (codec !== undefined && codec.startsWith('audio/')) {
        return tracks[index];
      }
    }
    return undefined;
  }

  private durationMs(metadata: media.AVMetadata,
    track: media.MediaDescription): number | undefined {
    const trackDuration: number | undefined = this.numberValue(track,
      media.MediaDescriptionKey.MD_KEY_DURATION);
    if (trackDuration !== undefined) {
      return trackDuration;
    }
    if (metadata.duration === undefined) {
      return undefined;
    }
    const parsed: number = Number.parseInt(metadata.duration);
    return Number.isFinite(parsed) ? parsed : undefined;
  }

  private numberValue(description: media.MediaDescription,
    key: string): number | undefined {
    const value: Object | undefined = description[key];
    return typeof value === 'number' ? value as number : undefined;
  }

  private stringValue(description: media.MediaDescription,
    key: string): string | undefined {
    const value: Object | undefined = description[key];
    return typeof value === 'string' ? value as string : undefined;
  }

  private invalid(cause: string): AppResult<AudioProbeResult> {
    return applicationFailure<AudioProbeResult>('AUDIO_FILE_INVALID', 'probeAudio',
      'error_audio_file_invalid', true, 'RESELECT', undefined, cause);
  }
}
