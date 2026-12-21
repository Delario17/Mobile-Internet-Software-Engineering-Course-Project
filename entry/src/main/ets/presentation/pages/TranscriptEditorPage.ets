import { promptAction } from '@kit.ArkUI';
import { AppHeader } from '../components/AppHeader';
import { TranscriptSegmentItem } from '../components/TranscriptSegmentItem';
import { SegmentItemUiModel } from '../state/AudioPatchUiState';

@Component
export struct TranscriptEditorPage {
  @State editingText: boolean = false;
  @State editingSegmentId: string = '';
  @State draftText: string = '';
  @State manualEditing: boolean = false;
  @State manualStartText: string = '';
  @State manualEndText: string = '';
  @State manualDisplayText: string = '';
  @State gapEditing: boolean = false;
  @State gapLeftId: string = '';
  @State gapRightId: string = '';
  @State gapTenths: number = 0;
  @Prop segments: SegmentItemUiModel[] = [];
  @Prop selectedSegmentId: string = '';
  @Prop selectedSegmentOrder: number = 0;
  @Prop playingSegmentId: string = '';
  recoveryIssueCount: number = 0;
  onBack: () => void = () => {};
  onSelectSegment: (segment: SegmentItemUiModel) => void = () => {};
  onRetryRecognition: () => void = () => {};
  onCreateManualSegment: (startSeconds: number, endSeconds: number,
    displayText: string) => void = () => {};
  onSaveText: (segmentId: string, text: string) => void = () => {};
  onPlaySelected: () => void = () => {};
  onStopPlaying: () => void = () => {};
  onUndoText: (segmentId: string) => void = () => {};
  onDeleteSegment: (segmentId: string) => void = () => {};
  onInsertSegment: () => void = () => {};
  onSetGap: (leftId: string, rightId: string, tenths: number) => void = () => {};
  onRestoreSource: () => void = () => {};
  onRerecord: () => void = () => {};
  onPreview: () => void = () => {};
  onExport: () => void = () => {};

  private beginTextEdit(): void {
    for (let index = 0; index < this.segments.length; index += 1) {
      const segment = this.segments[index];
      if (segment.id === this.selectedSegmentId) {
        this.editingSegmentId = segment.id;
        this.draftText = segment.text;
        this.editingText = true;
        return;
      }
    }
  }

  private beginGapEdit(segment: SegmentItemUiModel): void {
    for (let index: number = 0; index + 1 < this.segments.length; index += 1) {
      if (this.segments[index].id === segment.id) {
        this.cancelTextEdit();
        this.gapLeftId = segment.id;
        this.gapRightId = this.segments[index + 1].id;
        this.gapTenths = Math.max(0, Math.round(segment.gapAfterUs / 100000));
        this.gapEditing = true;
        return;
      }
    }
  }

  private cancelTextEdit(): void {
    this.editingText = false;
    this.editingSegmentId = '';
    this.draftText = '';
  }

