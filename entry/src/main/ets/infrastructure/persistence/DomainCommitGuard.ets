import { AppResult, ResultFactory } from '../../common';
import { ProjectId } from '../../domain/model/CoreTypes';
import { ProjectEditRevision } from '../../domain/model/EditModels';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { RevisionValidator } from '../../domain/service/RevisionValidator';
import { AssetCatalogPort } from '../../application/port/MediaPorts';
import { RevisionCommitGuard } from './AppendOnlyRevisionStore';

export class DomainCommitGuard implements RevisionCommitGuard {
  private readonly assets: AssetCatalogPort;
  private readonly validator: RevisionValidator;

  constructor(assets: AssetCatalogPort, validator: RevisionValidator) {
    this.assets = assets;
    this.validator = validator;
  }

  async validate(projectId: ProjectId,
    revision: ProjectEditRevision): Promise<AppResult<void>> {
    const loaded = await this.loadAssets(projectId, revision);
    if (!loaded.ok) {
      return ResultFactory.failure<void>(loaded.error);
    }
    const validated = this.validator.validate(revision, { assets: loaded.value });
    return validated.ok ? ResultFactory.success<void>(undefined) :
      ResultFactory.failure<void>(validated.error);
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
