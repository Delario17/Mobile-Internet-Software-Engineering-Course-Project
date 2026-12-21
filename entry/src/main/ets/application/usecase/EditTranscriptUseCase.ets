import { AppResult, ResultFactory } from '../../common';
import { CommandKind, ProjectEditRevision } from '../../domain/model/EditModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { TranscriptSegmentService } from '../../domain/service/TranscriptSegmentService';
import { applicationFailure } from '../ApplicationError';
import {
  EditTranscriptInput,
  RevisionMutationOutput,
  TranscriptEditCommand,
  UseCase
} from '../dto/UseCaseContracts';
import { RevisionMutationService } from '../service/RevisionMutationService';

export class EditTranscriptUseCase implements UseCase<EditTranscriptInput,
  RevisionMutationOutput> {
  private readonly mutations: RevisionMutationService;
  private readonly transcript: TranscriptSegmentService;
  constructor(mutations: RevisionMutationService,
    transcript: TranscriptSegmentService) {
    this.mutations = mutations;
    this.transcript = transcript;
  }

  async execute(input: EditTranscriptInput): Promise<AppResult<RevisionMutationOutput>> {
    const current = await this.mutations.loadExpectedHead(input.projectId,
      input.expectedHeadRevisionId, input.operationId);
    if (!current.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(current.error);
    }
    const changed = this.applyCommand(current.value, input.command);
    if (!changed.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(changed.error);
    }
    const committed = await this.mutations.commit({
      operationId: input.operationId,
      projectId: input.projectId,
      expectedHeadRevisionId: input.expectedHeadRevisionId,
      commandKind: this.commandKind(input.command),
      affectedIds: this.affectedIds(input.command),
      draft: changed.value
    });
    if (!committed.ok) {
      return ResultFactory.failure<RevisionMutationOutput>(committed.error);
    }
    const output: RevisionMutationOutput = {
      revision: committed.value.revision,
      receipt: committed.value.receipt
    };
    return ResultFactory.success<RevisionMutationOutput>(output);
  }

  private applyCommand(current: ProjectEditRevision,
    command: TranscriptEditCommand): AppResult<ProjectEditRevision> {
    if (command.kind === 'UNDO_TEXT') {
      return this.undoText(current, command.segmentId);
    }
    return this.updateText(current, command.segmentId, command.displayText);
  }

  private updateText(current: ProjectEditRevision, segmentId: string,
    displayText: string): AppResult<ProjectEditRevision> {
    const segmentIndex = this.segmentIndex(current.segments, segmentId);
    if (segmentIndex < 0) {
      return this.missingSegment<ProjectEditRevision>(segmentId, 'updateSegmentText');
    }
    const updated = this.transcript.updateText(current.segments[segmentIndex], displayText);
    if (!updated.ok) {
      return ResultFactory.failure<ProjectEditRevision>(updated.error);
    }
    const segments = current.segments.slice();
    segments[segmentIndex] = updated.value;
    return ResultFactory.success<ProjectEditRevision>(this.mutations.copyState(
      current, segments, current.takes, current.segmentDecisions,
      current.transitionDecisions
    ));
  }

  private undoText(current: ProjectEditRevision,
    segmentId: string): AppResult<ProjectEditRevision> {
    const segmentIndex = this.segmentIndex(current.segments, segmentId);
    if (segmentIndex < 0) {
      return this.missingSegment<ProjectEditRevision>(segmentId, 'undoSegmentText');
    }
    const updated = this.transcript.undoText(current.segments[segmentIndex]);
    if (!updated.ok) {
      return ResultFactory.failure<ProjectEditRevision>(updated.error);
    }
    const segments = current.segments.slice();
    segments[segmentIndex] = updated.value;
    return ResultFactory.success<ProjectEditRevision>(this.mutations.copyState(
      current, segments, current.takes, current.segmentDecisions,
      current.transitionDecisions
    ));
  }

  private segmentIndex(segments: Array<TranscriptSegment>, segmentId: string): number {
    for (let index = 0; index < segments.length; index++) {
      if (segments[index].segmentId === segmentId) {
        return index;
      }
    }
    return -1;
  }

  private commandKind(command: TranscriptEditCommand): CommandKind {
    return command.kind === 'UPDATE_TEXT' ? 'UPDATE_SEGMENT_TEXT' : 'UNDO_SEGMENT_TEXT';
  }

  private affectedIds(command: TranscriptEditCommand): Array<string> {
    return [command.segmentId];
  }

  private missingSegment<T>(segmentId: string, operation: string): AppResult<T> {
    return applicationFailure<T>('SEGMENT_NOT_FOUND', operation,
      'error_segment_not_found', true, 'RETURN_TO_EDITOR', undefined, segmentId);
  }
}
