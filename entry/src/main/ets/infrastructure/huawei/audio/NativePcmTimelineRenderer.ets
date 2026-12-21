import {
  renderWav,
  RenderWavAtom,
  RenderWavRequest,
  RenderWavResult
} from 'libaudiopatch_media.so';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import { AssetCatalogPort } from '../../../application/port/MediaPorts';
import { RenderAtom, RenderManifest } from '../../../domain/model/RenderModels';
import { AudioAsset } from '../../../domain/model/ProjectModels';
import { NativePcmNormalizer, NormalizedPcmAsset } from './NativePcmNormalizer';

export interface PcmTimelineRenderResult {
  frameCount: number;
  byteLength: number;
}

interface PreparedAsset {
  asset: AudioAsset;
  pcm: NormalizedPcmAsset;
}

/** Applies the RenderManifest once for both preview and export. */
export class NativePcmTimelineRenderer {
  private readonly assets: AssetCatalogPort;
  private readonly normalizer: NativePcmNormalizer;

  constructor(assets: AssetCatalogPort, normalizer: NativePcmNormalizer) {
    this.assets = assets;
    this.normalizer = normalizer;
  }

  async render(manifest: RenderManifest,
    absoluteOutputPath: string): Promise<AppResult<PcmTimelineRenderResult>> {
    if (manifest.sampleFormat !== 'S16LE' ||
      (manifest.channelCount !== 1 && manifest.channelCount !== 2) ||
      manifest.sampleRateHz < 8000 || manifest.sampleRateHz > 384000 ||
      manifest.atoms.length === 0 || manifest.totalOutputFrames <= 0) {
      return applicationFailure<PcmTimelineRenderResult>('RENDER_FORMAT_UNSUPPORTED',
        'renderPcmTimeline', 'error_render_format_unsupported', false, 'NONE');
    }
    const prepared: Array<PreparedAsset> = [];
    const nativeAtoms: Array<RenderWavAtom> = [];
    for (let index: number = 0; index < manifest.atoms.length; index++) {
      const atom: RenderAtom = manifest.atoms[index];
      if (atom.kind === 'SILENCE') {
        nativeAtoms.push(this.silenceAtom(atom));
        continue;
      }
      if (atom.assetId === undefined || atom.assetFrameRange === undefined) {
        return applicationFailure<PcmTimelineRenderResult>('RENDER_ATOM_INVALID',
          'renderPcmTimeline', 'error_render_atom_invalid', false, 'NONE');
      }
      const assetResult = await this.preparedAsset(manifest, atom.assetId, prepared);
      if (!assetResult.ok) {
        return ResultFactory.failure<PcmTimelineRenderResult>(assetResult.error);
      }
      const mappedStart: number = Math.floor(atom.assetFrameRange.startFrame *
        manifest.sampleRateHz / assetResult.value.asset.sampleRateHz);
      const mappedEnd: number = mappedStart + atom.outputFrameCount;
      if (!Number.isSafeInteger(mappedStart) || !Number.isSafeInteger(mappedEnd) ||
        mappedStart < 0 || mappedEnd > assetResult.value.pcm.frameCount) {
        return applicationFailure<PcmTimelineRenderResult>('RENDER_RANGE_OUT_OF_BOUNDS',
          'renderPcmTimeline', 'error_render_range_out_of_bounds', true, 'RETURN_TO_EDITOR');
      }
      nativeAtoms.push({
        kind: 'AUDIO',
        pcmPath: assetResult.value.pcm.absolutePath,
        inputSampleRateHz: manifest.sampleRateHz,
        sourceStartFrame: mappedStart,
        sourceEndFrame: mappedEnd,
        outputFrameCount: atom.outputFrameCount,
        gainDb: atom.gainDb,
        fadeInFrames: atom.fadeInFrames,
        fadeOutFrames: atom.fadeOutFrames
      });
    }

    const nativeRequest: RenderWavRequest = {
      outputPath: absoluteOutputPath,
      sampleRateHz: manifest.sampleRateHz,
      channelCount: manifest.channelCount,
      atoms: nativeAtoms
    };
    try {
      const nativeResult: RenderWavResult = await renderWav(nativeRequest);
      if (nativeResult.frameCount !== manifest.totalOutputFrames ||
        nativeResult.byteLength !== 44 + nativeResult.frameCount * manifest.channelCount * 2) {
        return applicationFailure<PcmTimelineRenderResult>('RENDER_RESULT_INVALID',
          'renderPcmTimeline', 'error_render_result_invalid', true, 'RETRY');
      }
      return ResultFactory.success<PcmTimelineRenderResult>({
        frameCount: nativeResult.frameCount,
        byteLength: nativeResult.byteLength
      });
    } catch (reason) {
      const detail: string = reason instanceof Error ? reason.message : 'native_media_error';
      return applicationFailure<PcmTimelineRenderResult>('AUDIO_RENDER_FAILED',
        'renderPcmTimeline', 'error_audio_render_failed', true, 'RETRY', undefined, detail);
    }
  }

  private silenceAtom(atom: RenderAtom): RenderWavAtom {
    return {
      kind: 'SILENCE',
      outputFrameCount: atom.outputFrameCount,
      gainDb: 0,
      fadeInFrames: 0,
      fadeOutFrames: 0
    };
  }

  private async preparedAsset(manifest: RenderManifest, assetId: string,
    prepared: Array<PreparedAsset>): Promise<AppResult<PreparedAsset>> {
    for (let index: number = 0; index < prepared.length; index++) {
      if (prepared[index].asset.assetId === assetId) {
        return ResultFactory.success<PreparedAsset>(prepared[index]);
      }
    }
    const asset = await this.assets.getAsset(manifest.projectId, assetId);
    if (!asset.ok) {
      return ResultFactory.failure<PreparedAsset>(asset.error);
    }
    const pcm = await this.normalizer.normalize(manifest.projectId, asset.value,
      manifest.sampleRateHz, manifest.channelCount);
    if (!pcm.ok) {
      return ResultFactory.failure<PreparedAsset>(pcm.error);
    }
    const value: PreparedAsset = { asset: asset.value, pcm: pcm.value };
    prepared.push(value);
    return ResultFactory.success<PreparedAsset>(value);
  }
}
