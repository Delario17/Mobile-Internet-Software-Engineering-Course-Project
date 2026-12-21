import { AppResult, ResultFactory } from '../../common/result/AppResult';
import { DomainErrors } from '../error/DomainError';
import { RenderAtom, RenderManifest, OutputSegmentRange } from '../model/RenderModels';

export class OutputTimelineIndex {
  private readonly atoms: Array<RenderAtom>;
  private readonly totalOutputFrames: number;

  constructor(manifest: RenderManifest) {
    this.atoms = manifest.atoms.slice();
    this.totalOutputFrames = manifest.totalOutputFrames;
  }

  atomAt(positionFrame: number): AppResult<RenderAtom | undefined> {
    if (positionFrame < 0 || positionFrame > this.totalOutputFrames ||
      Math.floor(positionFrame) !== positionFrame) {
      return ResultFactory.failure(DomainErrors.create(
        'OUTPUT_POSITION_OUT_OF_RANGE', 'OutputTimelineIndex.atomAt',
        `Output frame ${positionFrame} is outside the manifest.`
      ));
    }
    if (positionFrame === this.totalOutputFrames || this.atoms.length === 0) {
      return ResultFactory.success(undefined);
    }
    let low = 0;
    let high = this.atoms.length - 1;
    while (low <= high) {
      const middle = Math.floor((low + high) / 2);
      const atom = this.atoms[middle];
      const end = atom.outputStartFrame + atom.outputFrameCount;
      if (positionFrame < atom.outputStartFrame) {
        high = middle - 1;
      } else if (positionFrame >= end) {
        low = middle + 1;
      } else {
        return ResultFactory.success(atom);
      }
    }
    return ResultFactory.failure(DomainErrors.create(
      'RENDER_MANIFEST_INVALID', 'OutputTimelineIndex.atomAt',
      'The output manifest contains a gap.'
    ));
  }

  segmentAt(positionFrame: number): AppResult<string | undefined> {
    const atomResult = this.atomAt(positionFrame);
    if (!atomResult.ok) {
      return ResultFactory.failure(atomResult.error);
    }
    if (atomResult.value === undefined) {
      return ResultFactory.success(undefined);
    }
    return ResultFactory.success(atomResult.value.ownerSegmentId);
  }

  rangeForSegment(segmentId: string): OutputSegmentRange | undefined {
    let startFrame: number | undefined = undefined;
    let endFrame: number | undefined = undefined;
    for (let index = 0; index < this.atoms.length; index++) {
      const atom = this.atoms[index];
      if (atom.ownerSegmentId === segmentId) {
        if (startFrame === undefined) {
          startFrame = atom.outputStartFrame;
        }
        endFrame = atom.outputStartFrame + atom.outputFrameCount;
      }
    }
    if (startFrame === undefined || endFrame === undefined) {
      return undefined;
    }
    return { segmentId: segmentId, startFrame: startFrame, endFrame: endFrame };
  }
}
