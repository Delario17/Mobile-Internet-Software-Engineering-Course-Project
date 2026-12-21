import { promptAction } from '@kit.ArkUI';
import { AppHeader } from '../components/AppHeader';
import {
  CaptureUiPhase,
  ReplacementTakeUiModel,
  SegmentItemUiModel
} from '../state/AudioPatchUiState';

@Component
export struct ReplacementTakePage {
  @State noPreviousHintVisible: boolean = false;
  @Prop segments: SegmentItemUiModel[] = [];
  @Prop candidates: ReplacementTakeUiModel[] = [];
  @Prop selectedSegmentId: string = '';
  @Prop selectedSegmentOrder: number = 0;
  @Prop phase: CaptureUiPhase = CaptureUiPhase.IDLE;
  @Prop countdownValue: number = 0;
  @Prop durationText: string = '00:00.0';
  onBack: () => void = () => {};
  onListenPrevious: () => void = () => {};
  onStart: () => void = () => {};
  onStop: () => void = () => {};
  onAdopt: (takeId: string) => void = () => {};
  onAudition: (takeId: string) => void = () => {};
  onAuditionContext: (takeId: string) => void = () => {};
  onAuditionSource: () => void = () => {};
  onDelete: (takeId: string) => void = () => {};
  onCancelCapture: () => void = () => {};
  onRestoreSource: () => void = () => {};

  private selectedText(): string {
    for (let index = 0; index < this.segments.length; index += 1) {
      if (this.segments[index].id === this.selectedSegmentId) {
        return this.segments[index].text;
      }
    }
    return '';
  }

  private selectedCandidates(): ReplacementTakeUiModel[] {
    const selected: ReplacementTakeUiModel[] = [];
    for (let index = 0; index < this.candidates.length; index += 1) {
      if (this.candidates[index].targetSegmentId === this.selectedSegmentId) {
        selected.push(this.candidates[index]);
      }
    }
    return selected;
  }

  private selectedUsesReplacement(): boolean {
    for (let index = 0; index < this.segments.length; index += 1) {
      if (this.segments[index].id === this.selectedSegmentId) {
        return this.segments[index].usesReplacement;
      }
    }
    return false;
  }

  private selectedHasSourceAudio(): boolean {
    for (let index = 0; index < this.segments.length; index += 1) {
      if (this.segments[index].id === this.selectedSegmentId) {
        return this.segments[index].hasSourceAudio;
      }
    }
    return false;
  }

  private listenPrevious(): void {
    if (this.selectedSegmentOrder <= 1) {
      this.noPreviousHintVisible = true;
      return;
    }
    this.noPreviousHintVisible = false;
    this.onListenPrevious();
  }

