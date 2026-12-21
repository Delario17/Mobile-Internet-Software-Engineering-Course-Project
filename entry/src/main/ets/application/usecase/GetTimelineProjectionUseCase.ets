import { AppResult, ResultFactory } from '../../common';
import { RenderAtom, RenderManifest } from '../../domain/model/RenderModels';
import {
  GetTimelineProjectionInput,
  GetTimelineProjectionOutput,
  TimelineSegmentProjection,
  UseCase
} from '../dto/UseCaseContracts';
import { RenderManifestCompilerPort } from '../port/MediaPorts';

interface FrameProjection {
  segmentId: string;
  startFrame: number;
  endFrame: number;
}

/** Projects source and replacement edits onto the final rendered timeline. */
export class GetTimelineProjectionUseCase implements UseCase<GetTimelineProjectionInput,
  GetTimelineProjectionOutput> {
  private readonly compiler: RenderManifestCompilerPort;

  constructor(compiler: RenderManifestCompilerPort) {
    this.compiler = compiler;
  }

  async execute(input: GetTimelineProjectionInput):
    Promise<AppResult<GetTimelineProjectionOutput>> {
    const compiled = await this.compiler.compile(input.projectId, input.revision, 'PREVIEW');
    if (!compiled.ok) {
      return ResultFactory.failure<GetTimelineProjectionOutput>(compiled.error);
    }
    return ResultFactory.success<GetTimelineProjectionOutput>(
      this.projectManifest(compiled.value));
  }

  private projectManifest(manifest: RenderManifest): GetTimelineProjectionOutput {
    const frames: Array<FrameProjection> = [];
    for (let index: number = 0; index < manifest.atoms.length; index += 1) {
      const atom: RenderAtom = manifest.atoms[index];
      if (atom.ownerSegmentId === undefined) {
        continue;
      }
      const endFrame: number = atom.outputStartFrame + atom.outputFrameCount;
      const existing: FrameProjection | undefined = this.find(frames, atom.ownerSegmentId);
      if (existing === undefined) {
        frames.push({
          segmentId: atom.ownerSegmentId,
          startFrame: atom.outputStartFrame,
          endFrame: endFrame
        });
      } else {
        existing.startFrame = Math.min(existing.startFrame, atom.outputStartFrame);
        existing.endFrame = Math.max(existing.endFrame, endFrame);
      }
    }
    const segments: Array<TimelineSegmentProjection> = [];
    const ordered: Array<FrameProjection> = this.order(manifest, frames);
    for (let index: number = 0; index < ordered.length; index += 1) {
      const frame: FrameProjection = ordered[index];
      const startUs: number = this.framesToUs(frame.startFrame, manifest.sampleRateHz);
      const endUs: number = this.framesToUs(frame.endFrame, manifest.sampleRateHz);
      segments.push({
        segmentId: frame.segmentId,
        startUs: startUs,
        endUs: endUs,
        durationUs: Math.max(0, endUs - startUs)
      });
    }
    return {
      sampleRateHz: manifest.sampleRateHz,
      totalDurationUs: this.framesToUs(manifest.totalOutputFrames, manifest.sampleRateHz),
      segments: segments
    };
  }

  private find(values: Array<FrameProjection>, segmentId: string): FrameProjection | undefined {
    for (let index: number = 0; index < values.length; index += 1) {
      if (values[index].segmentId === segmentId) {
        return values[index];
      }
    }
    return undefined;
  }

  private framesToUs(frames: number, sampleRateHz: number): number {
    return Math.round(frames * 1000000 / sampleRateHz);
  }

  private order(manifest: RenderManifest,
    values: Array<FrameProjection>): Array<FrameProjection> {
    const ordered: Array<FrameProjection> = [];
    for (let atomIndex: number = 0; atomIndex < manifest.atoms.length; atomIndex += 1) {
      const segmentId: string | undefined = manifest.atoms[atomIndex].ownerSegmentId;
      if (segmentId === undefined || this.contains(ordered, segmentId)) {
        continue;
      }
      for (let valueIndex: number = 0; valueIndex < values.length; valueIndex += 1) {
        if (values[valueIndex].segmentId === segmentId) {
          ordered.push(values[valueIndex]);
          break;
        }
      }
    }
    return ordered;
  }

  private contains(values: Array<FrameProjection>, segmentId: string): boolean {
    for (let index: number = 0; index < values.length; index += 1) {
      if (values[index].segmentId === segmentId) {
        return true;
      }
    }
    return false;
  }
}
