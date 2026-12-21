import { AppResult, ResultFactory } from '../../common';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { AssetCatalogPort } from '../../application/port/MediaPorts';
import { JsonCodec, PrivateFileSystem, ProjectPathResolver } from './PersistenceSupport';

export class FileAssetCatalog implements AssetCatalogPort {
  private readonly fs: PrivateFileSystem;
  private readonly paths: ProjectPathResolver;
  private readonly codec: JsonCodec<AudioAsset>;

  constructor(fs: PrivateFileSystem, paths: ProjectPathResolver,
    codec: JsonCodec<AudioAsset>) {
    this.fs = fs;
    this.paths = paths;
    this.codec = codec;
  }

  async getAsset(projectId: string, assetId: string): Promise<AppResult<AudioAsset>> {
    const text = this.fs.readText(this.path(projectId, assetId));
    return text.ok ? this.codec.decode(text.value) : ResultFactory.failure<AudioAsset>(text.error);
  }

  async saveAsset(projectId: string, asset: AudioAsset): Promise<AppResult<AudioAsset>> {
    const encoded = this.codec.encode(asset);
    if (!encoded.ok) {
      return ResultFactory.failure<AudioAsset>(encoded.error);
    }
    const written = this.fs.writeTextAtomically(this.path(projectId, asset.assetId),
      encoded.value);
    return written.ok ? ResultFactory.success<AudioAsset>(asset) :
      ResultFactory.failure<AudioAsset>(written.error);
  }

  private path(projectId: string, assetId: string): string {
    return this.paths.projectRoot(projectId) + '/asset-catalog/asset-' + assetId + '.json';
  }
}