  private async confirmDeleteCandidate(candidate: ReplacementTakeUiModel): Promise<void> {
    try {
      const result: promptAction.ShowDialogSuccessResponse =
        await this.getUIContext().getPromptAction().showDialog({
          title: $r('app.string.delete_candidate_title', candidate.order),
          message: $r('app.string.delete_candidate_body'),
          buttons: [
            {
              text: $r('app.string.cancel'),
              color: $r('app.color.text_secondary')
            },
            {
              text: $r('app.string.confirm_delete_candidate'),
              color: $r('app.color.danger'),
              primary: true
            }
          ]
        });
      if (result.index === 1) {
        this.onDelete(candidate.id);
      }
    } catch (reason) {
    }
  }

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.replacement_title'),
        showBack: true,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 16 }) {
          Column({ space: 10 }) {
            Text($r('app.string.replacement_target'))
              .fontSize(13)
              .fontColor($r('app.color.primary_text'))
              .width('100%')
            if (this.selectedText().length > 0) {
              Text(this.selectedText())
                .fontSize(20)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .lineHeight(31)
                .width('100%')
            } else {
              Text($r('app.string.no_selected_segment'))
                .fontSize(16)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
            }
          }
          .width('100%')
          .padding(18)
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.divider') })

          Button($r('app.string.listen_previous'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .height(48)
            .width('100%')
            .enabled(this.selectedText().length > 0)
            .onClick(() => {
              this.listenPrevious();
            })

          if (this.noPreviousHintVisible) {
            Text($r('app.string.no_previous_segment'))
              .fontSize(13)
              .fontColor($r('app.color.warning'))
              .width('100%')
              .textAlign(TextAlign.Center)
          }

          Column({ space: 8 }) {
            if (this.selectedUsesReplacement() && this.selectedHasSourceAudio()) {
              Button($r('app.string.restore_source'))
                .type(ButtonType.Normal)
                .fontSize(13)
                .fontColor($r('app.color.primary'))
                .backgroundColor($r('app.color.primary_soft'))
                .enabled(this.phase === CaptureUiPhase.IDLE)
                .height(42)
                .width('100%')
                .borderRadius(10)
                .onClick(this.onRestoreSource)
            }

            if (this.selectedHasSourceAudio()) {
              Button($r('app.string.listen_source_candidate'))
                .type(ButtonType.Normal)
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor($r('app.color.surface'))
                .enabled(this.phase === CaptureUiPhase.IDLE)
                .height(42)
                .width('100%')
                .border({ width: 1, color: $r('app.color.divider') })
                .borderRadius(12)
                .onClick(this.onAuditionSource)
            }

            Text($r('app.string.candidate_versions'))
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            if (this.selectedCandidates().length === 0) {
              Text($r('app.string.candidate_empty'))
                .fontSize(15)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              Text($r('app.string.candidate_empty_desc'))
                .fontSize(13)
                .fontColor($r('app.color.text_tertiary'))
                .lineHeight(20)
                .width('100%')
            } else {
              ForEach(this.selectedCandidates(), (candidate: ReplacementTakeUiModel) => {
                Column({ space: 8 }) {
                  Row() {
                    Text($r('app.string.candidate_version_name', candidate.order))
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(candidate.selected ?
                        $r('app.color.primary') : $r('app.color.text_primary'))
                      .layoutWeight(1)
                    if (candidate.selected) {
                      Text($r('app.string.candidate_selected'))
                        .fontSize(12)
                        .fontColor($r('app.color.primary'))
                    }
                  }
                  .width('100%')
                  Text(candidate.createdAtText)
                    .fontSize(12)
                    .fontColor($r('app.color.text_tertiary'))
                    .width('100%')
                  Button(candidate.selected ?
                    $r('app.string.candidate_selected') : $r('app.string.use_this_version'))
                    .type(ButtonType.Normal)
                    .fontSize(13)
                    .fontColor(candidate.selected ?
                      $r('app.color.text_tertiary') : $r('app.color.primary'))
                    .backgroundColor(candidate.selected ?
                      $r('app.color.surface_muted') : $r('app.color.primary_soft'))
                    .enabled(!candidate.selected && this.phase === CaptureUiPhase.IDLE)
                    .height(40)
                    .width('100%')
                    .borderRadius(10)
                    .onClick(() => {
                      this.onAdopt(candidate.id);
                    })
                  Button($r('app.string.listen_candidate'))
                    .type(ButtonType.Normal)
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                    .backgroundColor($r('app.color.surface'))
                    .enabled(this.phase === CaptureUiPhase.IDLE)
                    .height(40)
                    .width('100%')
                    .borderRadius(10)
                    .onClick(() => {
                      this.onAudition(candidate.id);
                    })
                  Button($r('app.string.listen_candidate_context'))
                    .type(ButtonType.Normal)
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                    .backgroundColor($r('app.color.surface'))
                    .enabled(this.phase === CaptureUiPhase.IDLE)
                    .height(40)
                    .width('100%')
                    .border({ width: 1, color: $r('app.color.divider') })
                    .borderRadius(10)
                    .onClick(() => {
                      this.onAuditionContext(candidate.id);
                    })
                  Button($r('app.string.delete_candidate'))
                    .type(ButtonType.Normal)
                    .fontSize(13)
                    .fontColor($r('app.color.danger'))
                    .backgroundColor($r('app.color.danger_soft'))
                    .enabled(this.phase === CaptureUiPhase.IDLE)
                    .height(40)
                    .width('100%')
                    .borderRadius(10)
                    .onClick(() => {
                      this.confirmDeleteCandidate(candidate);
                    })
                }
                .width('100%')
                .padding(12)
                .backgroundColor(candidate.selected ?
                  $r('app.color.primary_soft') : $r('app.color.page_background'))
                .borderRadius(12)
                .border({
                  width: candidate.selected ? 2 : 0,
                  color: candidate.selected ? $r('app.color.primary') : $r('app.color.divider')
                })
              }, (candidate: ReplacementTakeUiModel) =>
                candidate.id + '-' + candidate.selected.toString())
            }
          }
          .width('100%')
          .padding(18)
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 24 })
      }
      .layoutWeight(1)
      .width('100%')

      if (this.phase === CaptureUiPhase.IDLE) {
        Button($r('app.string.start_rerecording'))
          .type(ButtonType.Capsule)
          .fontColor($r('app.color.white'))
          .backgroundColor($r('app.color.primary'))
          .enabled(this.selectedText().length > 0)
          .height($r('app.float.button_height'))
          .width('calc(100% - 40vp)')
          .margin({ bottom: 20 })
          .onClick(this.onStart)
      } else if (this.phase === CaptureUiPhase.COUNTDOWN) {
        Column({ space: 10 }) {
          Text($r('app.string.capture_countdown_title'))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
          Text(this.countdownValue.toString())
            .fontSize(64)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary'))
          Button($r('app.string.cancel_rerecording'))
            .type(ButtonType.Normal)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor($r('app.color.surface_muted'))
            .height(44)
            .width('100%')
            .borderRadius(12)
            .onClick(this.onCancelCapture)
        }
        .width('calc(100% - 40vp)')
        .padding(16)
        .margin({ bottom: 20 })
        .backgroundColor($r('app.color.surface'))
        .borderRadius(16)
        .border({ width: 1, color: $r('app.color.divider') })
      } else {
        Column({ space: 8 }) {
          Column({ space: 6 }) {
            Text($r('app.string.replacement_recording_active'))
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.danger'))
            Text($r('app.string.recording_time'))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
            Text(this.durationText)
              .fontSize(30)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.danger_soft'))
          .borderRadius(14)

          Button($r('app.string.stop_save_candidate'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .height($r('app.float.button_height'))
            .width('100%')
            .onClick(this.onStop)
          Button($r('app.string.cancel_rerecording'))
            .type(ButtonType.Normal)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor($r('app.color.surface_muted'))
            .height(44)
            .width('100%')
            .borderRadius(12)
            .onClick(this.onCancelCapture)
        }
        .width('calc(100% - 40vp)')
        .margin({ bottom: 20 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
