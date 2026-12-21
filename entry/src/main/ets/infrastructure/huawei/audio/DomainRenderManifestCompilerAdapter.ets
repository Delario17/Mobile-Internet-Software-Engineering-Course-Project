import { AppResult, ResultFactory } from '../../../common';
import { ProjectId } from '../../../domain/model/CoreTypes';
import { ProjectEditRevision } from '../../../domain/model/EditModels';
import { AudioAsset } from '../../../domain/model/ProjectModels';
import { OutputAudioFormat, RenderManifest } from '../../../domain/model/RenderModels';
import { RenderPlanCompiler } from '../../../domain/service/RenderPlanCompiler';
import {
  AssetCatalogPort,
  RenderManifestCompilerPort
} from '../../../application/port/MediaPorts';

export class DomainRenderManifestCompilerAdapter implements RenderManifestCompilerPort {
  private readonly assets: AssetCatalogPort;
  private readonly compiler: RenderPlanCompiler;

  constructor(assets: AssetCatalogPort, compiler: RenderPlanCompiler) {
    this.assets = assets;
    this.compiler = compiler;
  }

  async compile(projectId: ProjectId, revision: ProjectEditRevision,
    mode: 'PREVIEW' | 'EXPORT',
    format?: OutputAudioFormat): Promise<AppResult<RenderManifest>> {
    const loaded = await this.loadAssets(projectId, revision);
    if (!loaded.ok) {
      return ResultFactory.failure<RenderManifest>(loaded.error);
    }
    const source: AudioAsset = loaded.value[0];
    const output: OutputAudioFormat = format === undefined ? {
      sampleRateHz: source.sampleRateHz,
      channelCount: source.channelCount === 2 ? 2 : 1,
      sampleFormat: 'S16LE'
    } : format;
    return this.compiler.compile(revision, loaded.value, output, mode);
  }

  private async loadAssets(projectId: ProjectId,
    revision: ProjectEditRevision): Promise<AppResult<Array<AudioAsset>>> {
    const ids: Array<string> = [revision.sourceAssetId];
    for (let index: number = 0; index < revision.takes.length; index++) {
      const id: string = revision.takes[index].rawAssetId;
      if (ids.indexOf(id) < 0) {
        ids.push(id);
      }
    }
    const assets: Array<AudioAsset> = [];
    for (let index: number = 0; index < ids.length; index++) {
      const loaded = await this.assets.getAsset(projectId, ids[index]);
      if (!loaded.ok) {
        return ResultFactory.failure<Array<AudioAsset>>(loaded.error);
      }
      assets.push(loaded.value);
    }
    return ResultFactory.success<Array<AudioAsset>>(assets);
  }
}