  private commitTextEdit(): void {
    const text = this.draftText.trim();
    if (this.editingSegmentId.length === 0 || text.length === 0) {
      return;
    }
    this.onSaveText(this.editingSegmentId, text);
    this.cancelTextEdit();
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

  private beginManualSegment(): void {
    this.manualEditing = true;
  }

  private cancelManualSegment(): void {
    this.manualEditing = false;
    this.manualStartText = '';
    this.manualEndText = '';
    this.manualDisplayText = '';
  }

  private commitManualSegment(): void {
    const start = Number(this.manualStartText);
    const end = Number(this.manualEndText);
    const text = this.manualDisplayText.trim();
    if (!Number.isFinite(start) || !Number.isFinite(end) || start < 0 ||
      end <= start || text.length === 0) {
      return;
    }
    this.onCreateManualSegment(start, end, text);
    this.cancelManualSegment();
  }

  private async confirmDeleteSelectedSegment(): Promise<void> {
    if (this.selectedSegmentId.length === 0) {
      return;
    }
    try {
      const result: promptAction.ShowDialogSuccessResponse =
        await this.getUIContext().getPromptAction().showDialog({
          title: $r('app.string.delete_segment_title', this.selectedSegmentOrder),
          message: $r('app.string.delete_segment_body'),
          buttons: [
            { text: $r('app.string.cancel'), color: $r('app.color.text_secondary') },
            {
              text: $r('app.string.confirm_delete_segment'),
              color: $r('app.color.danger'),
              primary: true
            }
          ]
        });
      if (result.index === 1) {
        this.onDeleteSegment(this.selectedSegmentId);
      }
    } catch (reason) {
    }
  }

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.transcript_title'),
        showBack: true,
        onBack: this.onBack
      })

      Column({ space: 12 }) {
        if (this.recoveryIssueCount > 0) {
          Text($r('app.string.recovery_completed', this.recoveryIssueCount))
            .fontSize(13)
            .fontColor($r('app.color.warning'))
            .lineHeight(20)
            .width('100%')
            .padding(12)
            .backgroundColor($r('app.color.warning_soft'))
            .borderRadius(10)
        }
        if (this.segments.length === 0) {
          Column({ space: 10 }) {
            Text($r('app.string.transcript_empty_title'))
              .fontSize(19)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text($r('app.string.transcript_empty_body'))
              .fontSize(14)
              .fontColor($r('app.color.text_secondary'))
              .lineHeight(22)
              .textAlign(TextAlign.Center)
            Button($r('app.string.retry_recognition'))
              .type(ButtonType.Capsule)
              .fontColor($r('app.color.primary'))
              .backgroundColor($r('app.color.primary_soft'))
              .height(44)
              .width('100%')
              .onClick(this.onRetryRecognition)
            Button($r('app.string.manual_segment'))
              .type(ButtonType.Capsule)
              .fontColor($r('app.color.text_secondary'))
              .backgroundColor($r('app.color.surface_muted'))
              .height(44)
              .width('100%')
              .onClick(() => {
                this.beginManualSegment();
              })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ left: 20, right: 20 })
        } else {
          Text($r('app.string.select_segment_hint'))
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')

          List({ space: 10 }) {
            ForEach(this.segments, (segment: SegmentItemUiModel) => {
              ListItem() {
                TranscriptSegmentItem({
                  item: segment,
                  selected: segment.id === this.selectedSegmentId,
                  playing: segment.id === this.playingSegmentId,
                  onSelect: this.onSelectSegment,
                  onUndoText: this.onUndoText
                })
              }
              if (segment.order < this.segments.length) {
                ListItem() {
                  Button($r('app.string.sentence_gap_value',
                    (segment.gapAfterUs / 1000000).toFixed(1)))
                    .type(ButtonType.Normal)
                    .fontSize(13)
                    .fontColor($r('app.color.primary'))
                    .backgroundColor($r('app.color.primary_soft'))
                    .height(38)
                    .width('100%')
                    .borderRadius(12)
                    .onClick(() => { this.beginGapEdit(segment); })
                }
              }
            }, (segment: SegmentItemUiModel) => segment.id + ':' + segment.text + ':' +
              segment.rangeText + ':' + segment.gapAfterUs.toString() + ':' +
              segment.usesReplacement.toString() + ':' + segment.canUndoText.toString() + ':' +
              (segment.id === this.selectedSegmentId).toString() + ':' +
              (segment.id === this.playingSegmentId).toString())
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 20, right: 20 })

      Column({ space: 10 }) {
        if (this.gapEditing) {
          Column({ space: 12 }) {
            Text($r('app.string.set_sentence_gap'))
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Row({ space: 12 }) {
              Button('−')
                .type(ButtonType.Normal)
                .height(44)
                .width(64)
                .borderRadius(12)
                .fontColor($r('app.color.primary'))
                .backgroundColor($r('app.color.primary_soft'))
                .enabled(this.gapTenths > 0)
                .onClick(() => { this.gapTenths -= 1; })
              Text($r('app.string.gap_seconds', (this.gapTenths / 10).toFixed(1)))
                .fontSize(22)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
              Button('+')
                .type(ButtonType.Normal)
                .height(44)
                .width(64)
                .borderRadius(12)
                .fontColor($r('app.color.primary'))
                .backgroundColor($r('app.color.primary_soft'))
                .onClick(() => { this.gapTenths += 1; })
            }
            .width('100%')
            Button($r('app.string.clear_sentence_gap'))
              .type(ButtonType.Normal)
              .height(36)
              .borderRadius(10)
              .fontColor($r('app.color.primary'))
              .backgroundColor($r('app.color.primary_soft'))
              .onClick(() => { this.gapTenths = 0; })
            Row({ space: 10 }) {
              Button($r('app.string.cancel'))
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(42)
                .borderRadius(12)
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor($r('app.color.surface_muted'))
                .onClick(() => { this.gapEditing = false; })
              Button($r('app.string.save_sentence_gap'))
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(42)
                .borderRadius(12)
                .fontColor($r('app.color.white'))
                .backgroundColor($r('app.color.primary'))
                .onClick(() => {
                  this.onSetGap(this.gapLeftId, this.gapRightId, this.gapTenths);
                  this.gapEditing = false;
                })
            }
            .width('100%')
          }
          .padding(14)
          .width('100%')
          .borderRadius(14)
          .backgroundColor($r('app.color.surface'))
        }
        if (this.manualEditing) {
          Column({ space: 10 }) {
            Text($r('app.string.manual_segment_title'))
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            Text($r('app.string.manual_segment_desc'))
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Row({ space: 8 }) {
              TextInput({ text: this.manualStartText,
                placeholder: $r('app.string.manual_start_seconds') })
                .height(42)
                .layoutWeight(1)
                .backgroundColor($r('app.color.page_background'))
                .onChange((value: string) => {
                  this.manualStartText = value;
                })
              TextInput({ text: this.manualEndText,
                placeholder: $r('app.string.manual_end_seconds') })
                .height(42)
                .layoutWeight(1)
                .backgroundColor($r('app.color.page_background'))
                .onChange((value: string) => {
                  this.manualEndText = value;
                })
            }
            .width('100%')
            TextArea({ text: this.manualDisplayText,
              placeholder: $r('app.string.manual_text_placeholder') })
              .height(72)
              .backgroundColor($r('app.color.page_background'))
              .onChange((value: string) => {
                this.manualDisplayText = value;
              })
            Row({ space: 8 }) {
              Button($r('app.string.cancel'))
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor($r('app.color.surface_muted'))
                .onClick(() => {
                  this.cancelManualSegment();
                })
              Button($r('app.string.add_manual_segment'))
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .fontColor($r('app.color.white'))
                .backgroundColor($r('app.color.primary'))
                .onClick(() => {
                  this.commitManualSegment();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.surface'))
          .borderRadius(14)
        }

        if (this.editingText) {
          Column({ space: 10 }) {
            Text($r('app.string.edit_text_title'))
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            Text($r('app.string.edit_text_hint'))
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            TextArea({ text: this.draftText })
              .height(88)
              .fontSize(15)
              .backgroundColor($r('app.color.page_background'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.draftText = value;
              })
            Row({ space: 10 }) {
              Button($r('app.string.cancel'))
                .type(ButtonType.Normal)
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor($r('app.color.surface_muted'))
                .height(40)
                .layoutWeight(1)
                .borderRadius(10)
                .onClick(() => {
                  this.cancelTextEdit();
                })
              Button($r('app.string.save_text'))
                .type(ButtonType.Normal)
                .fontColor(this.draftText.trim().length > 0 ?
                  $r('app.color.white') : $r('app.color.text_tertiary'))
                .backgroundColor(this.draftText.trim().length > 0 ?
                  $r('app.color.primary') : $r('app.color.surface_muted'))
                .enabled(this.draftText.trim().length > 0)
                .height(40)
                .layoutWeight(1)
                .borderRadius(10)
                .onClick(() => {
                  this.commitTextEdit();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.surface'))
          .border({ width: 1, color: $r('app.color.divider') })
          .borderRadius(14)
        }

        if (this.selectedSegmentOrder > 0 && !this.gapEditing) {
          Button(this.playingSegmentId === this.selectedSegmentId ?
            $r('app.string.stop_segment_preview') : $r('app.string.preview_selected_segment'))
            .type(ButtonType.Normal)
            .fontSize(14)
            .fontColor(this.playingSegmentId === this.selectedSegmentId ?
              $r('app.color.white') : $r('app.color.primary'))
            .backgroundColor(this.playingSegmentId === this.selectedSegmentId ?
              $r('app.color.primary') : $r('app.color.primary_soft'))
            .height(44)
            .width('100%')
            .borderRadius(12)
            .onClick(() => {
              if (this.playingSegmentId === this.selectedSegmentId) {
                this.onStopPlaying();
              } else {
                this.onPlaySelected();
              }
            })

          Button($r('app.string.modify_text'))
            .type(ButtonType.Normal)
            .fontSize(14)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .height(44)
            .width('100%')
            .borderRadius(12)
            .onClick(() => {
              this.beginTextEdit();
            })

          if (this.selectedUsesReplacement() && this.selectedHasSourceAudio()) {
            Button($r('app.string.restore_source'))
              .type(ButtonType.Normal)
              .fontSize(14)
              .fontColor($r('app.color.primary'))
              .backgroundColor($r('app.color.primary_soft'))
              .height(42)
              .width('100%')
              .borderRadius(12)
              .onClick(this.onRestoreSource)
          }

          Button($r('app.string.delete_current_segment'))
            .type(ButtonType.Normal)
            .fontSize(14)
            .fontColor($r('app.color.danger'))
            .backgroundColor($r('app.color.danger_soft'))
            .height(42)
            .width('100%')
            .borderRadius(12)
            .onClick(() => {
              this.confirmDeleteSelectedSegment();
            })

          Button($r('app.string.insert_segment'))
            .type(ButtonType.Normal)
            .fontSize(14)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .height(42)
            .width('100%')
            .borderRadius(12)
            .onClick(this.onInsertSegment)
        }

        Button(this.selectedSegmentOrder > 0 ?
          $r('app.string.rerecord_segment', this.selectedSegmentOrder) :
          $r('app.string.select_segment_first'))
          .type(ButtonType.Capsule)
          .fontColor(this.selectedSegmentOrder > 0 ? $r('app.color.white') : $r('app.color.text_tertiary'))
          .backgroundColor(this.selectedSegmentOrder > 0 ? $r('app.color.primary') : $r('app.color.surface_muted'))
          .enabled(this.selectedSegmentOrder > 0)
          .height($r('app.float.button_height'))
          .width('100%')
          .onClick(() => {
            this.onRerecord();
          })

        Row({ space: 10 }) {
          Button($r('app.string.preview_film'))
            .type(ButtonType.Normal)
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.surface'))
            .height(44)
            .layoutWeight(1)
            .borderRadius(12)
            .onClick(this.onPreview)
          Button($r('app.string.export_audio'))
            .type(ButtonType.Normal)
            .fontSize(14)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.surface'))
            .height(44)
            .layoutWeight(1)
            .borderRadius(12)
            .onClick(this.onExport)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 12, bottom: 18 })
      .backgroundColor($r('app.color.page_background'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
